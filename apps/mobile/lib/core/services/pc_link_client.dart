import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/error_codes.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pairing_compatibility.dart';
import 'package:mobile/core/services/secure_pairing_store.dart';
import 'package:uuid/uuid.dart';

abstract interface class PairingClient {
  Stream<PairingTransportException> get failures;

  Stream<PairingApproval> get approvals;

  Stream<BridgeConnectionState> get connectionStates;

  BridgeConnectionState get currentConnectionState;

  Future<PairingSubmissionReceipt> submitPairRequest(PairingQrPayload payload);

  Future<void> restoreTrustedSession();

  Future<void> clearPendingPairing();

  Future<BridgeSendResult> sendConfirmedText(String text);

  Future<void> dispose();
}

class PairingSubmissionReceipt {
  const PairingSubmissionReceipt({
    required this.pcName,
    required this.endpoint,
    required this.requestedAt,
  });

  final String pcName;
  final Uri endpoint;
  final DateTime requestedAt;
}

class PairingTransportException implements Exception {
  const PairingTransportException(this.issue, this.details, {this.remoteCode});

  final PairingTransportIssue issue;
  final String details;
  final ProtocolErrorCode? remoteCode;

  @override
  String toString() => 'PairingTransportException($issue): $details';
}

class PairingApproval {
  const PairingApproval({
    required this.pcName,
    required this.endpoint,
    required this.receivedAt,
    required this.pairingId,
    required this.pcPubkey,
    required this.maxTextChars,
  });

  final String pcName;
  final Uri endpoint;
  final DateTime receivedAt;
  final String pairingId;
  final String pcPubkey;
  final int maxTextChars;
}

enum PairingTransportIssue {
  connectionFailed,
  tlsPinMismatch,
  tokenRejected,
  protocolRejected,
  sendFailed,
  connectionClosed,
}

enum BridgeConnectionStatus { unpaired, connecting, connected, failed }

class BridgeConnectionState {
  const BridgeConnectionState({
    required this.status,
    required this.note,
    this.pcName,
    this.endpoint,
    this.sessionId,
    this.lastAckSeq,
    this.recoveryAction,
    this.remoteCode,
  });

  final BridgeConnectionStatus status;
  final String note;
  final String? pcName;
  final Uri? endpoint;
  final String? sessionId;
  final int? lastAckSeq;
  final String? recoveryAction;
  final ProtocolErrorCode? remoteCode;

  PairingCompatibilityIssue? get compatibilityIssue =>
      pairingCompatibilityIssueForProtocolError(remoteCode);

  factory BridgeConnectionState.unpaired({String? note}) {
    return BridgeConnectionState(
      status: BridgeConnectionStatus.unpaired,
      note: note ?? 'No trusted desktop is stored yet.',
    );
  }

  factory BridgeConnectionState.connecting({
    required String note,
    required String pcName,
    required Uri endpoint,
    String? sessionId,
    int? lastAckSeq,
    String? recoveryAction,
    ProtocolErrorCode? remoteCode,
  }) {
    return BridgeConnectionState(
      status: BridgeConnectionStatus.connecting,
      note: note,
      pcName: pcName,
      endpoint: endpoint,
      sessionId: sessionId,
      lastAckSeq: lastAckSeq,
      recoveryAction: recoveryAction,
      remoteCode: remoteCode,
    );
  }

  factory BridgeConnectionState.connected({
    required String note,
    required String pcName,
    required Uri endpoint,
    required String sessionId,
    required int lastAckSeq,
    String? recoveryAction,
    ProtocolErrorCode? remoteCode,
  }) {
    return BridgeConnectionState(
      status: BridgeConnectionStatus.connected,
      note: note,
      pcName: pcName,
      endpoint: endpoint,
      sessionId: sessionId,
      lastAckSeq: lastAckSeq,
      recoveryAction: recoveryAction,
      remoteCode: remoteCode,
    );
  }

  factory BridgeConnectionState.failed({
    required String note,
    String? pcName,
    Uri? endpoint,
    String? sessionId,
    int? lastAckSeq,
    String? recoveryAction,
    ProtocolErrorCode? remoteCode,
  }) {
    return BridgeConnectionState(
      status: BridgeConnectionStatus.failed,
      note: note,
      pcName: pcName,
      endpoint: endpoint,
      sessionId: sessionId,
      lastAckSeq: lastAckSeq,
      recoveryAction: recoveryAction,
      remoteCode: remoteCode,
    );
  }
}

enum BridgeSendIssue { accepted, connectionFailed, timedOut, rejected }

class BridgeSendResult {
  const BridgeSendResult({
    required this.issue,
    required this.requestId,
    required this.message,
    required this.attempts,
    required this.retryable,
    this.pcName,
    this.requestSeq,
    this.ackSeq,
    this.remoteCode,
  });

  final BridgeSendIssue issue;
  final String requestId;
  final String message;
  final int attempts;
  final bool retryable;
  final String? pcName;
  final int? requestSeq;
  final int? ackSeq;
  final ProtocolErrorCode? remoteCode;

  bool get accepted => issue == BridgeSendIssue.accepted;
}

abstract interface class PairingSocketSession {
  WebSocket get socket;

  Future<void> close([int? closeCode]);
}

class _PendingBridgeSend {
  _PendingBridgeSend({
    required this.requestId,
    required this.sessionId,
    required this.sequence,
    required this.frameJson,
    required this.completer,
  });

  final String requestId;
  final String sessionId;
  final int sequence;
  final String frameJson;
  final Completer<BridgeSendResult> completer;
  Timer? timeoutTimer;
  int attempts = 0;

  void cancelTimeout() {
    timeoutTimer?.cancel();
    timeoutTimer = null;
  }
}

class PcLinkClient implements PairingClient {
  PcLinkClient({
    required PairingStateStore stateStore,
    required PairingProtocolCodec protocolCodec,
    required String appVersion,
    PairingSocketConnector? socketConnector,
    Uuid? uuid,
    DateTime Function()? now,
    Duration sendAckTimeout = const Duration(seconds: 2),
    int maxSameSessionSendRetries = 1,
  }) : _stateStore = stateStore,
       _protocolCodec = protocolCodec,
       _appVersion = appVersion,
       _socketConnector = socketConnector ?? PairingSocketConnector(),
       _uuid = uuid ?? const Uuid(),
       _now = now ?? DateTime.now,
       _sendAckTimeout = sendAckTimeout,
       _maxSameSessionSendRetries = maxSameSessionSendRetries;

  static const String bridgeProbeText = '[voiceinputbridge-probe]';

  final PairingStateStore _stateStore;
  final PairingProtocolCodec _protocolCodec;
  final String _appVersion;
  final PairingSocketConnector _socketConnector;
  final Uuid _uuid;
  final DateTime Function() _now;
  final Duration _sendAckTimeout;
  final int _maxSameSessionSendRetries;
  final StreamController<PairingTransportException> _failureController =
      StreamController<PairingTransportException>.broadcast();
  final StreamController<PairingApproval> _approvalController =
      StreamController<PairingApproval>.broadcast();
  final StreamController<BridgeConnectionState> _connectionController =
      StreamController<BridgeConnectionState>.broadcast();

  StreamSubscription<dynamic>? _pairingSubscription;
  PairingSocketSession? _pairingSocketSession;
  bool _pairingClosingRequested = false;
  bool _pairingRemoteFailureSeen = false;
  bool _pairingTerminalFrameSeen = false;
  PairingQrPayload? _activePayload;

  StreamSubscription<dynamic>? _bridgeSubscription;
  PairingSocketSession? _bridgeSocketSession;
  bool _bridgeClosingRequested = false;
  bool _bridgeRemoteFailureSeen = false;
  TrustedDesktopBinding? _activeTrustedDesktop;
  String? _activeSessionId;
  String? _pendingProbeMessageId;
  _PendingBridgeSend? _pendingSend;
  BridgeConnectionState _connectionState = BridgeConnectionState.unpaired();

  @override
  Stream<PairingTransportException> get failures => _failureController.stream;

  @override
  Stream<PairingApproval> get approvals => _approvalController.stream;

  @override
  Stream<BridgeConnectionState> get connectionStates =>
      _connectionController.stream;

  @override
  BridgeConnectionState get currentConnectionState => _connectionState;

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(
    PairingQrPayload payload,
  ) async {
    await clearPendingPairing();

    final identity = await _stateStore.loadOrCreateIdentity();
    final endpoint = Uri.parse(payload.endpoint);
    final socketSession = await _socketConnector.connect(
      endpoint: endpoint,
      tlsSpkiSha256: payload.tlsSpkiSha256,
    );
    final socket = socketSession.socket;
    _pairingSocketSession = socketSession;
    _pairingClosingRequested = false;
    _pairingRemoteFailureSeen = false;
    _pairingTerminalFrameSeen = false;
    _activePayload = payload;
    _pairingSubscription = socket.listen(
      _handlePairingSocketData,
      onDone: _handlePairingSocketDone,
      onError: (Object error, StackTrace stackTrace) {
        if (_shouldIgnorePairingSocketTermination()) {
          return;
        }
        _failureController.add(
          PairingTransportException(
            PairingTransportIssue.connectionFailed,
            error.toString(),
          ),
        );
      },
      cancelOnError: false,
    );

    final request = _protocolCodec.buildPairRequest(
      identity: identity,
      qrPayload: payload,
      appVersion: _appVersion,
      messageId: _uuid.v4(),
      timestampMs: _now().toUtc().millisecondsSinceEpoch,
    );

    try {
      socket.add(_protocolCodec.encodePairRequest(request));
    } on Object catch (error) {
      await clearPendingPairing();
      throw PairingTransportException(
        PairingTransportIssue.sendFailed,
        error.toString(),
      );
    }

    return PairingSubmissionReceipt(
      pcName: payload.pcName,
      endpoint: endpoint,
      requestedAt: _now().toUtc(),
    );
  }

  @override
  Future<void> restoreTrustedSession() async {
    final trustedDesktop = await _stateStore.loadTrustedDesktop();
    if (trustedDesktop == null) {
      _emitConnection(BridgeConnectionState.unpaired());
      return;
    }

    await _openTrustedSession(trustedDesktop);
  }

  @override
  Future<void> clearPendingPairing() async {
    _pairingClosingRequested = true;
    _pairingTerminalFrameSeen = false;
    _activePayload = null;
    await _pairingSubscription?.cancel();
    _pairingSubscription = null;
    if (_pairingSocketSession != null) {
      final session = _pairingSocketSession!;
      _pairingSocketSession = null;
      await session.close(WebSocketStatus.goingAway);
    }
  }

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    final normalized = text.trim();
    if (normalized.isEmpty) {
      return const BridgeSendResult(
        issue: BridgeSendIssue.rejected,
        requestId: '',
        message: 'Typefree will not send an empty transcript.',
        attempts: 0,
        retryable: false,
      );
    }

    final activePending = _pendingSend;
    if (activePending != null) {
      return activePending.completer.future;
    }

    final binding = _activeTrustedDesktop;
    if (binding == null) {
      return const BridgeSendResult(
        issue: BridgeSendIssue.connectionFailed,
        requestId: '',
        message:
            'No trusted desktop is available yet. Pair with a desktop before sending text.',
        attempts: 0,
        retryable: false,
      );
    }

    if (normalized.length > binding.maxTextChars) {
      return BridgeSendResult(
        issue: BridgeSendIssue.rejected,
        requestId: '',
        message:
            'The confirmed text exceeds the desktop limit of ${binding.maxTextChars} characters.',
        attempts: 0,
        retryable: false,
        pcName: binding.pcName,
        remoteCode: ProtocolErrorCode.textTooLarge,
      );
    }

    final session = _bridgeSocketSession;
    final sessionId = _activeSessionId;
    if (session == null ||
        sessionId == null ||
        _connectionState.status != BridgeConnectionStatus.connected) {
      return BridgeSendResult(
        issue: BridgeSendIssue.connectionFailed,
        requestId: '',
        message:
            'The trusted desktop bridge is not connected. Reopen the trusted session before sending text.',
        attempts: 0,
        retryable: true,
        pcName: binding.pcName,
      );
    }

    final identity = await _stateStore.loadOrCreateIdentity();
    final requestId = _uuid.v4();
    final sequence = binding.lastAckSeq + 2;
    final message = _protocolCodec.buildInsertTextMessage(
      identity: identity,
      sessionId: sessionId,
      sequence: sequence,
      messageId: requestId,
      timestampMs: _now().toUtc().millisecondsSinceEpoch,
      text: normalized,
    );
    final pending = _PendingBridgeSend(
      requestId: requestId,
      sessionId: sessionId,
      sequence: sequence,
      frameJson: _protocolCodec.encodeInsertText(message),
      completer: Completer<BridgeSendResult>(),
    );
    _pendingSend = pending;
    unawaited(_dispatchPendingSend(pending, session.socket));
    return pending.completer.future;
  }

  @override
  Future<void> dispose() async {
    await clearPendingPairing();
    await _closeBridgeSession(emitUnpaired: false);
    await _failureController.close();
    await _approvalController.close();
    await _connectionController.close();
  }

  Future<void> _dispatchPendingSend(
    _PendingBridgeSend pending,
    WebSocket socket,
  ) async {
    if (!identical(_pendingSend, pending)) {
      return;
    }
    if (_activeSessionId != pending.sessionId) {
      _completePendingSend(
        pending,
        BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: pending.requestId,
          message:
              'The trusted desktop session changed before the text request could be sent.',
          attempts: pending.attempts,
          retryable: true,
          pcName: _activeTrustedDesktop?.pcName,
          requestSeq: pending.sequence,
        ),
      );
      return;
    }

    try {
      pending.attempts += 1;
      socket.add(pending.frameJson);
      _armPendingSendTimeout(pending);
    } on Object catch (error) {
      _completePendingSend(
        pending,
        BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: pending.requestId,
          message:
              'The desktop request could not be written to the trusted bridge. ${error.toString()}',
          attempts: pending.attempts,
          retryable: true,
          pcName: _activeTrustedDesktop?.pcName,
          requestSeq: pending.sequence,
        ),
      );
      final binding = _activeTrustedDesktop;
      if (binding != null) {
        _emitConnection(_mapBridgeFailure(binding, error.toString()));
      }
    }
  }

  void _armPendingSendTimeout(_PendingBridgeSend pending) {
    pending.cancelTimeout();
    pending.timeoutTimer = Timer(_sendAckTimeout, () {
      _handlePendingSendTimeout(pending);
    });
  }

  void _handlePendingSendTimeout(_PendingBridgeSend pending) {
    if (!identical(_pendingSend, pending)) {
      return;
    }

    final socket = _bridgeSocketSession?.socket;
    final sameSessionStillActive =
        socket != null &&
        _activeSessionId == pending.sessionId &&
        _connectionState.status == BridgeConnectionStatus.connected;
    if (sameSessionStillActive &&
        pending.attempts <= _maxSameSessionSendRetries) {
      unawaited(_dispatchPendingSend(pending, socket));
      return;
    }

    _completePendingSend(
      pending,
      BridgeSendResult(
        issue: BridgeSendIssue.timedOut,
        requestId: pending.requestId,
        message:
            'Typefree did not receive a desktop acknowledgement before the send timeout. The request may already have reached the PC, so the app will not auto-resend it again.',
        attempts: pending.attempts,
        retryable: false,
        pcName: _activeTrustedDesktop?.pcName,
        requestSeq: pending.sequence,
      ),
    );
  }

  Future<void> _finishPendingSendAck(
    AckMessage ack,
    _PendingBridgeSend pending,
  ) async {
    if (!identical(_pendingSend, pending) ||
        ack.payload.ackId != pending.requestId) {
      return;
    }

    final binding = _activeTrustedDesktop;
    if (binding != null) {
      final updatedBinding = binding.copyWith(lastAckSeq: ack.payload.ackSeq);
      await _persistTrustedDesktopProgress(
        updatedBinding,
        note:
            'Desktop acknowledged the latest text request. The trusted bridge remains ready.',
        status: BridgeConnectionStatus.connected,
        sessionId: ack.sessionId,
      );
    }

    _completePendingSend(
      pending,
      BridgeSendResult(
        issue: BridgeSendIssue.accepted,
        requestId: pending.requestId,
        message: pending.attempts > 1
            ? 'The desktop acknowledged the text request after a same-session retry. This mobile build still cannot tell whether Windows used direct delivery or clipboard fallback from ack alone.'
            : 'The desktop acknowledged the text request. This mobile build still cannot tell whether Windows used direct delivery or clipboard fallback from ack alone.',
        attempts: pending.attempts,
        retryable: false,
        pcName: _activeTrustedDesktop?.pcName,
        requestSeq: pending.sequence,
        ackSeq: ack.payload.ackSeq,
      ),
    );
  }

  Future<void> _finishPendingSendError(
    ProtocolErrorMessage errorMessage,
    _PendingBridgeSend pending,
  ) async {
    if (!identical(_pendingSend, pending)) {
      return;
    }

    final code = ProtocolErrorCode.tryParse(errorMessage.payload.code);
    final binding = _activeTrustedDesktop;
    if (binding != null) {
      final updatedBinding = binding.copyWith(lastAckSeq: pending.sequence);
      final requestLevelError = _isRequestLevelSendError(code);
      await _persistTrustedDesktopProgress(
        updatedBinding,
        note: requestLevelError
            ? 'Desktop rejected the latest text request, but the trusted bridge session is still open.'
            : 'Desktop reported a bridge-session error while processing the latest text request.',
        status: requestLevelError
            ? BridgeConnectionStatus.connected
            : BridgeConnectionStatus.failed,
        sessionId: errorMessage.sessionId ?? _activeSessionId,
      );
      if (!requestLevelError) {
        _bridgeRemoteFailureSeen = true;
        await _closeBridgeSession(emitUnpaired: false);
      }
    }

    _completePendingSend(
      pending,
      BridgeSendResult(
        issue: _isRequestLevelSendError(code)
            ? BridgeSendIssue.rejected
            : BridgeSendIssue.connectionFailed,
        requestId: pending.requestId,
        message: _mapSendErrorMessage(code, errorMessage.payload.message),
        attempts: pending.attempts,
        retryable: false,
        pcName: _activeTrustedDesktop?.pcName,
        requestSeq: pending.sequence,
        remoteCode: code,
      ),
    );
  }

  Future<void> _recordLateAck(AckMessage ack) async {
    final binding = _activeTrustedDesktop;
    if (binding == null || ack.sessionId != _activeSessionId) {
      return;
    }
    if (ack.payload.ackSeq <= binding.lastAckSeq) {
      return;
    }
    final updatedBinding = binding.copyWith(lastAckSeq: ack.payload.ackSeq);
    await _persistTrustedDesktopProgress(
      updatedBinding,
      note:
          'Desktop acknowledged a previous bridge request. The trusted bridge remains ready.',
      status: BridgeConnectionStatus.connected,
      sessionId: ack.sessionId,
    );
  }

  void _completePendingSend(
    _PendingBridgeSend pending,
    BridgeSendResult result,
  ) {
    if (!identical(_pendingSend, pending)) {
      return;
    }
    pending.cancelTimeout();
    _pendingSend = null;
    if (!pending.completer.isCompleted) {
      pending.completer.complete(result);
    }
  }

  Future<void> _persistTrustedDesktopProgress(
    TrustedDesktopBinding updatedBinding, {
    required String note,
    required BridgeConnectionStatus status,
    required String? sessionId,
  }) async {
    _activeTrustedDesktop = updatedBinding;
    try {
      await _stateStore.saveTrustedDesktop(updatedBinding);
    } on Object catch (error) {
      _emitConnection(_mapBridgeFailure(updatedBinding, error.toString()));
      return;
    }

    final endpoint = Uri.parse(updatedBinding.endpoint);
    switch (status) {
      case BridgeConnectionStatus.connected:
        _emitConnection(
          BridgeConnectionState.connected(
            note: note,
            pcName: updatedBinding.pcName,
            endpoint: endpoint,
            sessionId: sessionId ?? _activeSessionId ?? '',
            lastAckSeq: updatedBinding.lastAckSeq,
          ),
        );
      case BridgeConnectionStatus.connecting:
        _emitConnection(
          BridgeConnectionState.connecting(
            note: note,
            pcName: updatedBinding.pcName,
            endpoint: endpoint,
            sessionId: sessionId ?? _activeSessionId,
            lastAckSeq: updatedBinding.lastAckSeq,
          ),
        );
      case BridgeConnectionStatus.failed:
        _emitConnection(
          BridgeConnectionState.failed(
            note: note,
            pcName: updatedBinding.pcName,
            endpoint: endpoint,
            sessionId: sessionId ?? _activeSessionId,
            lastAckSeq: updatedBinding.lastAckSeq,
          ),
        );
      case BridgeConnectionStatus.unpaired:
        _emitConnection(BridgeConnectionState.unpaired(note: note));
    }
  }

  bool _isRequestLevelSendError(ProtocolErrorCode? code) {
    return switch (code) {
      ProtocolErrorCode.capabilityNotSupported ||
      ProtocolErrorCode.textTooLarge ||
      ProtocolErrorCode.inputInjectionFailed ||
      ProtocolErrorCode.serverInternal => true,
      _ => false,
    };
  }

  String _mapSendErrorMessage(ProtocolErrorCode? code, String details) {
    return switch (code) {
      ProtocolErrorCode.inputInjectionFailed =>
        '$details The desktop rejected delivery for the current target instead of silently pretending success.',
      ProtocolErrorCode.textTooLarge =>
        '$details Shorten the confirmed text before sending it again.',
      ProtocolErrorCode.capabilityNotSupported =>
        '$details The current desktop session does not expose this delivery capability.',
      ProtocolErrorCode.serverInternal =>
        '$details The desktop reported an internal delivery failure.',
      ProtocolErrorCode.authPairingNotFound ||
      ProtocolErrorCode.authDeviceRevoked ||
      ProtocolErrorCode.protocolSeqMismatch ||
      ProtocolErrorCode.protocolTimestampSkew =>
        '$details The trusted bridge session is no longer usable for this request.',
      _ => details,
    };
  }

  void _handlePairingSocketData(dynamic raw) {
    if (raw is! String) {
      return;
    }
    final errorMessage = _protocolCodec.tryParseErrorMessage(raw);
    if (errorMessage != null) {
      _pairingRemoteFailureSeen = true;
      _failureController.add(_mapRemoteError(errorMessage));
      return;
    }
    final pairAccept = _protocolCodec.tryParsePairAcceptMessage(raw);
    if (pairAccept == null) {
      return;
    }
    _pairingTerminalFrameSeen = true;
    unawaited(_completeApproval(pairAccept));
  }

  Future<void> _completeApproval(PairAcceptMessage pairAccept) async {
    final payload = _activePayload;
    if (payload == null) {
      return;
    }

    final binding = TrustedDesktopBinding(
      pairingId: pairAccept.payload.pairingId,
      pcId: payload.pcId,
      pcName: payload.pcName,
      endpoint: payload.endpoint,
      tlsSpkiSha256: payload.tlsSpkiSha256,
      pcPubkey: pairAccept.payload.pcPubkey,
      maxTextChars: pairAccept.payload.policy.maxTextChars,
      lastAckSeq: 0,
    );

    try {
      await _stateStore.saveTrustedDesktop(binding);
    } on Object catch (error) {
      _failureController.add(
        PairingTransportException(
          PairingTransportIssue.protocolRejected,
          'The trusted desktop record could not be saved locally. ${error.toString()}',
        ),
      );
      return;
    }

    _approvalController.add(
      PairingApproval(
        pcName: payload.pcName,
        endpoint: Uri.parse(payload.endpoint),
        receivedAt: _now().toUtc(),
        pairingId: pairAccept.payload.pairingId,
        pcPubkey: pairAccept.payload.pcPubkey,
        maxTextChars: pairAccept.payload.policy.maxTextChars,
      ),
    );

    await clearPendingPairing();
    await _openTrustedSession(binding);
  }

  void _handlePairingSocketDone() {
    final socket = _pairingSocketSession?.socket;
    final session = _pairingSocketSession;
    _pairingSocketSession = null;
    if (session != null) {
      unawaited(session.close());
    }
    if (_shouldIgnorePairingSocketTermination()) {
      return;
    }
    final code = socket?.closeCode;
    final suffix = code == null ? '' : ' Close code: $code.';
    _failureController.add(
      PairingTransportException(
        PairingTransportIssue.connectionClosed,
        'The desktop pairing socket closed before approval completed.$suffix',
      ),
    );
  }

  bool _shouldIgnorePairingSocketTermination() {
    return _pairingClosingRequested ||
        _pairingRemoteFailureSeen ||
        _pairingTerminalFrameSeen;
  }

  Future<void> _openTrustedSession(TrustedDesktopBinding binding) async {
    await _closeBridgeSession(emitUnpaired: false);

    final identity = await _stateStore.loadOrCreateIdentity();
    final endpoint = Uri.parse(binding.endpoint);
    _activeTrustedDesktop = binding;
    _activeSessionId = _uuid.v4();
    _pendingProbeMessageId = null;
    _emitConnection(
      BridgeConnectionState.connecting(
        note: 'Opening a trusted WSS session to ${binding.pcName}.',
        pcName: binding.pcName,
        endpoint: endpoint,
        sessionId: _activeSessionId,
        lastAckSeq: binding.lastAckSeq,
      ),
    );

    PairingSocketSession socketSession;
    try {
      socketSession = await _socketConnector.connect(
        endpoint: endpoint,
        tlsSpkiSha256: binding.tlsSpkiSha256,
      );
    } on PairingTransportException catch (error) {
      _emitConnection(_mapBridgeFailure(binding, error.details));
      return;
    } on Object catch (error) {
      _emitConnection(
        BridgeConnectionState.failed(
          note:
              'The trusted desktop could not reopen a secure bridge session. ${error.toString()}',
          pcName: binding.pcName,
          endpoint: endpoint,
          sessionId: _activeSessionId,
          lastAckSeq: binding.lastAckSeq,
        ),
      );
      return;
    }

    final socket = socketSession.socket;
    _bridgeSocketSession = socketSession;
    _bridgeClosingRequested = false;
    _bridgeRemoteFailureSeen = false;
    _bridgeSubscription = socket.listen(
      _handleBridgeSocketData,
      onDone: _handleBridgeSocketDone,
      onError: (Object error, StackTrace stackTrace) {
        _emitConnection(_mapBridgeFailure(binding, error.toString()));
      },
      cancelOnError: false,
    );

    final hello = _protocolCodec.buildHelloMessage(
      identity: identity,
      trustedDesktop: binding,
      messageId: _uuid.v4(),
      sessionId: _activeSessionId!,
      timestampMs: _now().toUtc().millisecondsSinceEpoch,
    );

    try {
      socket.add(_protocolCodec.encodeHello(hello));
    } on Object catch (error) {
      await _closeBridgeSession(emitUnpaired: false);
      _emitConnection(_mapBridgeFailure(binding, error.toString()));
    }
  }

  void _handleBridgeSocketData(dynamic raw) {
    if (raw is! String) {
      return;
    }

    final errorMessage = _protocolCodec.tryParseErrorMessage(raw);
    if (errorMessage != null) {
      final pendingSend = _pendingSend;
      if (pendingSend != null &&
          errorMessage.sessionId == pendingSend.sessionId) {
        unawaited(_finishPendingSendError(errorMessage, pendingSend));
        return;
      }

      _bridgeRemoteFailureSeen = true;
      final binding = _activeTrustedDesktop;
      final code = ProtocolErrorCode.tryParse(errorMessage.payload.code);
      _emitConnection(
        _mapBridgeRemoteError(
          binding,
          code: code,
          sessionId: errorMessage.sessionId ?? _activeSessionId,
          details: errorMessage.payload.message,
        ),
      );
      unawaited(_closeBridgeSession(emitUnpaired: false));
      return;
    }

    final helloAck = _protocolCodec.tryParseHelloAckMessage(raw);
    if (helloAck != null) {
      final compatibilityCode = _evaluateHelloAckCompatibility(helloAck);
      if (compatibilityCode != null) {
        _bridgeRemoteFailureSeen = true;
        final binding = _activeTrustedDesktop;
        _emitConnection(
          _mapBridgeRemoteError(
            binding,
            code: compatibilityCode,
            sessionId: helloAck.payload.sessionId,
            details:
                'The desktop hello_ack did not satisfy the required Typefree compatibility contract.',
          ),
        );
        unawaited(_closeBridgeSession(emitUnpaired: false));
        return;
      }
      unawaited(_sendBridgeProbe(helloAck));
      return;
    }

    final ack = _protocolCodec.tryParseAckMessage(raw);
    if (ack != null) {
      if (_pendingProbeMessageId != null) {
        unawaited(_finishProbeAck(ack));
        return;
      }

      final pendingSend = _pendingSend;
      if (pendingSend != null && ack.payload.ackId == pendingSend.requestId) {
        unawaited(_finishPendingSendAck(ack, pendingSend));
        return;
      }

      unawaited(_recordLateAck(ack));
    }
  }

  Future<void> _sendBridgeProbe(HelloAckMessage helloAck) async {
    final binding = _activeTrustedDesktop;
    final socket = _bridgeSocketSession?.socket;
    if (binding == null || socket == null) {
      return;
    }

    final identity = await _stateStore.loadOrCreateIdentity();
    final probeMessageId = _uuid.v4();
    _pendingProbeMessageId = probeMessageId;
    _emitConnection(
      BridgeConnectionState.connecting(
        note:
            'Desktop accepted hello. Sending the bridge probe before voice input is enabled.',
        pcName: binding.pcName,
        endpoint: Uri.parse(binding.endpoint),
        sessionId: helloAck.payload.sessionId,
        lastAckSeq: binding.lastAckSeq,
      ),
    );

    final probe = _protocolCodec.buildBridgeProbeMessage(
      identity: identity,
      sessionId: helloAck.payload.sessionId,
      sequence: helloAck.payload.seqStart + 1,
      messageId: probeMessageId,
      timestampMs: _now().toUtc().millisecondsSinceEpoch,
      probeText: bridgeProbeText,
    );

    try {
      socket.add(_protocolCodec.encodeInsertText(probe));
    } on Object catch (error) {
      await _closeBridgeSession(emitUnpaired: false);
      _emitConnection(_mapBridgeFailure(binding, error.toString()));
    }
  }

  Future<void> _finishProbeAck(AckMessage ack) async {
    final binding = _activeTrustedDesktop;
    if (binding == null) {
      return;
    }
    if (_pendingProbeMessageId != null &&
        ack.payload.ackId != _pendingProbeMessageId) {
      return;
    }

    final updatedBinding = binding.copyWith(lastAckSeq: ack.payload.ackSeq);
    _activeTrustedDesktop = updatedBinding;
    _pendingProbeMessageId = null;
    try {
      await _stateStore.saveTrustedDesktop(updatedBinding);
    } on Object catch (error) {
      await _closeBridgeSession(emitUnpaired: false);
      _emitConnection(_mapBridgeFailure(binding, error.toString()));
      return;
    }
    _emitConnection(
      BridgeConnectionState.connected(
        note:
            'Desktop acknowledged the bridge probe. The reusable session is ready.',
        pcName: updatedBinding.pcName,
        endpoint: Uri.parse(updatedBinding.endpoint),
        sessionId: ack.sessionId,
        lastAckSeq: ack.payload.ackSeq,
      ),
    );
  }

  void _handleBridgeSocketDone() {
    final socket = _bridgeSocketSession?.socket;
    final session = _bridgeSocketSession;
    _bridgeSocketSession = null;
    if (session != null) {
      unawaited(session.close());
    }
    if (_bridgeClosingRequested || _bridgeRemoteFailureSeen) {
      return;
    }
    final binding = _activeTrustedDesktop;
    final code = socket?.closeCode;
    final suffix = code == null ? '' : ' Close code: $code.';
    final pendingSend = _pendingSend;
    if (pendingSend != null) {
      _completePendingSend(
        pendingSend,
        BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: pendingSend.requestId,
          message:
              'The trusted bridge socket closed before the desktop acknowledged the latest text request.$suffix',
          attempts: pendingSend.attempts,
          retryable: false,
          pcName: binding?.pcName,
          requestSeq: pendingSend.sequence,
        ),
      );
    }
    _emitConnection(
      BridgeConnectionState.failed(
        note: 'The reusable bridge socket closed unexpectedly.$suffix',
        pcName: binding?.pcName,
        endpoint: binding == null ? null : Uri.parse(binding.endpoint),
        sessionId: _activeSessionId,
        lastAckSeq: binding?.lastAckSeq,
      ),
    );
  }

  Future<void> _closeBridgeSession({required bool emitUnpaired}) async {
    _bridgeClosingRequested = true;
    final pendingSend = _pendingSend;
    if (pendingSend != null) {
      _completePendingSend(
        pendingSend,
        BridgeSendResult(
          issue: BridgeSendIssue.connectionFailed,
          requestId: pendingSend.requestId,
          message:
              'The trusted bridge session closed before the desktop acknowledged the text request.',
          attempts: pendingSend.attempts,
          retryable: false,
          pcName: _activeTrustedDesktop?.pcName,
          requestSeq: pendingSend.sequence,
        ),
      );
    }
    await _bridgeSubscription?.cancel();
    _bridgeSubscription = null;
    if (_bridgeSocketSession != null) {
      final session = _bridgeSocketSession!;
      _bridgeSocketSession = null;
      await session.close(WebSocketStatus.goingAway);
    }
    if (emitUnpaired) {
      _emitConnection(BridgeConnectionState.unpaired());
    }
  }

  void _emitConnection(BridgeConnectionState state) {
    _connectionState = state;
    _connectionController.add(state);
  }

  BridgeConnectionState _mapBridgeFailure(
    TrustedDesktopBinding binding,
    String details,
  ) {
    return BridgeConnectionState.failed(
      note:
          'The trusted desktop session could not complete hello/probe verification. $details',
      pcName: binding.pcName,
      endpoint: Uri.parse(binding.endpoint),
      sessionId: _activeSessionId,
      lastAckSeq: binding.lastAckSeq,
    );
  }

  BridgeConnectionState _mapBridgeRemoteError(
    TrustedDesktopBinding? binding, {
    required ProtocolErrorCode? code,
    required String? sessionId,
    required String details,
  }) {
    final compatibility = pairingCompatibilityProjectionForProtocolError(code);
    if (compatibility != null) {
      return BridgeConnectionState.failed(
        note: compatibility.bridgeNote,
        pcName: binding?.pcName,
        endpoint: binding == null ? null : Uri.parse(binding.endpoint),
        sessionId: sessionId,
        lastAckSeq: binding?.lastAckSeq,
        recoveryAction: compatibility.bridgeRecoveryAction,
        remoteCode: code,
      );
    }

    return BridgeConnectionState.failed(
      note: details,
      pcName: binding?.pcName,
      endpoint: binding == null ? null : Uri.parse(binding.endpoint),
      sessionId: sessionId,
      lastAckSeq: binding?.lastAckSeq,
      remoteCode: code,
    );
  }

  ProtocolErrorCode? _evaluateHelloAckCompatibility(HelloAckMessage helloAck) {
    if (helloAck.version != PairingProtocolCodec.protocolVersion) {
      return ProtocolErrorCode.protocolVersionUnsupported;
    }

    if (!helloAck.payload.serverCapabilities.contains(
      PairingCapability.insertText,
    )) {
      return ProtocolErrorCode.capabilityNotSupported;
    }

    return null;
  }

  PairingTransportException _mapRemoteError(ProtocolErrorMessage message) {
    final code = ProtocolErrorCode.tryParse(message.payload.code);
    final compatibility = pairingCompatibilityProjectionForProtocolError(code);
    if (compatibility != null) {
      return PairingTransportException(
        PairingTransportIssue.protocolRejected,
        compatibility.pairingMessage,
        remoteCode: code,
      );
    }
    return switch (code) {
      ProtocolErrorCode.authTlsPinMismatch => PairingTransportException(
        PairingTransportIssue.tlsPinMismatch,
        message.payload.message,
        remoteCode: code,
      ),
      ProtocolErrorCode.pairTokenExpired ||
      ProtocolErrorCode.pairTokenInvalid ||
      ProtocolErrorCode.pairUserRejected => PairingTransportException(
        PairingTransportIssue.tokenRejected,
        message.payload.message,
        remoteCode: code,
      ),
      _ => PairingTransportException(
        PairingTransportIssue.protocolRejected,
        message.payload.message,
        remoteCode: code,
      ),
    };
  }
}

class PairingSocketConnector {
  PairingSocketConnector({TlsPinVerifier? pinVerifier})
    : _pinVerifier = pinVerifier ?? const TlsPinVerifier();

  final TlsPinVerifier _pinVerifier;

  Future<PairingSocketSession> connect({
    required Uri endpoint,
    required String tlsSpkiSha256,
  }) async {
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 6)
      ..findProxy = (_) => 'DIRECT';

    var sawCertificate = false;
    var acceptedCertificate = false;
    client.badCertificateCallback =
        (X509Certificate certificate, String host, int port) {
          sawCertificate = true;
          return acceptedCertificate = _pinVerifier.matchesCertificate(
            certificate: certificate,
            expectedPin: tlsSpkiSha256,
            expectedHost: endpoint.host,
            expectedPort: endpoint.port,
            host: host,
            port: port,
          );
        };

    try {
      final socket = await WebSocket.connect(
        endpoint.toString(),
        customClient: client,
      );
      return _ConnectedPairingSocket(socket: socket, client: client);
    } on HandshakeException catch (error) {
      client.close(force: true);
      if (sawCertificate && !acceptedCertificate) {
        throw const PairingTransportException(
          PairingTransportIssue.tlsPinMismatch,
          'The desktop certificate did not match the advertised TLS pin.',
        );
      }
      throw PairingTransportException(
        PairingTransportIssue.connectionFailed,
        error.message,
      );
    } on SocketException catch (error) {
      client.close(force: true);
      throw PairingTransportException(
        PairingTransportIssue.connectionFailed,
        error.message,
      );
    } on WebSocketException catch (error) {
      client.close(force: true);
      throw PairingTransportException(
        PairingTransportIssue.connectionFailed,
        error.message,
      );
    }
  }
}

class _ConnectedPairingSocket implements PairingSocketSession {
  _ConnectedPairingSocket({required this.socket, required HttpClient client})
    : _client = client;

  @override
  final WebSocket socket;
  final HttpClient _client;
  bool _closed = false;

  @override
  Future<void> close([int? closeCode]) async {
    if (_closed) {
      return;
    }
    _closed = true;
    try {
      await socket.close(closeCode);
    } catch (_) {
      // The socket may already be closed by the desktop side.
    } finally {
      _client.close(force: true);
    }
  }
}

class TlsPinVerifier {
  const TlsPinVerifier();

  String pinFromPem(String pem) {
    return _pinFromPem(pem);
  }

  bool matchesCertificate({
    required X509Certificate certificate,
    required String expectedPin,
    required String expectedHost,
    required int expectedPort,
    required String host,
    required int port,
  }) {
    if (host != expectedHost || port != expectedPort) {
      return false;
    }

    final actualPin = _pinFromPem(certificate.pem);
    return actualPin == expectedPin;
  }

  String _pinFromPem(String pem) {
    final spkiBytes = _extractSubjectPublicKeyInfoDer(pem);
    final digest = crypto.sha256.convert(spkiBytes);
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  List<int> _extractSubjectPublicKeyInfoDer(String pem) {
    final derBytes = _decodePemBlock(pem);
    final parser = ASN1Parser(Uint8List.fromList(derBytes));
    final certificate = parser.nextObject() as ASN1Sequence;
    final tbsCertificate = certificate.elements.first as ASN1Sequence;
    final hasExplicitVersion = tbsCertificate.elements.first.tag == 0xA0;
    final subjectPublicKeyIndex = hasExplicitVersion ? 6 : 5;
    final spki = tbsCertificate.elements[subjectPublicKeyIndex] as ASN1Sequence;
    return spki.encodedBytes;
  }

  Uint8List _decodePemBlock(String pem) {
    final buffer = StringBuffer();
    for (final line in pem.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('-----')) {
        continue;
      }
      buffer.write(trimmed);
    }
    return Uint8List.fromList(base64Decode(buffer.toString()));
  }
}
