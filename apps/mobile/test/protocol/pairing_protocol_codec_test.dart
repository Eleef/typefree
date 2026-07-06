import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/protocol/codec.dart';
import 'package:mobile/core/protocol/message_models.dart';

void main() {
  const codec = PairingProtocolCodec();
  final fixedNow = DateTime.utc(2026, 4, 4, 12);

  group('PairingProtocolCodec', () {
    test('parses a valid QR payload', () {
      final payload = codec.parseQrPayload(
        jsonEncode(
          _validQrPayload(expiresAt: fixedNow.add(const Duration(minutes: 5))),
        ),
        now: fixedNow,
      );

      expect(payload.pcId, '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37');
      expect(payload.capabilities, [PairingCapability.insertText]);
      expect(payload.endpoint, 'wss://192.168.1.40:38473/ws');
    });

    test('rejects expired QR payloads', () {
      expect(
        () => codec.parseQrPayload(
          jsonEncode(
            _validQrPayload(
              expiresAt: fixedNow.subtract(const Duration(seconds: 1)),
            ),
          ),
          now: fixedNow,
        ),
        throwsA(
          isA<PairingProtocolException>().having(
            (error) => error.code,
            'code',
            PairingProtocolIssue.expiredQr,
          ),
        ),
      );
    });

    test('rejects QR payloads with unexpected fields', () {
      final payload = _validQrPayload(
        expiresAt: fixedNow.add(const Duration(minutes: 5)),
      )..['extra'] = 'unexpected';

      expect(
        () => codec.parseQrPayload(jsonEncode(payload), now: fixedNow),
        throwsA(
          isA<PairingProtocolException>().having(
            (error) => error.code,
            'code',
            PairingProtocolIssue.invalidStructure,
          ),
        ),
      );
    });

    test('encodes pair requests with required metadata', () {
      final qrPayload = codec.parseQrPayload(
        jsonEncode(
          _validQrPayload(expiresAt: fixedNow.add(const Duration(minutes: 5))),
        ),
        now: fixedNow,
      );

      final message = codec.buildPairRequest(
        identity: const MobilePairingIdentity(
          deviceId: 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1',
          phoneName: 'Android-LAB',
          phonePublicKey: 'dGVzdC1wdWJrZXk',
        ),
        qrPayload: qrPayload,
        appVersion: '0.1.0+1',
        messageId: 'dddf085f-22e5-4260-b28d-538ca8f0bbf3',
        timestampMs: fixedNow.millisecondsSinceEpoch,
      );

      final encoded =
          jsonDecode(codec.encodePairRequest(message)) as Map<String, Object?>;
      final payload = encoded['payload'] as Map<String, Object?>;

      expect(encoded['type'], 'pair_request');
      expect(encoded['device_id'], 'c26fe4a9-c426-4f6f-8d4e-94f55979e7e1');
      expect(payload['pair_token'], 'pairing-token-voiceinputbridge');
      expect(payload['challenge'], 'desktop-challenge-value');
      expect(payload['phone_pubkey'], 'dGVzdC1wdWJrZXk');
      expect(payload['phone_name'], 'Android-LAB');
      expect(payload['app_version'], '0.1.0+1');
    });
  });
}

Map<String, Object?> _validQrPayload({required DateTime expiresAt}) {
  return <String, Object?>{
    'v': 1,
    'pc_id': '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
    'pc_name': 'Office Desktop',
    'endpoint': 'wss://192.168.1.40:38473/ws',
    'tls_spki_sha256': '2KOMwBQhu3CQ6-jHUq132HJIpQHsbcPUfcEYTpfmpzU',
    'pair_token': 'pairing-token-voiceinputbridge',
    'expires_at': expiresAt.millisecondsSinceEpoch,
    'cap': const ['insert_text'],
    'challenge': 'desktop-challenge-value',
  };
}
