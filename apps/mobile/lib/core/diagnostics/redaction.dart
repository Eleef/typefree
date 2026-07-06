import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;

enum DiagnosticRedactionKind {
  text,
  token,
  privateKey,
  rawAudio;

  String get wireValue => switch (this) {
    DiagnosticRedactionKind.text => 'text',
    DiagnosticRedactionKind.token => 'token',
    DiagnosticRedactionKind.privateKey => 'private_key',
    DiagnosticRedactionKind.rawAudio => 'raw_audio',
  };
}

Map<String, Object?> redactDiagnosticFields(
  Map<String, Object?> record, {
  List<int>? fingerprintSalt,
}) {
  final redacted = <String, Object?>{};
  for (final entry in record.entries) {
    final kind = _redactionKindForKey(entry.key);
    if (kind != null) {
      redacted['${entry.key}_meta'] = _buildRedactionMetadata(
        kind,
        entry.value,
        fingerprintSalt,
      );
      continue;
    }

    redacted[entry.key] = _redactNestedValue(
      entry.value,
      fingerprintSalt: fingerprintSalt,
    );
  }
  return redacted;
}

Object? _redactNestedValue(
  Object? value, {
  required List<int>? fingerprintSalt,
}) {
  if (value is Map<Object?, Object?>) {
    return redactDiagnosticFields(
      value.map((key, nested) => MapEntry(key.toString(), nested)),
      fingerprintSalt: fingerprintSalt,
    );
  }
  if (value is List<Object?>) {
    return value
        .map(
          (item) => _redactNestedValue(item, fingerprintSalt: fingerprintSalt),
        )
        .toList(growable: false);
  }
  return value;
}

DiagnosticRedactionKind? _redactionKindForKey(String key) {
  return switch (key) {
    'text' ||
    'partial_text' ||
    'final_text' ||
    'candidate_text' ||
    'confirmed_candidate_text' ||
    'transcript_text' ||
    'preview_text' => DiagnosticRedactionKind.text,
    'pair_token' ||
    'token' ||
    'access_token' ||
    'refresh_token' ||
    'challenge' ||
    'sig' => DiagnosticRedactionKind.token,
    'private_key' ||
    'private_key_pem' ||
    'private_key_der' => DiagnosticRedactionKind.privateKey,
    'raw_audio' ||
    'raw_audio_base64' ||
    'audio_bytes' ||
    'audio_payload' => DiagnosticRedactionKind.rawAudio,
    _ => null,
  };
}

Map<String, Object?> _buildRedactionMetadata(
  DiagnosticRedactionKind kind,
  Object? value,
  List<int>? fingerprintSalt,
) {
  if (value is String) {
    return <String, Object?>{
      'kind': kind.wireValue,
      'original_type': 'string',
      'char_count': value.runes.length,
      'utf8_length': utf8.encode(value).length,
      'salted_sha256': _fingerprintString(value, fingerprintSalt),
    };
  }
  if (value is List<Object?>) {
    return <String, Object?>{
      'kind': kind.wireValue,
      'original_type': 'array',
      'item_count': value.length,
      'salted_sha256': _fingerprintObject(value, fingerprintSalt),
    };
  }
  if (value is Map<Object?, Object?>) {
    return <String, Object?>{
      'kind': kind.wireValue,
      'original_type': 'object',
      'field_count': value.length,
      'salted_sha256': _fingerprintObject(value, fingerprintSalt),
    };
  }
  if (value == null) {
    return <String, Object?>{'kind': kind.wireValue, 'original_type': 'null'};
  }
  return <String, Object?>{
    'kind': kind.wireValue,
    'original_type': value.runtimeType.toString(),
    'salted_sha256': _fingerprintObject(value, fingerprintSalt),
  };
}

String? _fingerprintString(String value, List<int>? fingerprintSalt) {
  if (fingerprintSalt == null) {
    return null;
  }
  final digest = crypto.sha256.convert(<int>[
    ...fingerprintSalt,
    ...utf8.encode(value),
  ]);
  return base64UrlEncode(digest.bytes).replaceAll('=', '');
}

String? _fingerprintObject(Object value, List<int>? fingerprintSalt) {
  if (fingerprintSalt == null) {
    return null;
  }
  final digest = crypto.sha256.convert(<int>[
    ...fingerprintSalt,
    ...utf8.encode(jsonEncode(value)),
  ]);
  return base64UrlEncode(digest.bytes).replaceAll('=', '');
}
