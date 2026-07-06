package com.jiang.voiceinputbridge.speech

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer

internal enum class RecognizerMode(
    val wireValue: String,
    val note: String,
) {
    OnDevice(
        wireValue = "on_device",
        note = "This device can start the on-device recognizer while the app stays visible.",
    ),
    NetworkBacked(
        wireValue = "network_backed",
        note = "This device will use the system recognizer and may depend on network-backed speech services.",
    ),
}

internal enum class SpeechEventName(
    val wireValue: String,
) {
    ListeningStarted("listening_started"),
    PartialTranscript("partial_transcript"),
    Finalizing("finalizing"),
    FinalTranscript("final_transcript"),
    RecognizerError("recognizer_error"),
    ListeningStopped("listening_stopped"),
}

internal enum class SpeechStateHint(
    val wireValue: String,
) {
    Listening("listening"),
    Finalizing("finalizing"),
    ReadyToSend("ready_to_send"),
    Error("error"),
    Idle("idle"),
}

internal enum class StopReason(
    val wireValue: String,
) {
    UserStopped("user_stopped"),
    EndOfSpeech("end_of_speech"),
    FinalResultDelivered("final_result_delivered"),
    Timeout("timeout"),
    NoMatch("no_match"),
    Error("error"),
    Disposed("disposed"),
}

internal class AndroidSpeechRecognizer(
    private val context: Context,
    private val emitEvent: (Map<String, Any?>) -> Unit,
) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var speechRecognizer: SpeechRecognizer? = null
    private var isFinalizing = false
    private var activeMode: RecognizerMode? = null
    private var activeSessionId: Long? = null
    private var nextSessionId = 0L
    private var lastPartialText: String? = null
    private var pendingStopReason: StopReason? = null
    private var finalizationTimeoutRunnable: Runnable? = null

    fun inspectAvailability(): AvailabilitySnapshot {
        val recognizerAvailable = SpeechRecognizer.isRecognitionAvailable(context)
        val supportsOnDevice =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                SpeechRecognizer.isOnDeviceRecognitionAvailable(context)
        val selectedMode = when {
            !recognizerAvailable -> null
            supportsOnDevice -> RecognizerMode.OnDevice
            else -> RecognizerMode.NetworkBacked
        }
        val note = when {
            !recognizerAvailable ->
                "Android did not expose a compatible speech recognizer on this device."
            selectedMode == RecognizerMode.OnDevice -> RecognizerMode.OnDevice.note
            else -> RecognizerMode.NetworkBacked.note
        }

        return AvailabilitySnapshot(
            recognizerAvailable = recognizerAvailable,
            supportsOnDevice = supportsOnDevice,
            selectedMode = selectedMode,
            note = note,
        )
    }

    fun start(mode: RecognizerMode): StartSnapshot {
        if (activeSessionId != null) {
            throw SpeechBridgeException(
                code = "already_listening",
                message = "The Android speech recognizer already has an active session.",
            )
        }

        if (!SpeechRecognizer.isRecognitionAvailable(context)) {
            throw SpeechBridgeException(
                code = "recognizer_unavailable",
                message = "Android speech recognition is not available on this device.",
            )
        }

        val recognizer = speechRecognizer ?: createSpeechRecognizer()
        val intent = buildRecognizerIntent(mode)
        val sessionId = nextSessionId + 1

        nextSessionId = sessionId
        activeSessionId = sessionId
        activeMode = mode
        lastPartialText = null
        pendingStopReason = null
        isFinalizing = false
        cancelFinalizationTimeout()

        try {
            recognizer.startListening(intent)
        } catch (error: RuntimeException) {
            clearSessionState()
            throw SpeechBridgeException(
                code = "recognizer_runtime_failure",
                message = "The Android speech recognizer failed to start cleanly.",
            )
        }

        return StartSnapshot(
            mode = mode,
            note = when (mode) {
                RecognizerMode.OnDevice ->
                    "The Android speech bridge started with the on-device recognizer."
                RecognizerMode.NetworkBacked ->
                    "The Android speech bridge started with the system recognizer."
            },
        )
    }

    fun stop() {
        if (activeSessionId == null || isFinalizing) {
            return
        }

        pendingStopReason = StopReason.UserStopped
        transitionToFinalizing(
            stopReason = StopReason.UserStopped,
            note = "Speech recognition is finalizing after the user stopped listening.",
        )
        try {
            speechRecognizer?.stopListening()
        } catch (error: RuntimeException) {
            clearSessionState()
            throw SpeechBridgeException(
                code = "recognizer_runtime_failure",
                message = "The Android speech recognizer failed to stop cleanly.",
            )
        }
    }

    fun dispose() {
        val hadActiveSession = activeSessionId != null

        if (hadActiveSession) {
            emitSpeechEvent(
                eventName = SpeechEventName.ListeningStopped,
                legacyType = SpeechEventName.ListeningStopped.wireValue,
                stateHint = SpeechStateHint.Idle,
                stopReason = StopReason.Disposed,
                note = "Speech recognition stopped because the Android activity was disposed.",
                isTerminal = true,
            )
        }
        clearSessionState()
        try {
            speechRecognizer?.cancel()
            speechRecognizer?.destroy()
        } catch (_: RuntimeException) {
            // Best-effort cleanup on Activity teardown.
        }
        speechRecognizer = null
    }

    private fun buildRecognizerIntent(mode: RecognizerMode): Intent {
        return Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
            if (mode == RecognizerMode.OnDevice) {
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            }
        }
    }

    private fun createSpeechRecognizer(): SpeechRecognizer {
        try {
            return SpeechRecognizer.createSpeechRecognizer(context).also { recognizer ->
                recognizer.setRecognitionListener(
                    object : RecognitionListener {
                        override fun onReadyForSpeech(params: Bundle?) {
                            if (activeSessionId == null) {
                                return
                            }
                            emitSpeechEvent(
                                eventName = SpeechEventName.ListeningStarted,
                                legacyType = SpeechEventName.ListeningStarted.wireValue,
                                stateHint = SpeechStateHint.Listening,
                                note = "Android speech recognition is listening in the foreground.",
                                isTerminal = false,
                            )
                        }

                        override fun onBeginningOfSpeech() = Unit

                        override fun onRmsChanged(rmsdB: Float) = Unit

                        override fun onBufferReceived(buffer: ByteArray?) = Unit

                        override fun onEndOfSpeech() {
                            if (activeSessionId == null) {
                                return
                            }
                            transitionToFinalizing(
                                stopReason = pendingStopReason ?: StopReason.EndOfSpeech,
                                note = "Speech recognition detected the end of speech and is finalizing.",
                            )
                        }

                        override fun onError(error: Int) {
                            if (activeSessionId == null) {
                                return
                            }
                            val errorCode = mapErrorCode(error)
                            val stopReason = mapStopReason(error)

                            cancelFinalizationTimeout()
                            emitSpeechEvent(
                                eventName = SpeechEventName.RecognizerError,
                                legacyType = SpeechEventName.RecognizerError.wireValue,
                                stateHint = SpeechStateHint.Error,
                                stopReason = stopReason,
                                note = mapErrorMessage(error),
                                errorCode = errorCode,
                                partialText = lastPartialText,
                                previewText = lastPartialText,
                                isTerminal = true,
                            )
                            clearSessionState()
                        }

                        override fun onResults(results: Bundle?) {
                            if (activeSessionId == null) {
                                return
                            }
                            val transcripts = extractTranscripts(results)
                            val finalText = transcripts.firstOrNull()?.trim().orEmpty()

                            cancelFinalizationTimeout()
                            if (!isFinalizing) {
                                transitionToFinalizing(
                                    stopReason = pendingStopReason ?: StopReason.EndOfSpeech,
                                    note = "Speech recognition is finalizing the captured utterance.",
                                )
                            }
                            if (finalText.isBlank()) {
                                emitSpeechEvent(
                                    eventName = SpeechEventName.RecognizerError,
                                    legacyType = SpeechEventName.RecognizerError.wireValue,
                                    stateHint = SpeechStateHint.Error,
                                    stopReason = StopReason.NoMatch,
                                    note = "The recognizer finished without returning final transcript text.",
                                    errorCode = "no_match",
                                    partialText = lastPartialText,
                                    previewText = lastPartialText,
                                    isTerminal = true,
                                )
                                clearSessionState()
                                return
                            }

                            emitSpeechEvent(
                                eventName = SpeechEventName.FinalTranscript,
                                legacyType = SpeechEventName.ListeningStopped.wireValue,
                                stateHint = SpeechStateHint.ReadyToSend,
                                stopReason = pendingStopReason ?: StopReason.FinalResultDelivered,
                                note = "Android speech recognition produced a final transcript candidate.",
                                finalText = finalText,
                                previewText = finalText,
                                transcriptAlternatives = transcripts,
                                isTerminal = true,
                            )
                            clearSessionState()
                        }

                        override fun onPartialResults(partialResults: Bundle?) {
                            if (activeSessionId == null || isFinalizing) {
                                return
                            }
                            val transcripts = extractTranscripts(partialResults)
                            val partialText = transcripts.firstOrNull()?.trim().orEmpty()

                            if (partialText.isBlank() || partialText == lastPartialText) {
                                return
                            }

                            lastPartialText = partialText
                            emitSpeechEvent(
                                eventName = SpeechEventName.PartialTranscript,
                                legacyType = SpeechEventName.ListeningStarted.wireValue,
                                stateHint = SpeechStateHint.Listening,
                                stopReason = pendingStopReason,
                                note = "Android speech recognition updated the local transcript preview.",
                                partialText = partialText,
                                previewText = partialText,
                                transcriptAlternatives = transcripts,
                                isTerminal = false,
                            )
                        }

                        override fun onEvent(eventType: Int, params: Bundle?) = Unit
                    },
                )
            }.also {
                speechRecognizer = it
            }
        } catch (error: RuntimeException) {
            throw SpeechBridgeException(
                code = "recognizer_runtime_failure",
                message = "The Android speech recognizer could not be initialized on this device.",
            )
        }
    }

    private fun transitionToFinalizing(
        stopReason: StopReason,
        note: String,
    ) {
        if (activeSessionId == null || isFinalizing) {
            return
        }

        pendingStopReason = stopReason
        isFinalizing = true
        scheduleFinalizationTimeout()
        emitSpeechEvent(
            eventName = SpeechEventName.Finalizing,
            legacyType = SpeechEventName.ListeningStarted.wireValue,
            stateHint = SpeechStateHint.Finalizing,
            stopReason = stopReason,
            note = note,
            partialText = lastPartialText,
            previewText = lastPartialText,
            timeoutMs = FINALIZATION_TIMEOUT_MS,
            isTerminal = false,
        )
    }

    private fun emitSpeechEvent(
        eventName: SpeechEventName,
        legacyType: String,
        stateHint: SpeechStateHint,
        note: String,
        stopReason: StopReason? = null,
        errorCode: String? = null,
        partialText: String? = null,
        finalText: String? = null,
        previewText: String? = null,
        transcriptAlternatives: List<String>? = null,
        timeoutMs: Long? = null,
        isTerminal: Boolean,
    ) {
        // Keep `type` on legacy values until the Flutter parser reads `event_name`.
        val payload = linkedMapOf<String, Any?>(
            "type" to legacyType,
            "event_name" to eventName.wireValue,
            "state_hint" to stateHint.wireValue,
            "session_id" to activeSessionId,
            "mode_used" to activeMode?.wireValue,
            "note" to note,
            "is_terminal" to isTerminal,
        )

        stopReason?.let { payload["stop_reason"] = it.wireValue }
        errorCode?.let { payload["error_code"] = it }
        partialText?.let { payload["partial_text"] = it }
        finalText?.let { payload["final_text"] = it }
        previewText?.let { payload["preview_text"] = it }
        transcriptAlternatives?.takeIf { it.isNotEmpty() }?.let {
            payload["transcript_alternatives"] = it
        }
        timeoutMs?.let { payload["timeout_ms"] = it }

        emitEvent(payload)
    }

    private fun extractTranscripts(results: Bundle?): List<String> {
        return results
            ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
            ?.map { it.trim() }
            ?.filter { it.isNotEmpty() }
            .orEmpty()
    }

    private fun scheduleFinalizationTimeout() {
        cancelFinalizationTimeout()
        val sessionId = activeSessionId ?: return

        finalizationTimeoutRunnable = Runnable {
            if (activeSessionId != sessionId || !isFinalizing) {
                return@Runnable
            }

            emitSpeechEvent(
                eventName = SpeechEventName.RecognizerError,
                legacyType = SpeechEventName.RecognizerError.wireValue,
                stateHint = SpeechStateHint.Error,
                stopReason = StopReason.Timeout,
                note = "Speech recognition did not finish before the finalization timeout.",
                errorCode = "finalization_timeout",
                partialText = lastPartialText,
                previewText = lastPartialText,
                timeoutMs = FINALIZATION_TIMEOUT_MS,
                isTerminal = true,
            )
            clearSessionState()
            try {
                speechRecognizer?.cancel()
            } catch (_: RuntimeException) {
                // Ignore cleanup failures after a timeout has already been surfaced.
            }
        }
        mainHandler.postDelayed(finalizationTimeoutRunnable!!, FINALIZATION_TIMEOUT_MS)
    }

    private fun cancelFinalizationTimeout() {
        finalizationTimeoutRunnable?.let(mainHandler::removeCallbacks)
        finalizationTimeoutRunnable = null
    }

    private fun clearSessionState() {
        cancelFinalizationTimeout()
        isFinalizing = false
        activeMode = null
        activeSessionId = null
        lastPartialText = null
        pendingStopReason = null
    }

    private fun mapStopReason(error: Int): StopReason {
        return when (error) {
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT,
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> StopReason.Timeout
            SpeechRecognizer.ERROR_NO_MATCH -> StopReason.NoMatch
            else -> StopReason.Error
        }
    }

    private fun mapErrorCode(error: Int): String {
        return when (error) {
            SpeechRecognizer.ERROR_AUDIO -> "audio"
            SpeechRecognizer.ERROR_CLIENT -> "client"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permission"
            SpeechRecognizer.ERROR_NETWORK -> "network"
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network_timeout"
            SpeechRecognizer.ERROR_NO_MATCH -> "no_match"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
            SpeechRecognizer.ERROR_SERVER -> "server"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "speech_timeout"
            else -> "unknown"
        }
    }

    private fun mapErrorMessage(error: Int): String {
        return when (error) {
            SpeechRecognizer.ERROR_AUDIO ->
                "The Android speech recognizer could not read microphone audio."
            SpeechRecognizer.ERROR_CLIENT ->
                "The Android speech recognizer reported a client-side failure."
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                "Microphone permission is missing for Android speech recognition."
            SpeechRecognizer.ERROR_NETWORK ->
                "The system recognizer reported a network failure."
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT ->
                "The system recognizer timed out while waiting on the network."
            SpeechRecognizer.ERROR_NO_MATCH ->
                "The recognizer did not capture enough speech to produce a result."
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY ->
                "The Android recognizer is already busy with another request."
            SpeechRecognizer.ERROR_SERVER ->
                "The system recognizer reported a server-side failure."
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT ->
                "Speech input timed out without detecting speech."
            else ->
                "The Android speech recognizer reported an unexpected error."
        }
    }

    companion object {
        private const val FINALIZATION_TIMEOUT_MS = 4_000L
    }
}

internal data class AvailabilitySnapshot(
    val recognizerAvailable: Boolean,
    val supportsOnDevice: Boolean,
    val selectedMode: RecognizerMode?,
    val note: String,
)

internal data class StartSnapshot(
    val mode: RecognizerMode,
    val note: String,
)

internal class SpeechBridgeException(
    val code: String,
    override val message: String,
) : IllegalStateException(message)
