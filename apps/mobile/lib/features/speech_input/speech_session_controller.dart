import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/features/speech_input/speech_session_state.dart';
import 'package:mobile/features/speech_input/speech_settings_store.dart';
import 'package:mobile/features/speech_input/transcript_composer.dart';
import 'package:mobile/l10n/app_localizations.dart';

class SpeechSessionController extends ChangeNotifier {
  SpeechSessionController({
    required SpeechEngine speechEngine,
    PairingClient? pairingClient,
    TranscriptComposer? transcriptComposer,
    SpeechSettingsStore? settingsStore,
    AppLifecycleState initialLifecycleState = AppLifecycleState.resumed,
    Duration finalizingTimeout = const Duration(seconds: 4),
  }) : _speechEngine = speechEngine,
       _pairingClient = pairingClient ?? _InertPairingClient(),
       _transcriptComposer = transcriptComposer ?? TranscriptComposer(),
       _settingsStore = settingsStore ?? SpeechSettingsStore(),
       _lifecycleState = initialLifecycleState,
       _finalizingTimeout = finalizingTimeout {
    _eventSubscription = _speechEngine.events.listen(_handleSpeechEvent);
    _bridgeSubscription = _pairingClient.connectionStates.listen(
      _handleBridgeConnectionState,
    );
    _state = _state.copyWith(
      bridgeConnection: _pairingClient.currentConnectionState,
    );
    _init();
  }

  Future<void> _init() async {
    _reviewMode = await _settingsStore.loadReviewBeforeSend();
    _setState(_state.copyWith(reviewBeforeSend: _reviewMode));
    await _restoreSessionIfNeeded();
    unawaited(refreshAvailability());
  }

  Future<void> _restoreSessionIfNeeded() async {
    final inFlight = _restoreInFlight;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final restore = _pairingClient.restoreTrustedSession();
    _restoreInFlight = restore;
    try {
      await restore;
    } finally {
      if (identical(_restoreInFlight, restore)) {
        _restoreInFlight = null;
      }
    }
  }

  final SpeechEngine _speechEngine;
  final PairingClient _pairingClient;
  final TranscriptComposer _transcriptComposer;
  final Duration _finalizingTimeout;
  final SpeechSettingsStore _settingsStore;

  StreamSubscription<SpeechEngineEvent>? _eventSubscription;
  StreamSubscription<BridgeConnectionState>? _bridgeSubscription;
  Timer? _finalizationTimer;
  AppLifecycleState _lifecycleState;
  bool _shouldRefreshAfterSettings = false;
  SpeechSessionState? _compatibilityReturnState;
  SpeechSessionState _state = SpeechSessionState.initial();
  String? _lastAutoSentText;
  String? _blockedAutoSendText;
  Timer? _autoSendDebounce;
  bool _reviewMode = false;
  Locale _locale = const Locale('zh', 'CN');
  Future<void>? _restoreInFlight;
  bool _manualTextComposing = false;
  bool _manualAutoSendLocked = false;

  SpeechSessionState get state => _state;
  SpeechSessionState get automationSnapshot => _state;
  bool get reviewBeforeSend => _reviewMode;
  AppLocalizations get _l10n => AppLocalizations.lookup(_locale);

  void updateLocale(Locale locale) {
    if (_locale.languageCode == locale.languageCode &&
        _locale.countryCode == locale.countryCode) {
      return;
    }
    _locale = locale;
    notifyListeners();
  }

  Future<void> setReviewBeforeSend(bool value) async {
    _reviewMode = value;
    await _settingsStore.saveReviewBeforeSend(value);
    _setState(_state.copyWith(reviewBeforeSend: value));
    _scheduleAutoSend(
      immediate: false,
      reason: 'Review mode changed.',
      candidate: _state.unifiedText,
    );
  }

  void updateUnifiedEditingValue(TextEditingValue value) {
    final normalized = value.text.trim();
    final isComposing = value.composing.isValid && !value.composing.isCollapsed;
    final composingJustCommitted = _manualTextComposing && !isComposing;
    _manualTextComposing = isComposing;

    if (normalized.isEmpty) {
      _manualAutoSendLocked = false;
      _blockedAutoSendText = null;
    }

    _applyUnifiedTextUpdate(value.text);
    if (_reviewMode || normalized.isEmpty) {
      return;
    }

    if (isComposing) {
      _cancelAutoSendDebounce();
      return;
    }

    if (_manualAutoSendLocked) {
      _cancelAutoSendDebounce();
      return;
    }

    if (composingJustCommitted || !_manualAutoSendLocked) {
      _scheduleAutoSend(
        immediate: false,
        reason: composingJustCommitted
            ? 'Manual composing committed.'
            : 'Manual text changed.',
        candidate: value.text,
      );
    }
  }

  void updateUnifiedText(String value) {
    _applyUnifiedTextUpdate(value);
    final trimmed = value;
    if (_reviewMode || trimmed.trim().isEmpty) {
      return;
    }
    if (_manualAutoSendLocked) {
      _cancelAutoSendDebounce();
      return;
    }
    _scheduleAutoSend(
      immediate: false,
      reason: 'Manual text changed.',
      candidate: trimmed,
    );
  }

  void _applyUnifiedTextUpdate(String value) {
    final trimmed = value;
    if (_blockedAutoSendText != null &&
        trimmed.trim() != _blockedAutoSendText) {
      _blockedAutoSendText = null;
    }
    final nextState = _state.copyWith(
      status: _state.status == SpeechSessionStatus.checking
          ? SpeechSessionStatus.ready
          : _state.status,
      title: _state.hasTrustedDesktop
          ? _l10n.text('speechStatusReadyPairedTitle')
          : _l10n.text('speechStatusReadyUnpairedTitle'),
      message: _state.hasTrustedDesktop
          ? _l10n.text('speechStatusReadyPairedMessage')
          : _l10n.text('speechStatusReadyUnpairedMessage'),
      primaryActionLabel: _state.status == SpeechSessionStatus.listening
          ? _state.primaryActionLabel
          : _l10n.actionStartVoice,
      primaryActionEnabled:
          _state.status != SpeechSessionStatus.checking &&
          _state.status != SpeechSessionStatus.starting &&
          _state.status != SpeechSessionStatus.finalizing,
      compatibilityDraft: trimmed,
      candidateTranscript: trimmed,
      confirmedCandidateTranscript: value.trim() != _lastAutoSentText
          ? ''
          : _state.confirmedCandidateTranscript,
      finalTranscript:
          _state.textSource == SpeechTextSource.speech &&
              _state.finalTranscript.isNotEmpty
          ? _state.finalTranscript
          : '',
      confirmationStage: _reviewMode && trimmed.trim().isNotEmpty
          ? SpeechConfirmationStage.review
          : SpeechConfirmationStage.none,
      textSource: SpeechTextSource.manual,
      sendStage:
          trimmed.trim() == _lastAutoSentText &&
              _state.sendStage == SpeechSendStage.delivered
          ? SpeechSendStage.delivered
          : (_state.hasSendFailure &&
                    trimmed.trim() == _state.unifiedText.trim()
                ? _state.sendStage
                : SpeechSendStage.idle),
      sendMessage:
          trimmed.trim() == _lastAutoSentText &&
              _state.sendStage == SpeechSendStage.delivered
          ? _state.sendMessage
          : (_state.hasSendFailure &&
                    trimmed.trim() == _state.unifiedText.trim()
                ? _state.sendMessage
                : ''),
      sendAttempts:
          trimmed.trim() == _lastAutoSentText &&
              _state.sendStage == SpeechSendStage.delivered
          ? _state.sendAttempts
          : 0,
      reviewBeforeSend: _reviewMode,
    );
    _setState(nextState);
  }

  Future<void> retryCurrentText() async {
    final candidate = _state.unifiedText.trim();
    if (candidate.isEmpty) {
      return;
    }
    await _sendTextInternal(
      candidate,
      textSource: _state.textSource,
      isRetry: true,
    );
  }

  Future<void> syncCurrentTextNow() async {
    final candidate = _state.unifiedText.trim();
    if (candidate.isEmpty || !_state.bridgeReady) {
      return;
    }
    await _sendTextInternal(
      candidate,
      textSource: _state.textSource,
      isRetry: false,
    );
  }

  Future<void> handlePrimaryAction() async {
    switch (_state.status) {
      case SpeechSessionStatus.listening:
        await stopVoiceInput();
        return;
      case SpeechSessionStatus.checking ||
          SpeechSessionStatus.starting ||
          SpeechSessionStatus.finalizing:
        return;
      case SpeechSessionStatus.readyToSend:
        if (_state.textSource == SpeechTextSource.compatibility &&
            _state.primaryActionEnabled &&
            _state.sendStage == SpeechSendStage.delivered) {
          _restoreCompatibilityFallback(
            message: _l10n.text('speechCompatibilityDiscarded'),
            clearCompatibilityDraft: true,
          );
          return;
        }
        if (_state.primaryActionEnabled) {
          await startVoiceInput();
        }
        return;
      case SpeechSessionStatus.unavailable:
        await refreshAvailability();
        return;
      case SpeechSessionStatus.permissionRequired:
        if (_state.permissionStatus ==
            SpeechPermissionStatus.permanentlyDenied) {
          if (_shouldRefreshAfterSettings) {
            _shouldRefreshAfterSettings = false;
            await refreshAvailability();
            return;
          }
          await _openApplicationSettings();
          return;
        }
        await startVoiceInput();
        return;
      case SpeechSessionStatus.recoverableError ||
          SpeechSessionStatus.ready ||
          SpeechSessionStatus.foregroundRequired ||
          SpeechSessionStatus.failure:
        await startVoiceInput();
        return;
    }
  }

  Future<void> refreshAvailability() async {
    _cancelFinalizationTimer();
    _shouldRefreshAfterSettings = false;
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.checking,
        title: _l10n.text('speechCheckingAvailabilityTitle'),
        message: _l10n.text('speechCheckingAvailabilityMessage'),
        primaryActionLabel: _l10n.actionChecking,
        primaryActionEnabled: false,
      ),
    );

    try {
      final availability = await _speechEngine.inspectAvailability();
      _setState(_mapAvailabilityToState(availability));
    } on SpeechEngineException catch (error) {
      _setFailureState(
        title: _l10n.text('speechBridgeUnavailableTitle'),
        message: _l10n.interpolate('speechBridgeUnavailableMessage', {
          'detail': error.message,
        }),
      );
    }
  }

  Future<void> startVoiceInput() async {
    _cancelFinalizationTimer();
    _shouldRefreshAfterSettings = false;
    _compatibilityReturnState = null;
    _resetTranscriptDraft();
    if (!_isForegroundActive) {
      _setState(
        _state.copyWith(
          status: SpeechSessionStatus.foregroundRequired,
          title: _l10n.text('speechForegroundRequiredTitle'),
          message: _l10n.text('speechForegroundRequiredMessage'),
          primaryActionLabel: _l10n.actionReturnToApp,
          primaryActionEnabled: true,
          clearPartialTranscript: true,
          clearFinalTranscript: true,
          clearCandidateTranscript: true,
          clearConfirmedCandidateTranscript: true,
          clearCompatibilityDraft: true,
          confirmationStage: SpeechConfirmationStage.none,
          textSource: SpeechTextSource.speech,
          clearSendState: true,
        ),
      );
      return;
    }

    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.checking,
        title: _l10n.text('speechCheckingMicTitle'),
        message: _l10n.text('speechCheckingMicMessage'),
        primaryActionLabel: _l10n.actionChecking,
        primaryActionEnabled: false,
        clearPartialTranscript: true,
        clearFinalTranscript: true,
        clearCandidateTranscript: true,
        clearConfirmedCandidateTranscript: true,
        clearCompatibilityDraft: true,
        confirmationStage: SpeechConfirmationStage.none,
        textSource: SpeechTextSource.speech,
        clearSendState: true,
      ),
    );

    try {
      var availability = await _speechEngine.inspectAvailability();
      if (availability.permissionStatus ==
          SpeechPermissionStatus.permanentlyDenied) {
        _setState(_mapAvailabilityToState(availability));
        return;
      }

      if (availability.permissionStatus == SpeechPermissionStatus.denied) {
        final permission = await _speechEngine.requestMicrophonePermission();
        if (permission == SpeechPermissionStatus.permanentlyDenied) {
          _setState(
            _buildPermissionRequiredState(
              permissionStatus: permission,
              note:
                  'Android is no longer showing the runtime prompt for microphone access.',
              selectedMode: availability.selectedMode,
            ),
          );
          return;
        }
        availability = await _speechEngine.inspectAvailability();
        if (permission != SpeechPermissionStatus.granted ||
            availability.permissionStatus != SpeechPermissionStatus.granted) {
          _setState(_mapAvailabilityToState(availability));
          return;
        }
      }

      if (!availability.recognizerAvailable ||
          availability.selectedMode == null) {
        _setState(_mapAvailabilityToState(availability));
        return;
      }

      _setState(
        _state.copyWith(
          status: SpeechSessionStatus.starting,
          title: _l10n.text('speechStartingTitle'),
          message: _l10n.interpolate('speechStartingMessage', {
            'mode': _modeLabel(availability.selectedMode),
          }),
          primaryActionLabel: _l10n.actionStarting,
          primaryActionEnabled: false,
          selectedMode: availability.selectedMode,
          permissionStatus: availability.permissionStatus,
        ),
      );

      final receipt = await _speechEngine.startForegroundRecognition();
      _setState(
        _state.copyWith(
          status: SpeechSessionStatus.listening,
          title: _l10n.text('speechListeningTitle'),
          message: receipt.note,
          primaryActionLabel: _l10n.actionStopVoice,
          primaryActionEnabled: true,
          selectedMode: receipt.modeUsed,
          permissionStatus: SpeechPermissionStatus.granted,
        ),
      );
    } on SpeechEngineException catch (error) {
      _setFailureState(
        title: _l10n.text('speechCouldNotStartTitle'),
        message: _mapSpeechEngineFailure(error),
      );
    }
  }

  Future<void> stopVoiceInput() async {
    try {
      await _speechEngine.stopRecognition();
      _enterFinalizingState(note: _l10n.text('speechFinalizingMessage'));
    } on SpeechEngineException catch (error) {
      _setRecoverableErrorState(
        title: _l10n.text('speechNeedsRetryTitle'),
        message: error.message,
      );
    }
  }

  void beginCandidateEditing() {
    final seed = _currentCandidateSeed;
    if (seed.isEmpty) {
      return;
    }

    _setState(
      _state.copyWith(
        title: _l10n.text('speechEditFinalTitle'),
        message: _state.textSource == SpeechTextSource.compatibility
            ? _l10n.text('speechEditCompatibilityMessage')
            : _l10n.text('speechEditCandidateMessage'),
        primaryActionLabel: _l10n.reviewEditTitle,
        primaryActionEnabled: false,
        candidateTranscript: seed,
        confirmationStage: SpeechConfirmationStage.editing,
        clearSendState: true,
      ),
    );
  }

  void updateCompatibilityDraft(String value) {
    if (value == _state.compatibilityDraft) {
      return;
    }
    _setState(_state.copyWith(compatibilityDraft: value));
  }

  void stageCompatibilityDraft() {
    if (!_state.canUseCompatibilityFallback ||
        !_state.canStageCompatibilityDraft) {
      return;
    }

    _compatibilityReturnState = _state;
    _setCompatibilityReviewState(
      note: _l10n.text('speechCompatibilityReviewStaged'),
    );
  }

  void updateCandidateDraft(String value) {
    if (!_state.isEditingCandidate || value == _state.candidateTranscript) {
      return;
    }

    _setState(_state.copyWith(candidateTranscript: value));
  }

  void cancelCandidateEditing() {
    if (!_state.isEditingCandidate) {
      return;
    }

    if (_state.hasConfirmedCandidateTranscript) {
      _setConfirmedCandidateState(
        candidateTranscript: _state.confirmedCandidateTranscript,
      );
      return;
    }

    if (_state.textSource == SpeechTextSource.compatibility) {
      _setCompatibilityReviewState(
        note: _l10n.text('speechCompatibilityRestored'),
      );
      return;
    }

    _setFinalReviewState(note: _l10n.text('speechRecognizerRestored'));
  }

  void confirmCandidate() {
    final normalized = _state.candidateTranscript.trim();
    if (normalized.isEmpty) {
      return;
    }

    _setConfirmedCandidateState(candidateTranscript: normalized);
  }

  void requestDiscardCandidate() {
    if (!_state.showConfirmationCard ||
        _state.sendStage == SpeechSendStage.sending) {
      return;
    }

    final discardAfterSend = _state.sendStage != SpeechSendStage.idle;

    _setState(
      _state.copyWith(
        title: _l10n.text('speechDiscardTitle'),
        message: discardAfterSend
            ? _state.textSource == SpeechTextSource.compatibility
                  ? _l10n.text('speechDiscardAfterSendCompatibility')
                  : _l10n.text('speechDiscardAfterSendSpeech')
            : _state.textSource == SpeechTextSource.compatibility
            ? _l10n.text('speechDiscardBeforeSendCompatibility')
            : _l10n.text('speechDiscardBeforeSendSpeech'),
        primaryActionLabel: _l10n.text('speechDiscardPrimaryAction'),
        primaryActionEnabled: false,
        confirmationStage: SpeechConfirmationStage.discardConfirmation,
      ),
    );
  }

  void cancelDiscardCandidate() {
    if (!_state.isAwaitingDiscardConfirmation) {
      return;
    }

    if (_state.hasConfirmedCandidateTranscript) {
      _setConfirmedCandidateState(
        candidateTranscript: _state.confirmedCandidateTranscript,
      );
      return;
    }

    if (_state.textSource == SpeechTextSource.compatibility) {
      _setCompatibilityReviewState(note: _l10n.text('speechCompatibilityKept'));
      return;
    }

    _setFinalReviewState(note: _l10n.text('speechFinalKept'));
  }

  void discardCandidate() {
    _cancelFinalizationTimer();
    _resetTranscriptDraft();
    if (_state.textSource == SpeechTextSource.compatibility) {
      _restoreCompatibilityFallback(
        message: _l10n.text('speechCompatibilityDiscarded'),
        clearCompatibilityDraft: true,
      );
      return;
    }
    _setState(
      SpeechSessionState(
        status: SpeechSessionStatus.ready,
        title: _l10n.text('speechReadyAfterDiscardTitle'),
        message: _l10n.text('speechReadyAfterDiscardMessage'),
        primaryActionLabel: _l10n.actionStartVoice,
        primaryActionEnabled: true,
        selectedMode: _state.selectedMode,
        permissionStatus:
            _state.permissionStatus ?? SpeechPermissionStatus.granted,
        bridgeConnection: _state.bridgeConnection,
      ),
    );
  }

  Future<void> sendConfirmedCandidate() async {
    await _startConfirmedCandidateSend(isRetry: false);
  }

  Future<void> retrySendCandidate() async {
    await _startConfirmedCandidateSend(isRetry: true);
  }

  // Automation-only entrypoints: bypass recognizer, drive confirmed send.
  void simulateFinalTranscript(String text) {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return;
    }
    _cancelFinalizationTimer();
    _resetTranscriptDraft();
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.readyToSend,
        title: _l10n.text('speechAutomationStagedTitle'),
        message: _l10n.text('speechAutomationStagedMessage'),
        primaryActionLabel: _l10n.actionReviewReady,
        primaryActionEnabled: true,
        partialTranscript: '',
        finalTranscript: normalized,
        candidateTranscript: normalized,
        clearConfirmedCandidateTranscript: true,
        confirmationStage: SpeechConfirmationStage.review,
        textSource: SpeechTextSource.speech,
        clearSendState: true,
        reviewBeforeSend: _reviewMode,
      ),
    );
  }

  Future<BridgeSendResult> confirmAndSendForAutomation() async {
    final candidate = _state.candidateTranscript.trim();
    if (candidate.isEmpty) {
      return BridgeSendResult(
        issue: BridgeSendIssue.connectionFailed,
        requestId: '',
        message: _l10n.text('speechNoTrustedDesktopMessage'),
        attempts: 0,
        retryable: false,
      );
    }
    _setConfirmedCandidateState(candidateTranscript: candidate);
    return _startConfirmedCandidateSend(isRetry: false);
  }

  Future<void> _sendTextInternal(
    String text, {
    required SpeechTextSource textSource,
    required bool isRetry,
  }) async {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return;
    }
    if (_pendingEquivalentSend(normalized)) {
      return;
    }

    _cancelAutoSendDebounce();
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.readyToSend,
        title: isRetry ? _l10n.reviewRetry : _l10n.reviewSyncNow,
        message: isRetry
            ? _l10n.text('speechStillOnPhoneTitle')
            : _l10n.text('speechStatusReadyPairedMessage'),
        primaryActionLabel: _l10n.retrySync,
        primaryActionEnabled: false,
        candidateTranscript: normalized,
        confirmedCandidateTranscript: normalized,
        confirmationStage: _reviewMode
            ? SpeechConfirmationStage.confirmed
            : SpeechConfirmationStage.none,
        textSource: textSource,
        sendStage: SpeechSendStage.sending,
        sendMessage: isRetry
            ? _l10n.retrySync
            : _l10n.text('speechStatusReadyPairedMessage'),
        sendAttempts: isRetry ? _state.sendAttempts + 1 : 1,
        reviewBeforeSend: _reviewMode,
      ),
    );

    final result = await _pairingClient.sendConfirmedText(normalized);
    if (result.issue == BridgeSendIssue.accepted) {
      _lastAutoSentText = normalized;
    }
    _applySendResult(result);
  }

  bool _pendingEquivalentSend(String text) {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return true;
    }
    if (_state.sendStage == SpeechSendStage.sending &&
        _state.confirmedCandidateTranscript.trim() == normalized) {
      return true;
    }
    if (_state.sendStage == SpeechSendStage.delivered &&
        _lastAutoSentText == normalized) {
      return true;
    }
    if (_blockedAutoSendText == normalized) {
      return true;
    }
    return false;
  }

  void _scheduleAutoSend({
    required bool immediate,
    required String reason,
    required String candidate,
  }) {
    final normalized = candidate.trim();
    _cancelAutoSendDebounce();
    if (_reviewMode ||
        normalized.isEmpty ||
        !_state.bridgeReady ||
        _pendingEquivalentSend(normalized) ||
        (_state.hasSendFailure && _state.unifiedText.trim() == normalized)) {
      return;
    }

    if (immediate) {
      unawaited(
        _sendTextInternal(
          normalized,
          textSource: _state.textSource,
          isRetry: false,
        ),
      );
      return;
    }

    _autoSendDebounce = Timer(const Duration(milliseconds: 900), () {
      _autoSendDebounce = null;
      if (_reviewMode ||
          !_state.bridgeReady ||
          _pendingEquivalentSend(normalized)) {
        return;
      }
      if (_state.unifiedText.trim() != normalized) {
        return;
      }
      unawaited(
        _sendTextInternal(
          normalized,
          textSource: _state.textSource,
          isRetry: false,
        ),
      );
    });
  }

  void _cancelAutoSendDebounce() {
    _autoSendDebounce?.cancel();
    _autoSendDebounce = null;
  }

  Future<BridgeSendResult> _startConfirmedCandidateSend({
    required bool isRetry,
  }) async {
    final allowed = isRetry
        ? _state.canRetrySend
        : _state.canSendConfirmedCandidate;
    if (!allowed) {
      return BridgeSendResult(
        issue: BridgeSendIssue.connectionFailed,
        requestId: '',
        message: _l10n.text('speechStillOnPhoneTitle'),
        attempts: 0,
        retryable: false,
      );
    }

    final text = _state.confirmedCandidateTranscript.trim();
    if (text.isEmpty) {
      return BridgeSendResult(
        issue: BridgeSendIssue.connectionFailed,
        requestId: '',
        message: _l10n.text('speechNoTrustedDesktopMessage'),
        attempts: 0,
        retryable: false,
      );
    }

    _setState(
      _state.copyWith(
        title: isRetry ? _l10n.reviewRetry : _l10n.reviewSyncNow,
        message: isRetry
            ? _l10n.text('speechStillOnPhoneTitle')
            : _l10n.text('speechStatusReadyPairedMessage'),
        primaryActionLabel: _l10n.actionChecking,
        primaryActionEnabled: false,
        sendStage: SpeechSendStage.sending,
        sendMessage: isRetry
            ? _l10n.retrySync
            : _l10n.text('speechStatusReadyPairedMessage'),
        sendAttempts: 1,
      ),
    );

    final result = await _pairingClient.sendConfirmedText(text);
    _applySendResult(result);
    return result;
  }

  Future<void> updateLifecycleState(AppLifecycleState lifecycleState) async {
    _lifecycleState = lifecycleState;
    if (_lifecycleState == AppLifecycleState.resumed) {
      unawaited(_restoreSessionIfNeeded());
      _scheduleAutoSend(
        immediate: false,
        reason: 'App resumed.',
        candidate: _state.unifiedText,
      );
    }
    if (!_isForegroundActive &&
        _state.status == SpeechSessionStatus.listening) {
      unawaited(stopVoiceInput());
    }
  }

  @override
  void dispose() {
    _cancelFinalizationTimer();
    _cancelAutoSendDebounce();
    unawaited(_eventSubscription?.cancel());
    unawaited(_bridgeSubscription?.cancel());
    unawaited(_speechEngine.dispose());
    super.dispose();
  }

  bool get _isForegroundActive => _lifecycleState == AppLifecycleState.resumed;

  String get _currentCandidateSeed {
    if (_state.hasCandidateTranscript) {
      return _state.candidateTranscript;
    }
    if (_state.hasConfirmedCandidateTranscript) {
      return _state.confirmedCandidateTranscript;
    }
    return _state.finalTranscript;
  }

  SpeechSessionState _mapAvailabilityToState(SpeechAvailability availability) {
    if (!_isForegroundActive) {
      return SpeechSessionState(
        status: SpeechSessionStatus.foregroundRequired,
        title: _l10n.text('speechForegroundRequiredTitle'),
        message: _l10n.text('speechForegroundRequiredMessage'),
        primaryActionLabel: _l10n.actionReturnToApp,
        primaryActionEnabled: true,
        selectedMode: availability.selectedMode,
        permissionStatus: availability.permissionStatus,
        bridgeConnection: _state.bridgeConnection,
      );
    }

    if (availability.permissionStatus != SpeechPermissionStatus.granted) {
      return _buildPermissionRequiredState(
        permissionStatus: availability.permissionStatus,
        note: availability.note,
        selectedMode: availability.selectedMode,
      );
    }

    if (!availability.recognizerAvailable ||
        availability.selectedMode == null) {
      return SpeechSessionState(
        status: SpeechSessionStatus.unavailable,
        title: _l10n.text('speechBridgeUnavailableTitle'),
        message: _l10n.interpolate('speechBridgeUnavailableMessage', {
          'detail': availability.note,
        }),
        primaryActionLabel: _l10n.actionChecking,
        primaryActionEnabled: true,
        permissionStatus: availability.permissionStatus,
        bridgeConnection: _state.bridgeConnection,
        reviewBeforeSend: _reviewMode,
      );
    }

    return SpeechSessionState(
      status: SpeechSessionStatus.ready,
      title: _state.hasTrustedDesktop
          ? _l10n.text('speechStatusReadyPairedTitle')
          : _l10n.text('speechStatusReadyUnpairedTitle'),
      message: _state.hasTrustedDesktop
          ? _l10n.text('speechStatusReadyPairedMessage')
          : _l10n.text('speechStatusReadyUnpairedMessage'),
      primaryActionLabel: _l10n.actionStartVoice,
      primaryActionEnabled: true,
      selectedMode: availability.selectedMode,
      permissionStatus: availability.permissionStatus,
      bridgeConnection: _state.bridgeConnection,
      reviewBeforeSend: _reviewMode,
    );
  }

  void _handleSpeechEvent(SpeechEngineEvent event) {
    switch (event.type) {
      case SpeechEngineEventType.listeningStarted:
        _cancelFinalizationTimer();
        _setState(
          _state.copyWith(
            status: SpeechSessionStatus.listening,
            title: _l10n.text('speechListeningTitle'),
            message: event.note,
            primaryActionLabel: _l10n.actionStopVoice,
            primaryActionEnabled: true,
            selectedMode: event.modeUsed ?? _state.selectedMode,
            permissionStatus: SpeechPermissionStatus.granted,
          ),
        );
        return;
      case SpeechEngineEventType.partialResult:
        _applyPartialTranscript(event);
        return;
      case SpeechEngineEventType.finalResult:
        _applyFinalTranscript(event);
        return;
      case SpeechEngineEventType.finalizing:
        _enterFinalizingState(note: event.note);
        return;
      case SpeechEngineEventType.listeningStopped:
        if (event.stopReason == 'disposed') {
          return;
        }
        if (_transcriptComposer.snapshot.hasFinalTranscript) {
          _setFinalReviewState(note: event.note, modeUsed: event.modeUsed);
          return;
        }

        _enterFinalizingState(note: event.note);
        return;
      case SpeechEngineEventType.recognizerError:
        if (_transcriptComposer.snapshot.hasFinalTranscript) {
          _setFinalReviewState(note: _state.message, modeUsed: event.modeUsed);
          return;
        }

        _setRecoverableErrorState(
          title: _l10n.text('speechNeedsRetryTitle'),
          message: _l10n.interpolate('speechFailureRetryCaptureSuffix', {
            'detail': event.note,
          }),
        );
        return;
    }
  }

  void _handleBridgeConnectionState(BridgeConnectionState state) {
    final nextState = _state.copyWith(bridgeConnection: state);
    if (_state.isCandidateConfirmed &&
        _state.sendStage == SpeechSendStage.idle) {
      _setState(
        nextState.copyWith(
          title: state.status == BridgeConnectionStatus.connected
              ? (_state.textSource == SpeechTextSource.compatibility
                    ? _l10n.text('speechReadyToSendCompatibilityTitle')
                    : _l10n.text('speechReadyToSendSpeechTitle'))
              : _l10n.text('speechStillOnPhoneTitle'),
          message: state.status == BridgeConnectionStatus.connected
              ? (_state.textSource == SpeechTextSource.compatibility
                    ? _l10n.text('speechReadyToSendConnectedCompatibility')
                    : _l10n.text('speechReadyToSendConnectedSpeech'))
              : (_state.textSource == SpeechTextSource.compatibility
                    ? _l10n.text('speechReadyToSendReconnectCompatibility')
                    : _l10n.text('speechReadyToSendReconnectSpeech')),
        ),
      );
      return;
    }

    _setState(nextState);
    _scheduleAutoSend(
      immediate: false,
      reason: 'Bridge state changed.',
      candidate: nextState.unifiedText,
    );
  }

  void _applyPartialTranscript(SpeechEngineEvent event) {
    if (_state.status != SpeechSessionStatus.listening &&
        _state.status != SpeechSessionStatus.starting &&
        _state.status != SpeechSessionStatus.finalizing) {
      return;
    }

    final transcript = event.transcriptText;
    if (transcript == null) {
      return;
    }

    _cancelFinalizationTimer();
    _transcriptComposer.applyPartial(transcript);
    final snapshot = _transcriptComposer.snapshot;
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.listening,
        title: _l10n.text('speechListeningTitle'),
        message: _l10n.text('speechCheckingAvailabilityMessage'),
        primaryActionLabel: _l10n.actionStopVoice,
        primaryActionEnabled: true,
        partialTranscript: snapshot.partialTranscript,
        finalTranscript: snapshot.finalTranscript,
      ),
    );
  }

  void _applyFinalTranscript(SpeechEngineEvent event) {
    if (_state.status != SpeechSessionStatus.listening &&
        _state.status != SpeechSessionStatus.starting &&
        _state.status != SpeechSessionStatus.finalizing) {
      return;
    }

    final transcript = event.transcriptText;
    if (transcript == null) {
      return;
    }

    _cancelFinalizationTimer();
    _transcriptComposer.applyFinal(transcript);
    if (_reviewMode) {
      _setFinalReviewState(note: event.note, modeUsed: event.modeUsed);
      return;
    }

    final snapshot = _transcriptComposer.snapshot;
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.readyToSend,
        title: _l10n.reviewReadyTitle,
        message: _l10n.interpolate('speechReviewFinalMessage', {
          'note': event.note,
        }),
        primaryActionLabel: _l10n.actionStartVoice,
        primaryActionEnabled: true,
        selectedMode: event.modeUsed ?? _state.selectedMode,
        partialTranscript: snapshot.partialTranscript,
        finalTranscript: snapshot.finalTranscript,
        candidateTranscript: snapshot.finalTranscript,
        clearConfirmedCandidateTranscript: true,
        clearCompatibilityDraft: true,
        confirmationStage: SpeechConfirmationStage.none,
        textSource: SpeechTextSource.speech,
        clearSendState: true,
        reviewBeforeSend: _reviewMode,
      ),
    );
    _scheduleAutoSend(
      immediate: true,
      reason: 'Final transcript ready.',
      candidate: snapshot.finalTranscript,
    );
  }

  void _enterFinalizingState({required String note}) {
    if (_transcriptComposer.snapshot.hasFinalTranscript) {
      _setFinalReviewState(note: note, modeUsed: _state.selectedMode);
      return;
    }

    _cancelFinalizationTimer();
    final snapshot = _transcriptComposer.snapshot;
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.finalizing,
        title: _l10n.text('speechFinalizingMessage'),
        message: _l10n.interpolate('speechReviewFinalMessage', {'note': note}),
        primaryActionLabel: _l10n.actionFinalizing,
        primaryActionEnabled: false,
        partialTranscript: snapshot.partialTranscript,
        finalTranscript: snapshot.finalTranscript,
      ),
    );
    _finalizationTimer = Timer(_finalizingTimeout, _handleFinalizationTimeout);
  }

  void _handleFinalizationTimeout() {
    if (_transcriptComposer.snapshot.hasFinalTranscript) {
      _setFinalReviewState(note: _state.message, modeUsed: _state.selectedMode);
      return;
    }

    _setRecoverableErrorState(
      title: _l10n.text('speechNeedsRetryTitle'),
      message: _l10n
          .text('speechFailureRetryCaptureSuffix')
          .replaceFirst('{detail} ', ''),
    );
  }

  void _setFinalReviewState({
    required String note,
    SpeechRecognizerMode? modeUsed,
  }) {
    _cancelFinalizationTimer();
    _compatibilityReturnState = null;
    final snapshot = _transcriptComposer.snapshot;
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.readyToSend,
        title: _l10n.reviewDefaultTitle,
        message: _l10n.interpolate('speechReviewFinalMessage', {'note': note}),
        primaryActionLabel: _l10n.text('speechReviewTextBelow'),
        primaryActionEnabled: false,
        selectedMode: modeUsed ?? _state.selectedMode,
        partialTranscript: snapshot.partialTranscript,
        finalTranscript: snapshot.finalTranscript,
        candidateTranscript: snapshot.finalTranscript,
        clearConfirmedCandidateTranscript: true,
        clearCompatibilityDraft: true,
        confirmationStage: SpeechConfirmationStage.review,
        textSource: SpeechTextSource.speech,
        clearSendState: true,
        reviewBeforeSend: _reviewMode,
      ),
    );
  }

  void _setConfirmedCandidateState({required String candidateTranscript}) {
    _cancelFinalizationTimer();
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.readyToSend,
        title: _state.textSource == SpeechTextSource.compatibility
            ? _l10n.text('speechReadyToSendCompatibilityTitle')
            : _l10n.text('speechReadyToSendSpeechTitle'),
        message:
            _state.bridgeConnection.status == BridgeConnectionStatus.connected
            ? _state.textSource == SpeechTextSource.compatibility
                  ? _l10n.text('speechReadyToSendConnectedCompatibility')
                  : _l10n.text('speechReadyToSendConnectedSpeech')
            : _state.textSource == SpeechTextSource.compatibility
            ? _l10n.text('speechReadyToSendReconnectCompatibility')
            : _l10n.text('speechReadyToSendReconnectSpeech'),
        primaryActionLabel: _l10n.text('speechUseSendActions'),
        primaryActionEnabled: false,
        candidateTranscript: candidateTranscript,
        confirmedCandidateTranscript: candidateTranscript,
        confirmationStage: SpeechConfirmationStage.confirmed,
        clearSendState: true,
        reviewBeforeSend: _reviewMode,
      ),
    );
  }

  void _setRecoverableErrorState({
    required String title,
    required String message,
  }) {
    _cancelFinalizationTimer();
    final snapshot = _transcriptComposer.snapshot;
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.recoverableError,
        title: title,
        message: message,
        primaryActionLabel: _l10n.actionRetryCapture,
        primaryActionEnabled: true,
        partialTranscript: snapshot.partialTranscript,
        finalTranscript: snapshot.finalTranscript,
      ),
    );
  }

  void _setFailureState({required String title, required String message}) {
    _cancelFinalizationTimer();
    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.failure,
        title: title,
        message: message,
        primaryActionLabel: _l10n.actionRetrySetup,
        primaryActionEnabled: true,
      ),
    );
  }

  void _applySendResult(BridgeSendResult result) {
    final compatibilitySource =
        _state.textSource == SpeechTextSource.compatibility;
    final currentText = _state.unifiedText.trim();
    switch (result.issue) {
      case BridgeSendIssue.accepted:
        if (_state.textSource == SpeechTextSource.manual) {
          _manualAutoSendLocked = true;
        }
        _blockedAutoSendText = null;
        _setState(
          _state.copyWith(
            title: _l10n.text('speechAcknowledgeTitle'),
            message: _l10n.interpolate('speechAcknowledgeMessage', {
              'detail': result.message,
            }),
            primaryActionLabel: compatibilitySource
                ? _l10n.text('speechTypeAnotherText')
                : _l10n.text('speechCaptureAnotherTranscript'),
            primaryActionEnabled: true,
            sendStage: SpeechSendStage.delivered,
            sendMessage: _l10n.interpolate('speechAcknowledgeMessage', {
              'detail': result.message,
            }),
            sendAttempts: result.attempts,
            recoveryFailureCount: 0,
            reviewBeforeSend: _reviewMode,
          ),
        );
        return;
      case BridgeSendIssue.connectionFailed:
        _blockedAutoSendText = currentText.isEmpty ? null : currentText;
        _setState(
          _state.copyWith(
            title: _l10n.text('speechStillOnPhoneTitle'),
            message: _l10n.interpolate('speechStillOnPhoneMessage', {
              'detail': result.message,
              'extra': _state.recoveryFailureCount + 1 >= 2 ? ' ' : '',
            }),
            primaryActionLabel: _l10n.text('speechUseSendActions'),
            primaryActionEnabled: false,
            sendStage: SpeechSendStage.failedConnection,
            sendMessage: _l10n.interpolate('speechStillOnPhoneMessage', {
              'detail': result.message,
              'extra': _state.recoveryFailureCount + 1 >= 2 ? ' ' : '',
            }),
            sendAttempts: result.attempts,
            recoveryFailureCount: _state.recoveryFailureCount + 1,
            reviewBeforeSend: _reviewMode,
          ),
        );
        return;
      case BridgeSendIssue.timedOut:
        _blockedAutoSendText = currentText.isEmpty ? null : currentText;
        _setState(
          _state.copyWith(
            title: _l10n.text('speechUnknownDeliveryTitle'),
            message: _l10n.interpolate('speechUnknownDeliveryMessage', {
              'detail': result.message,
              'extra': _state.recoveryFailureCount + 1 >= 2 ? ' ' : '',
            }),
            primaryActionLabel: _l10n.text('speechReviewRecoverySteps'),
            primaryActionEnabled: false,
            sendStage: SpeechSendStage.timedOut,
            sendMessage: _l10n.interpolate('speechUnknownDeliveryMessage', {
              'detail': result.message,
              'extra': _state.recoveryFailureCount + 1 >= 2 ? ' ' : '',
            }),
            sendAttempts: result.attempts,
            recoveryFailureCount: _state.recoveryFailureCount + 1,
            reviewBeforeSend: _reviewMode,
          ),
        );
        return;
      case BridgeSendIssue.rejected:
        _blockedAutoSendText = currentText.isEmpty ? null : currentText;
        _setState(
          _state.copyWith(
            title: _l10n.text('speechRejectedTitle'),
            message: _l10n.interpolate('speechRejectedMessage', {
              'detail': result.message,
              'extra': _state.recoveryFailureCount + 1 >= 2 ? ' ' : '',
            }),
            primaryActionLabel: _l10n.text('speechUseSendActions'),
            primaryActionEnabled: false,
            sendStage: SpeechSendStage.rejected,
            sendMessage: _l10n.interpolate('speechRejectedMessage', {
              'detail': result.message,
              'extra': _state.recoveryFailureCount + 1 >= 2 ? ' ' : '',
            }),
            sendAttempts: result.attempts,
            recoveryFailureCount: _state.recoveryFailureCount + 1,
            reviewBeforeSend: _reviewMode,
          ),
        );
        return;
    }
  }

  void _setCompatibilityReviewState({required String note}) {
    _cancelFinalizationTimer();
    final candidate = _state.compatibilityDraft.trim();
    if (candidate.isEmpty) {
      return;
    }

    _setState(
      _state.copyWith(
        status: SpeechSessionStatus.readyToSend,
        title: _l10n.text('speechReviewTypedFallbackTitle'),
        message: _l10n.interpolate('speechReviewTypedFallbackMessage', {
          'note': note,
        }),
        primaryActionLabel: _l10n.text('speechReviewTextBelow'),
        primaryActionEnabled: false,
        clearPartialTranscript: true,
        clearFinalTranscript: true,
        candidateTranscript: candidate,
        clearConfirmedCandidateTranscript: true,
        confirmationStage: SpeechConfirmationStage.review,
        textSource: SpeechTextSource.compatibility,
        clearSendState: true,
        reviewBeforeSend: _reviewMode,
      ),
    );
  }

  void _restoreCompatibilityFallback({
    required String message,
    required bool clearCompatibilityDraft,
  }) {
    final fallbackState = _compatibilityReturnState;
    if (fallbackState == null) {
      return;
    }

    _setState(
      fallbackState.copyWith(
        message: message,
        clearPartialTranscript: true,
        clearFinalTranscript: true,
        clearCandidateTranscript: true,
        clearConfirmedCandidateTranscript: true,
        clearCompatibilityDraft: clearCompatibilityDraft,
        confirmationStage: SpeechConfirmationStage.none,
        textSource: SpeechTextSource.compatibility,
        clearSendState: true,
        reviewBeforeSend: _reviewMode,
      ),
    );
  }

  void _setState(SpeechSessionState value) {
    _state = value;
    notifyListeners();
  }

  void _cancelFinalizationTimer() {
    _finalizationTimer?.cancel();
    _finalizationTimer = null;
  }

  void _resetTranscriptDraft() {
    _transcriptComposer.reset();
  }

  String _mapSpeechEngineFailure(SpeechEngineException error) {
    return switch (error.code) {
      'permission_denied' => _l10n.interpolate(
        'speechFailurePermissionDeniedSuffix',
        {'detail': error.message},
      ),
      'permanently_denied' => _l10n.interpolate(
        'speechFailurePermanentlyDeniedSuffix',
        {'detail': error.message},
      ),
      'recognizer_unavailable' => _l10n.interpolate(
        'speechFailureRecognizerUnavailableSuffix',
        {'detail': error.message},
      ),
      'foreground_required' => _l10n.interpolate(
        'speechFailureForegroundRequiredSuffix',
        {'detail': error.message},
      ),
      'settings_unavailable' => _l10n.interpolate(
        'speechFailureSettingsUnavailableSuffix',
        {'detail': error.message},
      ),
      'recognizer_runtime_failure' ||
      'bridge_runtime_failure' => _l10n.interpolate(
        'speechFailureRetryCaptureSuffix',
        {'detail': error.message},
      ),
      _ => error.message,
    };
  }

  SpeechSessionState _buildPermissionRequiredState({
    required SpeechPermissionStatus permissionStatus,
    required String note,
    required SpeechRecognizerMode? selectedMode,
  }) {
    final permanentlyDenied =
        permissionStatus == SpeechPermissionStatus.permanentlyDenied;

    return SpeechSessionState(
      status: SpeechSessionStatus.permissionRequired,
      title: permanentlyDenied
          ? _l10n.text('speechMicBlockedTitle')
          : _l10n.text('speechMicRequiredTitle'),
      message: permanentlyDenied
          ? _l10n.interpolate('speechMicBlockedMessage', {'note': note})
          : _l10n.interpolate('speechMicRequiredMessage', {'note': note}),
      primaryActionLabel: permanentlyDenied
          ? _l10n.actionOpenSettings
          : _l10n.actionGrantPermission,
      primaryActionEnabled: true,
      selectedMode: selectedMode,
      permissionStatus: permissionStatus,
      bridgeConnection: _state.bridgeConnection,
      reviewBeforeSend: _reviewMode,
    );
  }

  Future<void> _openApplicationSettings() async {
    try {
      await _speechEngine.openApplicationSettings();
      _shouldRefreshAfterSettings = true;
      _setState(
        _state.copyWith(
          title: _l10n.text('speechSettingsOpenedTitle'),
          message: _l10n.text('speechSettingsOpenedMessage'),
          primaryActionLabel: _l10n.text('speechSettingsReturnAction'),
          primaryActionEnabled: true,
        ),
      );
    } on SpeechEngineException catch (error) {
      _setFailureState(
        title: _l10n.text('speechSettingsOpenFailedTitle'),
        message: _mapSpeechEngineFailure(error),
      );
    }
  }

  String _modeLabel(SpeechRecognizerMode? mode) {
    return switch (mode) {
      SpeechRecognizerMode.onDevice => 'the on-device recognizer',
      SpeechRecognizerMode.networkBacked => 'the system recognizer',
      null => 'the recognizer',
    };
  }
}

class _InertPairingClient implements PairingClient {
  static const BridgeConnectionState _unpairedState = BridgeConnectionState(
    status: BridgeConnectionStatus.unpaired,
    note: 'No trusted desktop is stored yet.',
  );

  @override
  Stream<PairingApproval> get approvals =>
      const Stream<PairingApproval>.empty();

  @override
  Stream<BridgeConnectionState> get connectionStates =>
      const Stream<BridgeConnectionState>.empty();

  @override
  BridgeConnectionState get currentConnectionState => _unpairedState;

  @override
  Stream<PairingTransportException> get failures =>
      const Stream<PairingTransportException>.empty();

  @override
  Future<void> clearPendingPairing() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<void> restoreTrustedSession() async {}

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    return const BridgeSendResult(
      issue: BridgeSendIssue.connectionFailed,
      requestId: '',
      message:
          'No trusted desktop client is attached to this speech controller.',
      attempts: 0,
      retryable: false,
    );
  }

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(PairingQrPayload payload) {
    throw UnimplementedError(
      'Speech controller does not submit pair requests.',
    );
  }
}
