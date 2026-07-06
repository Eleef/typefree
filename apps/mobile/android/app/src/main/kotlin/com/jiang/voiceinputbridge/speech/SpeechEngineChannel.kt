package com.jiang.voiceinputbridge.speech

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.result.ActivityResultCallback
import androidx.activity.result.ActivityResultCaller
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import com.jiang.voiceinputbridge.MainActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class SpeechEngineChannel(
    private val activity: MainActivity,
    binaryMessenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val methodChannel =
        MethodChannel(binaryMessenger, METHOD_CHANNEL_NAME)
    private val eventChannel =
        EventChannel(binaryMessenger, EVENT_CHANNEL_NAME)
    private val speechRecognizer =
        AndroidSpeechRecognizer(activity) { payload ->
            activity.runOnUiThread {
                eventSink?.success(payload)
            }
        }
    private val preferences =
        activity.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)

    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val permissionLauncher: ActivityResultLauncher<String> =
        (activity as ActivityResultCaller).registerForActivityResult(
            ActivityResultContracts.RequestPermission(),
            ActivityResultCallback<Boolean> {
                val result = pendingPermissionResult
                pendingPermissionResult = null
                result?.success(
                    mapOf(
                        "permission_status" to currentPermissionStatus(),
                    ),
                )
            },
        )

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "inspectAvailability" -> result.success(buildAvailabilityPayload())
                "requestMicrophonePermission" -> requestMicrophonePermission(result)
                "openApplicationSettings" -> {
                    openApplicationSettings()
                    result.success(null)
                }
                "startForegroundRecognition" -> result.success(startForegroundRecognition())
                "stopRecognition" -> {
                    speechRecognizer.stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: SpeechBridgeException) {
            result.error(error.code, error.message, null)
        } catch (error: RuntimeException) {
            result.error(
                "bridge_runtime_failure",
                error.message ?: "Android speech bridge failed with a runtime exception.",
                null,
            )
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    fun dispose() {
        pendingPermissionResult?.error(
            "channel_disposed",
            "SpeechEngineChannel was disposed before permission flow completed.",
            null,
        )
        pendingPermissionResult = null
        speechRecognizer.dispose()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
    }

    private fun buildAvailabilityPayload(): Map<String, Any?> {
        val availability = speechRecognizer.inspectAvailability()
        return mapOf(
            "permission_status" to currentPermissionStatus(),
            "recognizer_available" to availability.recognizerAvailable,
            "supports_on_device" to availability.supportsOnDevice,
            "selected_mode" to availability.selectedMode?.wireValue,
            "availability_note" to availability.note,
        )
    }

    private fun requestMicrophonePermission(result: MethodChannel.Result) {
        if (hasRecordAudioPermission()) {
            result.success(mapOf("permission_status" to "granted"))
            return
        }

        if (pendingPermissionResult != null) {
            result.error(
                "permission_request_in_progress",
                "Microphone permission is already being requested.",
                null,
            )
            return
        }

        pendingPermissionResult = result
        preferences.edit().putBoolean(HAS_REQUESTED_PERMISSION_KEY, true).apply()
        permissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
    }

    private fun startForegroundRecognition(): Map<String, Any?> {
        if (!activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
            throw SpeechBridgeException(
                code = "foreground_required",
                message = "Android speech recognition only starts while the app is visible in the foreground.",
            )
        }

        if (!hasRecordAudioPermission()) {
            throw SpeechBridgeException(
                code = "permission_denied",
                message = "Microphone permission has not been granted.",
            )
        }

        val availability = speechRecognizer.inspectAvailability()
        val mode = availability.selectedMode ?: throw SpeechBridgeException(
            code = "recognizer_unavailable",
            message = "Android did not expose a compatible speech recognizer.",
        )
        val start = speechRecognizer.start(mode)
        return mapOf(
            "mode_used" to start.mode.wireValue,
            "note" to start.note,
        )
    }

    private fun openApplicationSettings() {
        try {
            activity.startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", activity.packageName, null),
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
        } catch (error: RuntimeException) {
            throw SpeechBridgeException(
                code = "settings_unavailable",
                message = "Android settings could not be opened from the speech bridge.",
            )
        }
    }

    private fun hasRecordAudioPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.RECORD_AUDIO,
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun currentPermissionStatus(): String {
        if (hasRecordAudioPermission()) {
            return "granted"
        }

        val requestedBefore =
            preferences.getBoolean(HAS_REQUESTED_PERMISSION_KEY, false)
        return if (
            requestedBefore &&
                !activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO)
        ) {
            "permanently_denied"
        } else {
            "denied"
        }
    }

    companion object {
        private const val PREFERENCES_NAME = "voiceinputbridge_speech"
        private const val HAS_REQUESTED_PERMISSION_KEY = "has_requested_microphone_permission"
        private const val METHOD_CHANNEL_NAME = "voiceinputbridge/speech_engine"
        private const val EVENT_CHANNEL_NAME = "voiceinputbridge/speech_engine_events"
    }
}
