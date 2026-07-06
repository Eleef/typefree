import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/core/services/pairing_compatibility.dart';
import 'package:mobile/l10n/app_localizations.dart';

enum PairingStage {
  scanning,
  validating,
  connecting,
  waitingApproval,
  paired,
  failure,
}

enum PairingFailureCategory {
  qrPayload,
  connection,
  security,
  desktop,
  compatibility,
}

class PairingFailure {
  const PairingFailure({
    required this.category,
    required this.title,
    required this.message,
    required this.recoveryAction,
  });

  final PairingFailureCategory category;
  final String title;
  final String message;
  final String recoveryAction;
}

class PairingController extends ChangeNotifier {
  PairingController({
    required PairingProtocolCodec protocolCodec,
    required PairingClient pairingClient,
    bool disposePairingClient = true,
    bool restoreTrustedSessionOnInit = true,
    DateTime Function()? clock,
  }) : _protocolCodec = protocolCodec,
       _pairingClient = pairingClient,
       _disposePairingClient = disposePairingClient,
       _clock = clock ?? DateTime.now {
    _bridgeState = _pairingClient.currentConnectionState;
    _failureSubscription = _pairingClient.failures.listen(
      _handleTransportIssue,
    );
    _approvalSubscription = _pairingClient.approvals.listen(_handleApproval);
    _bridgeSubscription = _pairingClient.connectionStates.listen(
      _handleBridgeState,
    );
    if (restoreTrustedSessionOnInit) {
      unawaited(_pairingClient.restoreTrustedSession());
    }
  }

  final PairingProtocolCodec _protocolCodec;
  final PairingClient _pairingClient;
  final bool _disposePairingClient;
  final DateTime Function() _clock;

  StreamSubscription<PairingTransportException>? _failureSubscription;
  StreamSubscription<PairingApproval>? _approvalSubscription;
  StreamSubscription<BridgeConnectionState>? _bridgeSubscription;

  PairingStage _stage = PairingStage.scanning;
  PairingFailure? _failure;
  PairingQrPayload? _activePayload;
  PairingSubmissionReceipt? _receipt;
  PairingApproval? _approval;
  bool _scanLocked = false;
  late BridgeConnectionState _bridgeState;
  Locale _locale = const Locale('zh', 'CN');

  PairingStage get stage => _stage;
  PairingFailure? get failure => _failure;
  PairingQrPayload? get activePayload => _activePayload;
  PairingSubmissionReceipt? get receipt => _receipt;
  PairingApproval? get approval => _approval;
  BridgeConnectionState get bridgeState => _bridgeState;
  bool get isScannerEnabled => _stage == PairingStage.scanning;

  void updateLocale(Locale locale) {
    if (_locale.languageCode == locale.languageCode &&
        _locale.countryCode == locale.countryCode) {
      return;
    }
    _locale = locale;
    notifyListeners();
  }

  AppLocalizations get _l10n => AppLocalizations.lookup(_locale);

  String get primaryActionLabel {
    return switch (_stage) {
      PairingStage.paired => 'Pair another desktop',
      PairingStage.waitingApproval => 'Scan another desktop',
      PairingStage.failure
          when _failure?.category == PairingFailureCategory.compatibility =>
        'Back to pairing',
      _ => _l10n.pairingActionRetryQr,
    };
  }

  String get statusTitle {
    return switch (_stage) {
      PairingStage.scanning => 'Scan the desktop QR code',
      PairingStage.validating => 'Checking the pairing payload',
      PairingStage.connecting => 'Verifying the desktop connection',
      PairingStage.waitingApproval => 'Waiting for desktop approval',
      PairingStage.paired => 'Desktop pairing complete',
      PairingStage.failure => _failure?.title ?? _l10n.pairingStageFailure,
    };
  }

  String get statusMessage {
    return switch (_stage) {
      PairingStage.scanning =>
        'Keep your phone on the same private network, then line up the QR code shown by the Windows tray app.',
      PairingStage.validating =>
        'The scanned payload is being validated against the frozen v1 contract.',
      PairingStage.connecting =>
        'The app is opening a secure WSS connection and checking the desktop TLS pin before sending anything.',
      PairingStage.waitingApproval => _l10n.pairingStatusWaitingApprovalBody,
      PairingStage.paired => _l10n.pairingStatusPairedBody,
      PairingStage.failure => _failure?.message ?? _l10n.pairingStageFailure,
    };
  }

  String get currentPcLabel {
    return _receipt?.pcName ??
        _activePayload?.pcName ??
        _l10n.pairingDesktopFallback;
  }

  String get currentEndpointLabel {
    return _receipt?.endpoint.toString() ??
        _activePayload?.endpoint ??
        _l10n.pairingEndpointFallback;
  }

  Future<void> handleScan(String rawValue) async {
    if (!isScannerEnabled || _scanLocked) {
      return;
    }
    _scanLocked = true;

    _setStage(PairingStage.validating);

    late final PairingQrPayload payload;
    try {
      payload = _protocolCodec.parseQrPayload(rawValue, now: _clock().toUtc());
    } on PairingProtocolException catch (error) {
      _setFailure(_mapProtocolFailure(error));
      return;
    }

    _activePayload = payload;
    _setStage(PairingStage.connecting);

    try {
      _receipt = await _pairingClient.submitPairRequest(payload);
      _failure = null;
      _approval = null;
      _setStage(PairingStage.waitingApproval);
    } on PairingTransportException catch (error) {
      _setFailure(_mapTransportFailure(error));
    } on Object catch (error) {
      _setFailure(
        PairingFailure(
          category: PairingFailureCategory.connection,
          title: _l10n.text('pairingFailureReachDesktopTitle'),
          message: _l10n.interpolate('pairingFailureReachDesktopMessage', {
            'detail': error.toString(),
          }),
          recoveryAction: _l10n.text('pairingFailureReachDesktopRecovery'),
        ),
      );
    }
  }

  Future<void> restartScanning() async {
    await _pairingClient.clearPendingPairing();
    _scanLocked = false;
    _activePayload = null;
    _receipt = null;
    _approval = null;
    _failure = null;
    _setStage(PairingStage.scanning, force: true);
  }

  @override
  void dispose() {
    unawaited(_failureSubscription?.cancel());
    unawaited(_approvalSubscription?.cancel());
    unawaited(_bridgeSubscription?.cancel());
    if (_disposePairingClient) {
      unawaited(_pairingClient.dispose());
    }
    super.dispose();
  }

  void _handleTransportIssue(PairingTransportException failure) {
    if (_stage != PairingStage.validating &&
        _stage != PairingStage.connecting &&
        _stage != PairingStage.waitingApproval) {
      return;
    }
    unawaited(_pairingClient.clearPendingPairing());
    _setFailure(_mapTransportFailure(failure));
  }

  void _setStage(PairingStage value, {bool force = false}) {
    if (!force && !_canTransition(_stage, value)) {
      return;
    }
    if (_stage == value) {
      return;
    }
    _stage = value;
    notifyListeners();
  }

  void _setFailure(PairingFailure value) {
    _failure = value;
    _approval = null;
    _stage = PairingStage.failure;
    notifyListeners();
  }

  void _handleApproval(PairingApproval approval) {
    if (_stage == PairingStage.connecting) {
      _setStage(PairingStage.waitingApproval);
    }
    if (_stage != PairingStage.waitingApproval) {
      return;
    }
    _approval = approval;
    _failure = null;
    _setStage(PairingStage.paired);
  }

  void _handleBridgeState(BridgeConnectionState state) {
    _bridgeState = state;
    notifyListeners();
  }

  PairingFailure _mapProtocolFailure(PairingProtocolException error) {
    final title = switch (error.code) {
      PairingProtocolIssue.expiredQr => _l10n.text(
        'pairingFailureQrExpiredTitle',
      ),
      PairingProtocolIssue.malformedJson => _l10n.text(
        'pairingFailureQrMalformedTitle',
      ),
      _ => _l10n.text('pairingFailureQrInvalidTitle'),
    };

    final guidance = switch (error.code) {
      PairingProtocolIssue.expiredQr => _l10n.text('pairingGuidanceRefreshQr'),
      PairingProtocolIssue.malformedJson => _l10n.text(
        'pairingGuidanceScanDesktopQr',
      ),
      _ => _l10n.text('pairingGuidanceFreshPrivateQr'),
    };

    return PairingFailure(
      category: PairingFailureCategory.qrPayload,
      title: title,
      message: '${error.details} $guidance'.trim(),
      recoveryAction: _l10n.text('pairingRecoveryScanNewQr'),
    );
  }

  PairingFailure _mapTransportFailure(PairingTransportException error) {
    final compatibility = pairingCompatibilityProjectionForProtocolError(
      error.remoteCode,
    );
    if (compatibility != null) {
      return PairingFailure(
        category: PairingFailureCategory.compatibility,
        title: compatibility.pairingTitle,
        message: compatibility.pairingMessage,
        recoveryAction: compatibility.pairingRecoveryAction,
      );
    }

    return switch (error.issue) {
      PairingTransportIssue.tlsPinMismatch => PairingFailure(
        category: PairingFailureCategory.security,
        title: _l10n.text('pairingFailureIdentityTitle'),
        message: _l10n.interpolate('pairingFailureIdentityMessage', {
          'detail': error.details,
        }),
        recoveryAction: _l10n.text('pairingFailureIdentityRecovery'),
      ),
      PairingTransportIssue.tokenRejected => PairingFailure(
        category: PairingFailureCategory.desktop,
        title: _l10n.text('pairingFailureRejectedTitle'),
        message: _l10n.interpolate('pairingFailureRejectedMessage', {
          'detail': error.details,
        }),
        recoveryAction: _l10n.text('pairingFailureRejectedRecovery'),
      ),
      PairingTransportIssue.protocolRejected ||
      PairingTransportIssue.sendFailed ||
      PairingTransportIssue.connectionClosed => PairingFailure(
        category: PairingFailureCategory.desktop,
        title: _l10n.text('pairingFailureFlowClosedTitle'),
        message: _l10n.interpolate('pairingFailureFlowClosedMessage', {
          'detail': error.details,
        }),
        recoveryAction: _l10n.text('pairingFailureFlowClosedRecovery'),
      ),
      PairingTransportIssue.connectionFailed => PairingFailure(
        category: PairingFailureCategory.connection,
        title: _l10n.text('pairingFailureConnectionTitle'),
        message: _l10n.interpolate('pairingFailureConnectionMessage', {
          'detail': error.details,
        }),
        recoveryAction: _l10n.text('pairingFailureConnectionRecovery'),
      ),
    };
  }

  bool _canTransition(PairingStage from, PairingStage to) {
    if (to == PairingStage.failure) {
      return from != PairingStage.paired;
    }

    return switch (from) {
      PairingStage.scanning => to == PairingStage.validating,
      PairingStage.validating => to == PairingStage.connecting,
      PairingStage.connecting => to == PairingStage.waitingApproval,
      PairingStage.waitingApproval => to == PairingStage.paired,
      PairingStage.paired => false,
      PairingStage.failure => false,
    };
  }
}
