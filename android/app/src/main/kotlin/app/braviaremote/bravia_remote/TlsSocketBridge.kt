package app.braviaremote.bravia_remote

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.ConnectException
import java.net.InetSocketAddress
import java.net.NoRouteToHostException
import java.net.Socket
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLException
import javax.net.ssl.SSLSocket
import javax.net.ssl.X509TrustManager

/**
 * TLS sockets for the Dart protocol layer. Bytes in, bytes out: framing and
 * protobuf live in Dart. Each socket has one reader thread; writes run on a
 * shared executor so the UI thread never blocks on the network.
 */
class TlsSocketBridge(messenger: BinaryMessenger) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private companion object {
        const val TAG = "BraviaTls"
        const val READ_BUFFER_BYTES = 8 * 1024
        const val MAX_OPEN_SOCKETS = 8
    }

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newCachedThreadPool()
    private val sockets = ConcurrentHashMap<Int, SSLSocket>()
    private val nextId = AtomicInteger(1)
    @Volatile private var sink: EventChannel.EventSink? = null

    init {
        MethodChannel(messenger, "bravia_remote/tls").setMethodCallHandler(this)
        EventChannel(messenger, "bravia_remote/tls_events").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    private fun emit(event: Map<String, Any?>) = main.post { sink?.success(event) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "connect" -> connect(call, result)
            "write" -> write(call, result)
            "close" -> {
                close(call.argument<Int>("id") ?: -1)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Accepts the TV's self-signed certificate. Without a pin (pairing) the
     * TV key is authenticated afterwards by the pairing secret; with a pin
     * (remote control) anything but the certificate recorded at pairing is
     * rejected during the handshake.
     */
    private class PinningTrustManager(private val pinSha256: ByteArray?) : X509TrustManager {
        @Volatile var pinMismatch = false

        override fun checkServerTrusted(chain: Array<out X509Certificate>?, authType: String?) {
            val leaf = chain?.firstOrNull() ?: throw CertificateException("no server certificate")
            if (pinSha256 != null) {
                val actual = MessageDigest.getInstance("SHA-256").digest(leaf.encoded)
                if (!MessageDigest.isEqual(actual, pinSha256)) {
                    pinMismatch = true
                    throw CertificateException("server certificate does not match pairing")
                }
            }
        }

        override fun checkClientTrusted(chain: Array<out X509Certificate>?, authType: String?) =
            throw CertificateException("client mode only")

        override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
    }

    private fun connect(call: MethodCall, result: MethodChannel.Result) {
        val host = call.argument<String>("host")
        val port = call.argument<Int>("port")
        val timeoutMs = call.argument<Int>("timeoutMs") ?: 6000
        val pin = call.argument<ByteArray>("pinSha256")
        if (host == null || port == null || port !in 1..65535) {
            result.error("INVALID_ARGUMENT", "host/port required", null)
            return
        }
        if (sockets.size >= MAX_OPEN_SOCKETS) {
            result.error("IO", "too many open connections", null)
            return
        }
        io.execute {
            val trust = PinningTrustManager(pin)
            var raw: Socket? = null
            try {
                val socket = try {
                    openTls(host, port, timeoutMs, trust, protocols = null).also { raw = it }
                } catch (e: SSLException) {
                    if (trust.pinMismatch) throw e
                    // Fallback: TLS 1.2 signs with PKCS#1 instead of PSS.
                    Log.w(TAG, "TLS to $host:$port failed, retrying with TLS 1.2: ${describe(e)}")
                    openTls(host, port, timeoutMs, trust, protocols = arrayOf("TLSv1.2")).also { raw = it }
                }
                Log.i(TAG, "TLS to $host:$port established: ${socket.session.protocol}")
                val peer = socket.session.peerCertificates.first().encoded
                val id = nextId.getAndIncrement()
                sockets[id] = socket
                main.post { result.success(mapOf("id" to id, "peerCertificate" to peer)) }
                startReader(id, socket)
            } catch (e: Exception) {
                runCatching { raw?.close() }
                val code = when {
                    trust.pinMismatch -> "CERT_MISMATCH"
                    e is SocketTimeoutException -> "TIMEOUT"
                    e is ConnectException || e is NoRouteToHostException || e is UnknownHostException -> "UNREACHABLE"
                    e is SSLException -> "TLS_REJECTED"
                    else -> "IO"
                }
                // Diagnostics only: exception types and messages, never key
                // material, certificates or pairing codes.
                Log.w(TAG, "connect $host:$port failed ($code): ${describe(e)}")
                main.post { result.error(code, e.javaClass.simpleName, null) }
            }
        }
    }

    /** Connects and completes the handshake; closes the socket on failure. */
    private fun openTls(
        host: String,
        port: Int,
        timeoutMs: Int,
        trust: X509TrustManager,
        protocols: Array<String>?,
    ): SSLSocket {
        val context = SSLContext.getInstance("TLS")
        context.init(arrayOf(KeystoreIdentity.keyManager()), arrayOf(trust), SecureRandom())
        val raw = Socket()
        try {
            raw.tcpNoDelay = true
            raw.connect(InetSocketAddress(host, port), timeoutMs)
            raw.soTimeout = timeoutMs
            val socket = context.socketFactory.createSocket(raw, host, port, true) as SSLSocket
            if (protocols != null) socket.enabledProtocols = protocols
            socket.startHandshake()
            // Liveness is enforced by the protocol's ping watchdog in Dart.
            socket.soTimeout = 0
            return socket
        } catch (e: Exception) {
            runCatching { raw.close() }
            throw e
        }
    }

    private fun startReader(id: Int, socket: SSLSocket) = Thread({
        val buffer = ByteArray(READ_BUFFER_BYTES)
        try {
            val input = socket.inputStream
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                emit(mapOf("id" to id, "type" to "data", "data" to buffer.copyOf(n)))
            }
            emit(mapOf("id" to id, "type" to "closed"))
        } catch (e: IOException) {
            // A socket closed by us is not an error.
            if (sockets.containsKey(id)) {
                // Under TLS 1.3 a rejected client certificate surfaces as an
                // SSL alert on the first read rather than during the handshake.
                val code = if (e is SSLException) "TLS_REJECTED" else "IO"
                Log.w(TAG, "socket $id read failed ($code): ${describe(e)}")
                emit(mapOf("id" to id, "type" to "error", "code" to code, "message" to e.javaClass.simpleName))
            } else {
                emit(mapOf("id" to id, "type" to "closed"))
            }
        } finally {
            close(id)
        }
    }, "tls-reader-$id").apply { isDaemon = true }.start()

    private fun write(call: MethodCall, result: MethodChannel.Result) {
        val socket = sockets[call.argument<Int>("id") ?: -1]
        val data = call.argument<ByteArray>("data")
        if (socket == null || data == null) {
            result.error("CLOSED", "connection closed", null)
            return
        }
        io.execute {
            try {
                synchronized(socket) {
                    socket.outputStream.write(data)
                    socket.outputStream.flush()
                }
                main.post { result.success(null) }
            } catch (e: IOException) {
                main.post { result.error("IO", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun close(id: Int) {
        val socket = sockets.remove(id) ?: return
        io.execute { runCatching { socket.close() } }
    }

    /** Exception chain as "Type: message <- Cause: message". */
    private fun describe(e: Throwable): String =
        generateSequence(e) { it.cause }.take(4)
            .joinToString(" <- ") { "${it.javaClass.simpleName}: ${it.message}" }

    fun dispose() {
        sockets.keys.toList().forEach(::close)
        io.shutdown()
    }
}
