import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/diagnostics/redaction.dart';

void main() {
  test('removes forbidden raw values and keeps safe metadata', () {
    final redacted = redactDiagnosticFields(<String, Object?>{
      'event_name': 'speech.failed',
      'error_code': 'permission_denied',
      'text': 'hello world',
      'pair_token': 'secret-pair-token',
      'private_key_pem': '-----BEGIN PRIVATE KEY-----abc',
      'raw_audio': <int>[1, 2, 3],
    }, fingerprintSalt: 'install-salt'.codeUnits);

    expect(redacted['event_name'], 'speech.failed');
    expect(redacted['error_code'], 'permission_denied');
    expect(redacted.containsKey('text'), isFalse);
    expect(redacted.containsKey('pair_token'), isFalse);
    expect(redacted.containsKey('private_key_pem'), isFalse);
    expect(redacted.containsKey('raw_audio'), isFalse);
    expect(
      redacted['text_meta'],
      containsPair('kind', DiagnosticRedactionKind.text.wireValue),
    );
    expect(
      redacted['pair_token_meta'],
      containsPair('kind', DiagnosticRedactionKind.token.wireValue),
    );
    expect(
      redacted['private_key_pem_meta'],
      containsPair('kind', DiagnosticRedactionKind.privateKey.wireValue),
    );
    expect(
      redacted['raw_audio_meta'],
      containsPair('kind', DiagnosticRedactionKind.rawAudio.wireValue),
    );
    expect((redacted['text_meta'] as Map<String, Object?>)['char_count'], 11);
    expect(
      (redacted['raw_audio_meta'] as Map<String, Object?>)['item_count'],
      3,
    );
    expect(
      (redacted['text_meta'] as Map<String, Object?>)['salted_sha256'],
      isA<String>(),
    );
  });

  test('redacts nested maps recursively', () {
    final redacted = redactDiagnosticFields(<String, Object?>{
      'event_name': 'speech.failed',
      'payload': <String, Object?>{
        'final_text': 'never keep this',
        'session_id': '123',
        'pair_token': 'secret',
      },
    });

    final payload = redacted['payload'] as Map<String, Object?>;

    expect(payload['session_id'], '123');
    expect(payload.containsKey('final_text'), isFalse);
    expect(payload.containsKey('pair_token'), isFalse);
    expect(
      payload['final_text_meta'],
      containsPair('kind', DiagnosticRedactionKind.text.wireValue),
    );
    expect(
      payload['pair_token_meta'],
      containsPair('kind', DiagnosticRedactionKind.token.wireValue),
    );
  });
}
