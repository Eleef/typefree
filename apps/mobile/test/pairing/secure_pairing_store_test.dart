import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/services/secure_pairing_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('creates a stable mobile identity and reuses it', () async {
    final store = SecurePairingStore();

    final first = await store.loadOrCreateIdentity();
    final second = await store.loadOrCreateIdentity();

    expect(second.deviceId, first.deviceId);
    expect(second.phoneName, first.phoneName);
    expect(second.phonePublicKey, first.phonePublicKey);
    expect(first.phoneName, startsWith('Android-'));
    expect(first.phonePublicKey, isNotEmpty);
  });

  test('persists the trusted desktop binding including last_ack_seq', () async {
    final store = SecurePairingStore();
    const binding = TrustedDesktopBinding(
      pairingId: 'f2d76426-86a8-40f5-b1d2-73e971b6b714',
      pcId: '9f74d4f8-4a27-4d7d-b535-dc9876dd8c37',
      pcName: 'Office Desktop',
      endpoint: 'wss://192.168.1.40:38473/ws',
      tlsSpkiSha256: '2KOMwBQhu3CQ6-jHUq132HJIpQHsbcPUfcEYTpfmpzU',
      pcPubkey: 'cGNfcHVia2V5',
      maxTextChars: 4000,
      lastAckSeq: 3,
    );

    await store.saveTrustedDesktop(binding);
    final restored = await store.loadTrustedDesktop();

    expect(restored?.pairingId, binding.pairingId);
    expect(restored?.pcName, binding.pcName);
    expect(restored?.lastAckSeq, 3);
  });
}
