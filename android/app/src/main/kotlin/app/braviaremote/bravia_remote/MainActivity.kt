package app.braviaremote.bravia_remote

import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var tls: TlsSocketBridge? = null
    private var speech: SpeechBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        tls = TlsSocketBridge(messenger)
        NsdDiscoveryBridge(applicationContext, messenger)
        speech = SpeechBridge(this, messenger)
        MethodChannel(messenger, "bravia_remote/identity").setMethodCallHandler { call, result ->
            // Keystore operations (especially first-time key generation) can
            // take a moment; keep them off the UI thread.
            Thread {
                try {
                    val value: Any? = when (call.method) {
                        "certificate" -> KeystoreIdentity.certificateDer()
                        "reset" -> KeystoreIdentity.reset().let { null }
                        else -> { runOnUiThread { result.notImplemented() }; return@Thread }
                    }
                    runOnUiThread { result.success(value) }
                } catch (e: Exception) {
                    runOnUiThread { result.error("KEYSTORE", e.javaClass.simpleName, null) }
                }
            }.start()
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SpeechBridge.PERMISSION_REQUEST_CODE) {
            speech?.onPermissionResult(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        tls?.dispose()
        tls = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
