import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/control/mobile_automation_controller.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/pc_link_client.dart';

void main() {
  const protocolCodec = PairingProtocolCodec();

  test(
    'automation controller submits raw QR payload JSON without scanner UI',
    () async {
      final pairingClient = _RecordingPairingClient();
      final controller = MobileAutomationController(
        protocolCodec: protocolCodec,
        pairingClient: pairingClient,
      );
      final rawPayload = _validQrPayloadJson();

      final receipt = await controller.submitQrPayloadJson(rawPayload);

      expect(receipt.pcName, 'Desktop Harness');
      expect(pairingClient.submittedPayload, isNotNull);
      expect(pairingClient.submittedPayload?.pcName, 'Desktop Harness');
      expect(
        pairingClient.submittedPayload?.endpoint,
        'wss://127.0.0.1:38473/ws',
      );
    },
  );

  test(
    'automation controller sends text through existing trusted bridge seam',
    () async {
      final pairingClient = _RecordingPairingClient();
      final controller = MobileAutomationController(
        protocolCodec: protocolCodec,
        pairingClient: pairingClient,
      );

      final result = await controller.sendText('hello_from_automation');

      expect(pairingClient.lastSentText, 'hello_from_automation');
      expect(result.issue, BridgeSendIssue.accepted);
    },
  );
}

class _RecordingPairingClient implements PairingClient {
  PairingQrPayload? submittedPayload;
  String? lastSentText;

  @override
  Stream<PairingApproval> get approvals => const Stream.empty();

  @override
  Stream<BridgeConnectionState> get connectionStates => const Stream.empty();

  @override
  BridgeConnectionState get currentConnectionState =>
      BridgeConnectionState.connected(
        note: 'ready',
        pcName: 'Desktop Harness',
        endpoint: Uri.parse('wss://127.0.0.1:38473/ws'),
        sessionId: '11111111-1111-4111-8111-111111111111',
        lastAckSeq: 2,
      );

  @override
  Future<void> clearPendingPairing() async {}

  @override
  Future<void> dispose() async {}

  @override
  Stream<PairingTransportException> get failures => const Stream.empty();

  @override
  Future<void> restoreTrustedSession() async {}

  @override
  Future<BridgeSendResult> sendConfirmedText(String text) async {
    lastSentText = text;
    return const BridgeSendResult(
      issue: BridgeSendIssue.accepted,
      requestId: '22222222-2222-4222-8222-222222222222',
      message: 'accepted',
      attempts: 1,
      retryable: false,
      ackSeq: 4,
    );
  }

  @override
  Future<PairingSubmissionReceipt> submitPairRequest(
    PairingQrPayload payload,
  ) async {
    submittedPayload = payload;
    return PairingSubmissionReceipt(
      pcName: payload.pcName,
      endpoint: Uri.parse(payload.endpoint),
      requestedAt: DateTime.utc(2026, 4, 9, 14),
    );
  }
}

String _validQrPayloadJson() {
  return '''
{
  "v": 1,
  "pc_id": "9f74d4f8-4a27-4d7d-b535-dc9876dd8c37",
  "pc_name": "Desktop Harness",
  "endpoint": "wss://127.0.0.1:38473/ws",
  "tls_spki_sha256": "2KOMwBQhu3CQ6-jHUq132HJIpQHsbcPUfcEYTpfmpzU",
  "pair_token": "pairing-token-voiceinputbridge",
  "expires_at": 1893456000000,
  "cap": ["insert_text"],
  "challenge": "desktop-challenge-value"
}
''';
}
