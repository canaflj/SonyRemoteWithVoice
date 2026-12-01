package app.braviaremote.bravia_remote

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import java.util.ArrayDeque

/**
 * Browses `_androidtvremote2._tcp` (the Android TV Remote Service) with the
 * platform mDNS stack. Discovery runs only while Dart listens. NsdManager
 * resolves one service at a time on older Android versions, so resolves are
 * queued.
 */
class NsdDiscoveryBridge(context: Context, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private companion object {
        const val SERVICE_TYPE = "_androidtvremote2._tcp."
        const val MAX_QUEUED_RESOLVES = 32
    }

    private val nsd = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val main = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<NsdServiceInfo>()
    private var resolving = false
    private var sink: EventChannel.EventSink? = null
    private var listener: NsdManager.DiscoveryListener? = null

    init {
        EventChannel(messenger, "bravia_remote/nsd_events").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val discovery = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(info: NsdServiceInfo) = main.post { enqueue(info) }.let {}
            override fun onServiceLost(info: NsdServiceInfo) =
                emit(mapOf("name" to info.serviceName, "lost" to true))
            override fun onDiscoveryStarted(serviceType: String) {}
            override fun onDiscoveryStopped(serviceType: String) {}
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                main.post { sink?.error("DISCOVERY_FAILED", "NSD error $errorCode", null) }
            }
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}
        }
        listener = discovery
        nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discovery)
    }

    override fun onCancel(arguments: Any?) {
        listener?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        listener = null
        sink = null
        pending.clear()
    }

    private fun emit(event: Map<String, Any?>) = main.post { sink?.success(event) }.let {}

    private fun enqueue(info: NsdServiceInfo) {
        if (pending.size < MAX_QUEUED_RESOLVES) pending.add(info)
        resolveNext()
    }

    @Suppress("DEPRECATION") // resolveService is the only API below Android 14.
    private fun resolveNext() {
        if (resolving || listener == null) return
        val next = pending.poll() ?: return
        resolving = true
        nsd.resolveService(next, object : NsdManager.ResolveListener {
            override fun onServiceResolved(info: NsdServiceInfo) {
                val address = info.host?.hostAddress
                if (address != null) {
                    emit(mapOf("name" to info.serviceName, "host" to address, "port" to info.port))
                }
                done()
            }
            override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) = done()
        })
    }

    private fun done() = main.post {
        resolving = false
        resolveNext()
    }.let {}
}
