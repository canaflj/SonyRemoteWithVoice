package app.braviaremote.bravia_remote

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Android SpeechRecognizer for one utterance at a time.
 *
 * Privacy: the microphone is open only between `listen` and the final
 * result / error / cancel. No audio is stored. Unless Dart passes
 * onDevice=false (only after the user opted in to cloud recognition), only
 * the on-device recogniser is used, so audio never leaves the phone.
 */
class SpeechBridge(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val PERMISSION_REQUEST_CODE = 4711
        private const val MAX_RESULTS = 3
    }

    private var recognizer: SpeechRecognizer? = null
    private var sink: EventChannel.EventSink? = null
    private var pendingPermission: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "bravia_remote/speech").setMethodCallHandler(this)
        EventChannel(messenger, "bravia_remote/speech_events").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) {
        sink = null
        destroy()
    }

    private fun emit(type: String, extra: Map<String, Any?> = emptyMap()) {
        sink?.success(mapOf("type" to type) + extra)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "ensurePermission" -> ensurePermission(result)
            "availability" -> availability(call.argument<String>("language") ?: "en-US", result)
            "downloadLanguage" -> downloadLanguage(call.argument<String>("language") ?: "en-US", result)
            "listen" -> {
                listen(call.argument<String>("language") ?: "en-US", call.argument<Boolean>("onDevice") != false)
                result.success(null)
            }
            "cancel" -> {
                recognizer?.cancel()
                destroy()
                emit("end")
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun hasPermission() =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    private fun ensurePermission(result: MethodChannel.Result) {
        if (hasPermission()) return result.success(true)
        if (pendingPermission != null) return result.error("BUSY", "permission request in progress", null)
        pendingPermission = result
        activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST_CODE)
    }

    /** Called by MainActivity.onRequestPermissionsResult. */
    fun onPermissionResult(granted: Boolean) {
        pendingPermission?.success(granted)
        pendingPermission = null
    }

    private fun onDeviceAvailable() =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    private fun recognizerIntent(language: String, preferOffline: Boolean) =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, MAX_RESULTS)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, preferOffline)
        }

    private fun availability(language: String, result: MethodChannel.Result) {
        val onDevice = onDeviceAvailable()
        val cloud = SpeechRecognizer.isRecognitionAvailable(activity)
        fun reply(lang: String) = result.success(mapOf("onDevice" to onDevice, "language" to lang, "cloud" to cloud))
        if (!onDevice || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return reply(if (onDevice) "unknown" else "unsupported")
        }
        val probe = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        var replied = false
        probe.checkRecognitionSupport(
            recognizerIntent(language, preferOffline = true),
            activity.mainExecutor,
            object : RecognitionSupportCallback {
                override fun onSupportResult(support: RecognitionSupport) {
                    if (replied) return
                    replied = true
                    val status = when {
                        support.installedOnDeviceLanguages.any { it.equals(language, true) } -> "installed"
                        support.supportedOnDeviceLanguages.any { it.equals(language, true) } ||
                            support.pendingOnDeviceLanguages.any { it.equals(language, true) } -> "downloadable"
                        else -> "unsupported"
                    }
                    probe.destroy()
                    reply(status)
                }

                override fun onError(error: Int) {
                    if (replied) return
                    replied = true
                    probe.destroy()
                    reply("unknown")
                }
            },
        )
    }

    private fun downloadLanguage(language: String, result: MethodChannel.Result) {
        if (!onDeviceAvailable() || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return result.success(false)
        }
        val probe = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
        probe.triggerModelDownload(recognizerIntent(language, preferOffline = true))
        probe.destroy()
        result.success(true)
    }

    /**
     * [onDevice] = true uses only the on-device recogniser (audio stays on the
     * phone). Dart passes false only after the user enabled cloud recognition.
     */
    private fun listen(language: String, onDevice: Boolean) {
        destroy()
        if (!hasPermission()) return emitError("permissionDenied")
        val created = when {
            onDevice && onDeviceAvailable() -> SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            !onDevice && SpeechRecognizer.isRecognitionAvailable(activity) ->
                SpeechRecognizer.createSpeechRecognizer(activity)
            else -> return emitError("unavailable")
        }
        recognizer = created
        created.setRecognitionListener(Listener())
        created.startListening(recognizerIntent(language, preferOffline = onDevice))
    }

    private fun emitError(kind: String) {
        emit("error", mapOf("kind" to kind))
        destroy()
    }

    private fun destroy() {
        recognizer?.destroy()
        recognizer = null
    }

    private inner class Listener : RecognitionListener {
        override fun onReadyForSpeech(params: Bundle?) = emit("listening")
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() = emit("processing")

        override fun onPartialResults(partialResults: Bundle?) {
            val text = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
            if (!text.isNullOrBlank()) emit("partial", mapOf("text" to text))
        }

        override fun onResults(results: Bundle?) {
            val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
            if (text.isNullOrBlank()) emitError("noMatch") else {
                emit("final", mapOf("text" to text))
                destroy()
            }
        }

        override fun onError(error: Int) = emitError(
            when (error) {
                SpeechRecognizer.ERROR_NO_MATCH -> "noMatch"
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "noSpeech"
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permissionDenied"
                SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
                SpeechRecognizer.ERROR_SERVER, SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> "network"
                SpeechRecognizer.ERROR_RECOGNIZER_BUSY, SpeechRecognizer.ERROR_TOO_MANY_REQUESTS -> "busy"
                SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                    "languageUnavailable"
                else -> "other"
            },
        )

        override fun onEvent(eventType: Int, params: Bundle?) {}
    }
}
