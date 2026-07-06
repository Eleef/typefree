import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/error_codes.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';
import 'package:mobile/features/pairing/pairing_controller.dart';

void main() {
  const codec = PairingProtocolCodec();
  final fixedNow = DateTime.utc(2026, 4, 4, 12);

  group('PairingController', () {
    test('moves from scanning to waiting approval on success', () async {
      final client = _FakePairingClient();
      final completer = Completer<PairingSubmissionReceipt>();
      client.submitHandler = (_) => completer.future;
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: client,
        clock: () => fixedNow,
      );
      addTearDown(controller.dispose);

      final seenStages = <PairingStage>[controller.stage];
      controller.addListener(() => seenStages.add(controller.stage));

      final future = controller.handleScan(_validQrPayloadJson(fixedNow));

      expect(controller.stage, PairingStage.connecting);
      completer.complete(
        PairingSubmissionReceipt(
          pcName: 'Office Desktop',
          endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
          requestedAt: fixedNow,
        ),
      );
      await future;

      expect(
        seenStages,
        containsAllInOrder(<PairingStage>[
          PairingStage.scanning,
          PairingStage.validating,
          PairingStage.connecting,
          PairingStage.waitingApproval,
        ]),
      );
      expect(controller.statusTitle, 'Waiting for desktop approval');
      expect(controller.currentPcLabel, 'Office Desktop');
    });

    test('ignores duplicate scans after first scan starts', () async {
      final client = _FakePairingClient();
      final completer = Completer<PairingSubmissionReceipt>();
      client.submitHandler = (_) => completer.future;
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: client,
        clock: () => fixedNow,
      );
      addTearDown(controller.dispose);

      final firstScan = controller.handleScan(_validQrPayloadJson(fixedNow));
      await Future<void>.delayed(Duration.zero);
      await controller.handleScan(_validQrPayloadJson(fixedNow));

      expect(client.submitPairRequestCalls, 1);
      completer.complete(
        PairingSubmissionReceipt(
          pcName: 'Office Desktop',
          endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
          requestedAt: fixedNow,
        ),
      );
      await firstScan;
      expect(controller.stage, PairingStage.waitingApproval);
    });

    test('surfaces malformed QR payload failures', () async {
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: _FakePairingClient(),
        clock: () => fixedNow,
      );
      addTearDown(controller.dispose);

      await controller.handleScan('{bad json');

      expect(controller.stage, PairingStage.failure);
      expect(controller.failure?.category, PairingFailureCategory.qrPayload);
      expect(controller.failure?.title, '二维码无法识别');
    });

    test('maps pin mismatch into a security failure', () async {
      final client = _FakePairingClient()
        ..submitHandler = (_) => throw const PairingTransportException(
          PairingTransportIssue.tlsPinMismatch,
          'pin mismatch',
          remoteCode: ProtocolErrorCode.authTlsPinMismatch,
        );
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: client,
        clock: () => fixedNow,
      );
      addTearDown(controller.dispose);

      await controller.handleScan(_validQrPayloadJson(fixedNow));

      expect(controller.stage, PairingStage.failure);
      expect(controller.failure?.category, PairingFailureCategory.security);
      expect(controller.failure?.title, '桌面身份校验失败');
    });

    test(
      'maps protocol version mismatch into a compatibility failure',
      () async {
        final client = _FakePairingClient()
          ..submitHandler = (_) => throw const PairingTransportException(
            PairingTransportIssue.protocolRejected,
            'ERR_PROTOCOL_VERSION_UNSUPPORTED',
            remoteCode: ProtocolErrorCode.protocolVersionUnsupported,
          );
        final controller = PairingController(
          protocolCodec: codec,
          pairingClient: client,
          clock: () => fixedNow,
        );
        addTearDown(controller.dispose);

        await controller.handleScan(_validQrPayloadJson(fixedNow));

        expect(controller.stage, PairingStage.failure);
        expect(
          controller.failure?.category,
          PairingFailureCategory.compatibility,
        );
        expect(
          controller.failure?.title,
          'This desktop needs a compatible Typefree build',
        );
        expect(
          controller.failure?.message,
          contains('not on compatible Typefree builds yet'),
        );
        expect(controller.primaryActionLabel, 'Back to pairing');
      },
    );

    test('maps capability mismatch into a compatibility failure', () async {
      final client = _FakePairingClient()
        ..submitHandler = (_) => throw const PairingTransportException(
          PairingTransportIssue.protocolRejected,
          'ERR_CAPABILITY_NOT_SUPPORTED',
          remoteCode: ProtocolErrorCode.capabilityNotSupported,
        );
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: client,
        clock: () => fixedNow,
      );
      addTearDown(controller.dispose);

      await controller.handleScan(_validQrPayloadJson(fixedNow));

      expect(controller.stage, PairingStage.failure);
      expect(
        controller.failure?.category,
        PairingFailureCategory.compatibility,
      );
      expect(
        controller.failure?.message,
        contains(
          'does not support the secure bridge feature this phone expects',
        ),
      );
      expect(
        controller.failure?.recoveryAction,
        contains('Update the desktop app to a compatible build'),
      );
    });

    test(
      'moves from waiting approval to paired when pair_accept arrives',
      () async {
        final client = _FakePairingClient()
          ..submitHandler = (_) async => PairingSubmissionReceipt(
            pcName: 'Office Desktop',
            endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
            requestedAt: fixedNow,
          );
        final controller = PairingController(
          protocolCodec: codec,
          pairingClient: client,
          clock: () => fixedNow,
        );
        addTearDown(controller.dispose);

        await controller.handleScan(_validQrPayloadJson(fixedNow));
        client.emitApproval(
          PairingApproval(
            pcName: 'Office Desktop',
            endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
            receivedAt: fixedNow,
            pairingId: 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
            pcPubkey: 'cGNfcHVia2V5',
            maxTextChars: 4000,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(controller.stage, PairingStage.paired);
        expect(
          controller.approval?.pairingId,
          'f2d76426-86a8-40f5-b1d2-73e971b6b714',
        );
        expect(controller.statusTitle, 'Desktop pairing complete');
      },
    );

    test('projects bridge state transitions from the client', () async {
      final client = _FakePairingClient();
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: client,
        clock: () => fixedNow,
      );
      addTearDown(controller.dispose);

      client.emitBridgeState(
        BridgeConnectionState.connecting(
          note: 'Opening a trusted WSS session.',
          pcName: 'Office Desktop',
          endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
          sessionId: '22222222-2222-4222-8222-222222222222',
          lastAckSeq: 0,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.bridgeState.status, BridgeConnectionStatus.connecting);

      client.emitBridgeState(
        BridgeConnectionState.connected(
          note: 'Desktop acknowledged the bridge probe.',
          pcName: 'Office Desktop',
          endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
          sessionId: '22222222-2222-4222-8222-222222222222',
          lastAckSeq: 2,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.bridgeState.status, BridgeConnectionStatus.connected);
      expect(controller.bridgeState.lastAckSeq, 2);
    });

    test(
      'restart resets state to scanning and clears pending pairing',
      () async {
        final client = _FakePairingClient()
          ..submitHandler = (_) async => PairingSubmissionReceipt(
            pcName: 'Office Desktop',
            endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
            requestedAt: fixedNow,
          );
        final controller = PairingController(
          protocolCodec: codec,
          pairingClient: client,
          clock: () => fixedNow,
        );
        addTearDown(controller.dispose);

        await controller.handleScan(_validQrPayloadJson(fixedNow));
        expect(controller.stage, PairingStage.waitingApproval);

        await controller.restartScanning();

        expect(controller.stage, PairingStage.scanning);
        expect(controller.failure, isNull);
        expect(controller.activePayload, isNull);
        expect(controller.receipt, isNull);
        expect(controller.approval, isNull);
        expect(controller.isScannerEnabled, isTrue);
        expect(client.clearPendingPairingCalls, greaterThanOrEqualTo(1));
      },
    );

    test(
      'ignores transport failure once pairing has already completed',
      () async {
        final client = _FakePairingClient()
          ..submitHandler = (_) async => PairingSubmissionReceipt(
            pcName: 'Office Desktop',
            endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
            requestedAt: fixedNow,
          );
        final controller = PairingController(
          protocolCodec: codec,
          pairingClient: client,
          clock: () => fixedNow,
        );
        addTearDown(controller.dispose);

        await controller.handleScan(_validQrPayloadJson(fixedNow));
        client.emitApproval(
          PairingApproval(
            pcName: 'Office Desktop',
            endpoint: Uri.parse('wss://192.168.1.40:38473/ws'),
            receivedAt: fixedNow,
            pairingId: 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
            pcPubkey: 'cGNfcHVia2V5',
            maxTextChars: 4000,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.stage, PairingStage.paired);

        client.emitFailure(
          const PairingTransportException(
            PairingTransportIssue.connectionClosed,
            'stale close',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(controller.stage, PairingStage.paired);
      },
    );

    test('can borrow a shared pairing client without disposing it', () async {
      final client = _FakePairingClient();
      final controller = PairingController(
        protocolCodec: codec,
        pairingClient: client,
        disposePairingClient: false,
        clock: () => fixedNow,
      );

      controller.dispose();

      expect(client.disposeCallCount, 0);
      await client.dispose();
    });
  });
}

class _FakePairingClient implements PairingClient {
  final StreamController<PairingTransportException> _failures =
      StreamController<PairingTransportException>.broadcast();
  final StreamController<PairingApproval> _approvals =
      StreamController<PairingApproval>.broadcast();
  final StreamController<BridgeConnectionState> _bridgeStates =
      StreamController<BridgeConnectionState>.broadcast();

  Future<PairingSubmissionReceipt> Function(PairingQrPayload payload)?
  submitHandler;
  int clearPendingPairingCalls = 0;
  int submitPairRequestCalls = 0;
  int disposeCallCount = 0;
  int restoreTrustedSessionCalls = 0;
  BridgeConnectionState _currentConnectionState =
      BridgeConnectionState.unpaired();

  @override
  Stream<PairingTransportException> get failures => _failures.stream;

  @override
  Stream<PairingApproval> get approvals => _approvals.stream;

  @override
  Stream<BridgeConnectionState> get connectionStates => _bridgeStates.stream;

  @override
  BridgeConnectionState get currentConnectionState => _currentConnectionState;

  void emitFailure(PairingTransportException failure) {
    _failures.add(failure);
  }

  void emitApproval(PairingApproval approval) {
    _approvals.add(approval);
  }

  void emitBridgeState(BridgeConnectionState state) {
    _currentConnectionState = state;
    _bridgeStates.add(state);
  }

  @override
  Future<void> clearPendingPairing() async {
    clearPendingPairingCalls += 1;
  }

  @override
  Future<void> dispose() async {
    disposeCallCount += 1;
    await _failures.close();
    await _approvals.close();
    await _bridgeStates.close();
  }

  @override
  Future<void> restoreTrustedSession() async {
    restoreTrustedSessionCalls += 1;
  }

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) {
    throw UnimplementedError('sendConfirmedText is not used in pairing tests.');
  }

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(PairingQrPayload payload) {
    submitPairRequestCalls += 1;
    final handler = submitHandler;
    if (handler != null) {
      return handler(payload);
    }
    throw UnimplementedError('submitHandler must be provided for tests.');
  }
}

String _validQrPayloadJson(DateTime now, {DateTime? expiresAt}) {
  return jsonEncode(<String, Object?>{
    'v': 1,
    'pc_id': '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
    'pc_name': 'Office Desktop',
    'endpoint': 'wss://192.168.1.40:38473/ws',
    'tls_spki_sha256': '2KOMwBQhu3CQ6-jHUq132HJIpQHsbcPUfcEYTpfmpzU',
    'pair_token': 'pairing-token-voiceinputbridge',
    'expires_at': (expiresAt ?? now.add(const Duration(minutes: 5)))
        .millisecondsSinceEpoch,
    'cap': const ['insert_text'],
    'challenge': 'desktop-challenge-value',
  });
}
