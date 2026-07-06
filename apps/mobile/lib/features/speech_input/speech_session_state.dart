import 'package:flutter/widgets.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/speech_engine.dart';
import 'package:mobile/l10n/app_localizations.dart';

enum SpeechSessionStatus {
  checking,
  ready,
  permissionRequired,
  unavailable,
  foregroundRequired,
  starting,
  listening,
  finalizing,
  readyToSend,
  recoverableError,
  failure,
}

enum SpeechConfirmationStage {
  none,
  review,
  editing,
  discardConfirmation,
  confirmed,
}

enum SpeechTextSource { speech, manual, compatibility }

enum SpeechSendStage {
  idle,
  sending,
  delivered,
  failedConnection,
  timedOut,
  rejected,
}

@immutable
class SpeechSessionState {
  const SpeechSessionState({
    required this.status,
    required this.title,
    required this.message,
    required this.primaryActionLabel,
    required this.primaryActionEnabled,
    this.selectedMode,
    this.permissionStatus,
    this.partialTranscript = '',
    this.finalTranscript = '',
    this.compatibilityDraft = '',
    this.candidateTranscript = '',
    this.confirmedCandidateTranscript = '',
    this.confirmationStage = SpeechConfirmationStage.none,
    this.textSource = SpeechTextSource.speech,
    this.bridgeConnection = const BridgeConnectionState(
      status: BridgeConnectionStatus.unpaired,
      note: 'No trusted desktop is stored yet.',
    ),
    this.sendStage = SpeechSendStage.idle,
    this.sendMessage = '',
    this.sendAttempts = 0,
    this.recoveryFailureCount = 0,
    this.reviewBeforeSend = false,
  });

  final SpeechSessionStatus status;
  final String title;
  final String message;
  final String primaryActionLabel;
  final bool primaryActionEnabled;
  final SpeechRecognizerMode? selectedMode;
  final SpeechPermissionStatus? permissionStatus;
  final String partialTranscript;
  final String finalTranscript;
  final String compatibilityDraft;
  final String candidateTranscript;
  final String confirmedCandidateTranscript;
  final SpeechConfirmationStage confirmationStage;
  final SpeechTextSource textSource;
  final BridgeConnectionState bridgeConnection;
  final SpeechSendStage sendStage;
  final String sendMessage;
  final int sendAttempts;
  final int recoveryFailureCount;
  final bool reviewBeforeSend;

  bool get hasPartialTranscript => partialTranscript.isNotEmpty;
  bool get hasFinalTranscript => finalTranscript.isNotEmpty;
  bool get hasCompatibilityDraft => compatibilityDraft.isNotEmpty;
  bool get hasTranscriptDraft => hasPartialTranscript || hasFinalTranscript;
  bool get hasCandidateTranscript => candidateTranscript.isNotEmpty;
  bool get hasConfirmedCandidateTranscript =>
      confirmedCandidateTranscript.isNotEmpty;
  bool get isEditingCandidate =>
      confirmationStage == SpeechConfirmationStage.editing;
  bool get isReviewingCandidate =>
      confirmationStage == SpeechConfirmationStage.review;
  bool get isCandidateConfirmed =>
      confirmationStage == SpeechConfirmationStage.confirmed &&
      hasConfirmedCandidateTranscript;
  bool get isAwaitingDiscardConfirmation =>
      confirmationStage == SpeechConfirmationStage.discardConfirmation;
  bool get showConfirmationCard =>
      hasFinalTranscript ||
      hasCandidateTranscript ||
      hasConfirmedCandidateTranscript ||
      confirmationStage != SpeechConfirmationStage.none;
  bool get canConfirmCandidate => candidateTranscript.trim().isNotEmpty;
  bool get candidateDiffersFromFinal =>
      hasFinalTranscript && candidateTranscript != finalTranscript;
  bool get hasTrustedDesktop =>
      bridgeConnection.status != BridgeConnectionStatus.unpaired;
  bool get canUseCompatibilityFallback =>
      status == SpeechSessionStatus.permissionRequired ||
      status == SpeechSessionStatus.unavailable ||
      status == SpeechSessionStatus.recoverableError ||
      status == SpeechSessionStatus.failure;
  bool get usesCompatibilityText =>
      textSource == SpeechTextSource.compatibility;
  bool get canStageCompatibilityDraft => compatibilityDraft.trim().isNotEmpty;
  bool get bridgeReady =>
      bridgeConnection.status == BridgeConnectionStatus.connected;
  bool get canSendConfirmedCandidate =>
      isCandidateConfirmed &&
      bridgeReady &&
      sendStage != SpeechSendStage.sending &&
      sendStage != SpeechSendStage.delivered;
  bool get canRetrySend =>
      isCandidateConfirmed &&
      bridgeReady &&
      sendStage == SpeechSendStage.failedConnection;
  bool get showSendFeedback =>
      isCandidateConfirmed || sendStage != SpeechSendStage.idle;
  bool get shouldEscalateToDiagnostics => recoveryFailureCount >= 2;
  bool get hasSendableText => unifiedText.trim().isNotEmpty;
  bool get hasSendFailure =>
      sendStage == SpeechSendStage.failedConnection ||
      sendStage == SpeechSendStage.timedOut ||
      sendStage == SpeechSendStage.rejected;
  bool get isAutoSendMode => !reviewBeforeSend;

  String get unifiedText {
    if (hasCandidateTranscript) {
      return candidateTranscript;
    }
    if (hasConfirmedCandidateTranscript) {
      return confirmedCandidateTranscript;
    }
    if (hasFinalTranscript) {
      return finalTranscript;
    }
    return compatibilityDraft;
  }

  String get activeCandidateTranscript {
    if (hasCandidateTranscript) {
      return candidateTranscript;
    }
    if (isCandidateConfirmed) {
      return confirmedCandidateTranscript;
    }
    return finalTranscript;
  }

  String get stagedCandidateTranscript {
    return isCandidateConfirmed ? confirmedCandidateTranscript : '';
  }

  String get inputSourceLabel {
    final l10n = AppLocalizations.lookup(const Locale('zh', 'CN'));
    if (textSource == SpeechTextSource.manual) {
      return l10n.text('textTitle');
    }
    if (usesCompatibilityText) {
      return l10n.text('speechReviewTypedFallbackTitle');
    }
    if (canUseCompatibilityFallback || hasCompatibilityDraft) {
      return l10n.text('speechReviewTypedFallbackTitle');
    }
    return l10n.voiceInputTitle;
  }

  String get modeLabel {
    return switch (selectedMode) {
      SpeechRecognizerMode.onDevice => 'On-device recognizer',
      SpeechRecognizerMode.networkBacked => 'System recognizer',
      null => 'Mode not selected yet',
    };
  }

  String get statusLabel {
    if (sendStage == SpeechSendStage.sending) {
      return 'Sending to desktop';
    }
    if (sendStage == SpeechSendStage.delivered) {
      return 'Desktop acknowledged';
    }
    if (sendStage == SpeechSendStage.failedConnection) {
      return 'Send needs retry';
    }
    if (sendStage == SpeechSendStage.timedOut) {
      return 'Desktop status still unknown';
    }
    if (sendStage == SpeechSendStage.rejected) {
      return 'Desktop rejected request';
    }

    return switch (status) {
      SpeechSessionStatus.readyToSend => switch (confirmationStage) {
        SpeechConfirmationStage.review =>
          usesCompatibilityText
              ? 'Review typed fallback text'
              : 'Review final transcript',
        SpeechConfirmationStage.editing =>
          usesCompatibilityText
              ? 'Editing typed fallback'
              : 'Editing candidate',
        SpeechConfirmationStage.discardConfirmation => 'Confirm local discard',
        SpeechConfirmationStage.confirmed =>
          usesCompatibilityText ? 'Ready to send typed text' : 'Ready to send',
        SpeechConfirmationStage.none =>
          usesCompatibilityText
              ? 'Compatibility review ready'
              : 'Ready to send',
      },
      SpeechSessionStatus.checking => 'Checking speech availability',
      SpeechSessionStatus.ready => 'Ready for voice input',
      SpeechSessionStatus.permissionRequired => 'Microphone access required',
      SpeechSessionStatus.unavailable => 'Speech unavailable',
      SpeechSessionStatus.foregroundRequired => 'App must stay visible',
      SpeechSessionStatus.starting => 'Starting speech input',
      SpeechSessionStatus.listening => 'Listening for speech',
      SpeechSessionStatus.finalizing => 'Finalizing transcript',
      SpeechSessionStatus.recoverableError => 'Capture needs another try',
      SpeechSessionStatus.failure => 'Speech setup failed',
    };
  }

  String get bridgeStatusLabel {
    final pcName = bridgeConnection.pcName;
    return switch (bridgeConnection.status) {
      BridgeConnectionStatus.unpaired => 'No trusted desktop',
      BridgeConnectionStatus.connecting =>
        pcName == null ? 'Connecting to desktop' : 'Connecting to $pcName',
      BridgeConnectionStatus.connected =>
        pcName == null ? 'Desktop connected' : '$pcName connected',
      BridgeConnectionStatus.failed =>
        pcName == null
            ? 'Desktop connection failed'
            : '$pcName connection failed',
    };
  }

  String get sendStageLabel {
    return switch (sendStage) {
      SpeechSendStage.idle =>
        isCandidateConfirmed ? 'Ready to send' : 'No desktop send yet',
      SpeechSendStage.sending =>
        sendAttempts > 1
            ? 'Retrying same-session send'
            : 'Waiting for desktop acknowledgement',
      SpeechSendStage.delivered => 'Desktop acknowledged request',
      SpeechSendStage.failedConnection =>
        'Text retained locally; retry after reconnect',
      SpeechSendStage.timedOut =>
        'Delivery status unknown; text retained locally',
      SpeechSendStage.rejected =>
        'Desktop rejected request; text retained locally',
    };
  }

  SpeechSessionState copyWith({
    SpeechSessionStatus? status,
    String? title,
    String? message,
    String? primaryActionLabel,
    bool? primaryActionEnabled,
    SpeechRecognizerMode? selectedMode,
    bool clearSelectedMode = false,
    SpeechPermissionStatus? permissionStatus,
    String? partialTranscript,
    bool clearPartialTranscript = false,
    String? finalTranscript,
    bool clearFinalTranscript = false,
    String? compatibilityDraft,
    bool clearCompatibilityDraft = false,
    String? candidateTranscript,
    bool clearCandidateTranscript = false,
    String? confirmedCandidateTranscript,
    bool clearConfirmedCandidateTranscript = false,
    SpeechConfirmationStage? confirmationStage,
    SpeechTextSource? textSource,
    BridgeConnectionState? bridgeConnection,
    SpeechSendStage? sendStage,
    String? sendMessage,
    int? sendAttempts,
    int? recoveryFailureCount,
    bool clearSendState = false,
    bool? reviewBeforeSend,
  }) {
    return SpeechSessionState(
      status: status ?? this.status,
      title: title ?? this.title,
      message: message ?? this.message,
      primaryActionLabel: primaryActionLabel ?? this.primaryActionLabel,
      primaryActionEnabled: primaryActionEnabled ?? this.primaryActionEnabled,
      selectedMode: clearSelectedMode
          ? null
          : selectedMode ?? this.selectedMode,
      permissionStatus: permissionStatus ?? this.permissionStatus,
      partialTranscript: clearPartialTranscript
          ? ''
          : partialTranscript ?? this.partialTranscript,
      finalTranscript: clearFinalTranscript
          ? ''
          : finalTranscript ?? this.finalTranscript,
      compatibilityDraft: clearCompatibilityDraft
          ? ''
          : compatibilityDraft ?? this.compatibilityDraft,
      candidateTranscript: clearCandidateTranscript
          ? ''
          : candidateTranscript ?? this.candidateTranscript,
      confirmedCandidateTranscript: clearConfirmedCandidateTranscript
          ? ''
          : confirmedCandidateTranscript ?? this.confirmedCandidateTranscript,
      confirmationStage: confirmationStage ?? this.confirmationStage,
      textSource: textSource ?? this.textSource,
      bridgeConnection: bridgeConnection ?? this.bridgeConnection,
      sendStage: clearSendState
          ? SpeechSendStage.idle
          : sendStage ?? this.sendStage,
      sendMessage: clearSendState ? '' : sendMessage ?? this.sendMessage,
      sendAttempts: clearSendState ? 0 : sendAttempts ?? this.sendAttempts,
      recoveryFailureCount: clearSendState
          ? 0
          : recoveryFailureCount ?? this.recoveryFailureCount,
      reviewBeforeSend: reviewBeforeSend ?? this.reviewBeforeSend,
    );
  }

  factory SpeechSessionState.initial() {
    final l10n = AppLocalizations.lookup(const Locale('zh', 'CN'));
    return SpeechSessionState(
      status: SpeechSessionStatus.checking,
      title: l10n.text('speechCheckingAvailabilityTitle'),
      message: l10n.text('speechCheckingAvailabilityMessage'),
      primaryActionLabel: l10n.actionChecking,
      primaryActionEnabled: false,
    );
  }
}
