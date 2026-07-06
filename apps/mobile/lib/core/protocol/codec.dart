import 'dart:convert';

import 'package:mobile/core/protocol/message_models.dart';
import 'package:mobile/core/services/secure_pairing_store.dart';

class PairingProtocolException implements Exception {
  const PairingProtocolException(this.code, this.details);

  final PairingProtocolIssue code;
  final String details;

  @override
  String toString() => 'PairingProtocolException($code): $details';
}

enum PairingProtocolIssue {
  malformedJson,
  invalidStructure,
  unsupportedVersion,
  invalidPcId,
  invalidPcName,
  invalidEndpoint,
  invalidTlsPin,
  invalidPairToken,
  invalidChallenge,
  emptyCapabilities,
  duplicateCapabilities,
  unsupportedCapability,
  expiredQr,
  invalidMessageId,
  invalidDeviceId,
  invalidPhoneName,
  invalidPhonePublicKey,
  invalidAppVersion,
  invalidPairingId,
  invalidSessionId,
  invalidSequence,
  invalidAckSequence,
  invalidAckId,
}

class PairingProtocolCodec {
  const PairingProtocolCodec();

  static const int protocolVersion = 1;

  static const Set<String> _qrPayloadKeys = <String>{
    'v',
    'pc_id',
    'pc_name',
    'endpoint',
    'tls_spki_sha256',
    'pair_token',
    'expires_at',
    'cap',
    'challenge',
  };

  static final RegExp _canonicalUuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static final RegExp _base64ishPattern = RegExp(r'^[A-Za-z0-9+/_-]+={0,2}$');

  PairingQrPayload parseQrPayload(String rawValue, {DateTime? now}) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawValue);
    } on FormatException catch (error) {
      throw PairingProtocolException(
        PairingProtocolIssue.malformedJson,
        error.message,
      );
    }

    if (decoded is! Map<String, Object?>) {
      throw const PairingProtocolException(
        PairingProtocolIssue.invalidStructure,
        'QR payload must decode into an object.',
      );
    }

    _validateAllowedKeys(decoded, allowedKeys: _qrPayloadKeys);

    final version = _expectInt(decoded, 'v');
    if (version != protocolVersion) {
      throw PairingProtocolException(
        PairingProtocolIssue.unsupportedVersion,
        'QR protocol version $version is not supported.',
      );
    }

    final payload = PairingQrPayload(
      version: version,
      pcId: _expectCanonicalUuid(
        decoded,
        'pc_id',
        PairingProtocolIssue.invalidPcId,
      ),
      pcName: _expectLength(
        decoded,
        'pc_name',
        min: 1,
        max: 64,
        failure: PairingProtocolIssue.invalidPcName,
      ),
      endpoint: _expectEndpoint(decoded),
      tlsSpkiSha256: _expectEncodedString(
        decoded,
        'tls_spki_sha256',
        failure: PairingProtocolIssue.invalidTlsPin,
      ),
      pairToken: _expectLength(
        decoded,
        'pair_token',
        min: 16,
        max: 256,
        failure: PairingProtocolIssue.invalidPairToken,
      ),
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        _expectInt(decoded, 'expires_at'),
        isUtc: true,
      ),
      capabilities: _expectCapabilities(decoded, field: 'cap'),
      challenge: _expectLength(
        decoded,
        'challenge',
        min: 8,
        max: 128,
        failure: PairingProtocolIssue.invalidChallenge,
      ),
    );

    final comparisonTime = now?.toUtc() ?? DateTime.now().toUtc();
    if (payload.isExpiredAt(comparisonTime)) {
      throw const PairingProtocolException(
        PairingProtocolIssue.expiredQr,
        'QR payload has already expired.',
      );
    }

    return payload;
  }

  PairRequestMessage buildPairRequest({
    required MobilePairingIdentity identity,
    required PairingQrPayload qrPayload,
    required String appVersion,
    required String messageId,
    required int timestampMs,
  }) {
    _validateCanonicalUuid(
      messageId,
      PairingProtocolIssue.invalidMessageId,
      'Message id must be a canonical UUID.',
    );
    _validateCanonicalUuid(
      identity.deviceId,
      PairingProtocolIssue.invalidDeviceId,
      'Device id must be a canonical UUID.',
    );
    _validateLength(
      identity.phoneName,
      min: 1,
      max: 64,
      failure: PairingProtocolIssue.invalidPhoneName,
      message: 'Phone name must be between 1 and 64 characters.',
    );
    _validateEncoded(
      identity.phonePublicKey,
      PairingProtocolIssue.invalidPhonePublicKey,
      'Phone public key must be base64url/base64 encoded.',
    );
    _validateLength(
      appVersion,
      min: 1,
      max: 32,
      failure: PairingProtocolIssue.invalidAppVersion,
      message: 'App version must be between 1 and 32 characters.',
    );

    return PairRequestMessage(
      version: qrPayload.version,
      id: messageId,
      timestampMs: timestampMs,
      deviceId: identity.deviceId,
      payload: PairRequestPayload(
        pairToken: qrPayload.pairToken,
        challenge: qrPayload.challenge,
        phonePubkey: identity.phonePublicKey,
        phoneName: identity.phoneName,
        appVersion: appVersion,
      ),
    );
  }

  HelloMessage buildHelloMessage({
    required MobilePairingIdentity identity,
    required TrustedDesktopBinding trustedDesktop,
    required String messageId,
    required String sessionId,
    required int timestampMs,
  }) {
    _validateCanonicalUuid(
      messageId,
      PairingProtocolIssue.invalidMessageId,
      'Hello id must be a canonical UUID.',
    );
    _validateCanonicalUuid(
      sessionId,
      PairingProtocolIssue.invalidSessionId,
      'Hello session_id must be a canonical UUID.',
    );
    _validateCanonicalUuid(
      trustedDesktop.pairingId,
      PairingProtocolIssue.invalidPairingId,
      'pairing_id must be a canonical UUID.',
    );

    return HelloMessage(
      version: protocolVersion,
      id: messageId,
      timestampMs: timestampMs,
      sessionId: sessionId,
      seq: 1,
      deviceId: identity.deviceId,
      payload: HelloPayload(
        pairingId: trustedDesktop.pairingId,
        clientCapabilities: const <PairingCapability>[
          PairingCapability.insertText,
        ],
        requiredServerCapabilities: const <String>[],
        lastAckSeq: trustedDesktop.lastAckSeq,
      ),
    );
  }

  InsertTextMessage buildBridgeProbeMessage({
    required MobilePairingIdentity identity,
    required String sessionId,
    required int sequence,
    required String messageId,
    required int timestampMs,
    required String probeText,
  }) {
    return buildInsertTextMessage(
      identity: identity,
      sessionId: sessionId,
      sequence: sequence,
      messageId: messageId,
      timestampMs: timestampMs,
      text: probeText,
    );
  }

  InsertTextMessage buildInsertTextMessage({
    required MobilePairingIdentity identity,
    required String sessionId,
    required int sequence,
    required String messageId,
    required int timestampMs,
    required String text,
  }) {
    _validateCanonicalUuid(
      messageId,
      PairingProtocolIssue.invalidMessageId,
      'insert_text id must be a canonical UUID.',
    );
    _validateCanonicalUuid(
      sessionId,
      PairingProtocolIssue.invalidSessionId,
      'insert_text session_id must be a canonical UUID.',
    );
    if (sequence <= 0) {
      throw const PairingProtocolException(
        PairingProtocolIssue.invalidSequence,
        'insert_text seq must be greater than zero.',
      );
    }

    return InsertTextMessage(
      version: protocolVersion,
      id: messageId,
      timestampMs: timestampMs,
      sessionId: sessionId,
      seq: sequence,
      deviceId: identity.deviceId,
      payload: InsertTextPayload(
        text: text,
        mode: DeliveryMode.commit,
        target: DeliveryTarget.focused,
      ),
    );
  }

  String encodePairRequest(PairRequestMessage message) {
    return jsonEncode(message.toJson());
  }

  String encodeHello(HelloMessage message) {
    return jsonEncode(message.toJson());
  }

  String encodeInsertText(InsertTextMessage message) {
    return jsonEncode(message.toJson());
  }

  ProtocolErrorMessage? tryParseErrorMessage(String rawValue) {
    final decoded = _tryDecodeMap(rawValue);
    if (decoded == null || decoded['type'] != 'error') {
      return null;
    }

    final payload = decoded['payload'];
    if (payload is! Map<String, Object?>) {
      return null;
    }

    final code = payload['code'];
    final message = payload['message'];
    final retryable = payload['retryable'];
    final id = decoded['id'];
    final deviceId = decoded['device_id'];
    final sessionId = decoded['session_id'];
    final seq = decoded['seq'];

    if (code is! int ||
        message is! String ||
        retryable is! bool ||
        id is! String ||
        deviceId is! String) {
      return null;
    }

    return ProtocolErrorMessage(
      id: id,
      deviceId: deviceId,
      sessionId: sessionId is String ? sessionId : null,
      seq: seq is int ? seq : null,
      payload: ProtocolErrorPayload(
        code: code,
        message: message,
        retryable: retryable,
      ),
    );
  }

  PairAcceptMessage? tryParsePairAcceptMessage(String rawValue) {
    final decoded = _tryDecodeMap(rawValue);
    if (decoded == null || decoded['type'] != 'pair_accept') {
      return null;
    }

    final payload = decoded['payload'];
    final id = decoded['id'];
    final deviceId = decoded['device_id'];
    if (payload is! Map<String, Object?> ||
        id is! String ||
        deviceId is! String) {
      return null;
    }

    final pairingId = payload['pairing_id'];
    final pcPubkey = payload['pc_pubkey'];
    final serverTime = payload['server_time'];
    final policy = payload['policy'];
    if (pairingId is! String ||
        pcPubkey is! String ||
        serverTime is! int ||
        policy is! Map<String, Object?>) {
      return null;
    }

    final maxTextChars = policy['max_text_chars'];
    if (maxTextChars is! int) {
      return null;
    }

    return PairAcceptMessage(
      id: id,
      deviceId: deviceId,
      payload: PairAcceptPayload(
        pairingId: pairingId,
        pcPubkey: pcPubkey,
        serverTimeMs: serverTime,
        policy: PairAcceptPolicy(maxTextChars: maxTextChars),
      ),
    );
  }

  HelloAckMessage? tryParseHelloAckMessage(String rawValue) {
    final decoded = _tryDecodeMap(rawValue);
    if (decoded == null || decoded['type'] != 'hello_ack') {
      return null;
    }

    final version = decoded['v'];
    final payload = decoded['payload'];
    final id = decoded['id'];
    final deviceId = decoded['device_id'];
    final sessionId = decoded['session_id'];
    final seq = decoded['seq'];
    if (version is! int ||
        payload is! Map<String, Object?> ||
        id is! String ||
        deviceId is! String ||
        sessionId is! String ||
        seq is! int) {
      return null;
    }

    final payloadSessionId = payload['session_id'];
    final serverCaps = payload['server_caps'];
    final seqStart = payload['seq_start'];
    if (payloadSessionId is! String ||
        serverCaps is! List ||
        seqStart is! int) {
      return null;
    }

    final parsedCaps = _tryParseCapabilities(serverCaps);
    if (parsedCaps == null) {
      return null;
    }

    return HelloAckMessage(
      version: version,
      id: id,
      deviceId: deviceId,
      sessionId: sessionId,
      seq: seq,
      payload: HelloAckPayload(
        sessionId: payloadSessionId,
        serverCapabilities: parsedCaps,
        seqStart: seqStart,
      ),
    );
  }

  AckMessage? tryParseAckMessage(String rawValue) {
    final decoded = _tryDecodeMap(rawValue);
    if (decoded == null || decoded['type'] != 'ack') {
      return null;
    }

    final payload = decoded['payload'];
    final id = decoded['id'];
    final deviceId = decoded['device_id'];
    final sessionId = decoded['session_id'];
    final seq = decoded['seq'];
    if (payload is! Map<String, Object?> ||
        id is! String ||
        deviceId is! String ||
        sessionId is! String ||
        seq is! int) {
      return null;
    }

    final ackSeq = payload['ack_seq'];
    final ackId = payload['ack_id'];
    if (ackSeq is! int || ackId is! String) {
      return null;
    }

    return AckMessage(
      id: id,
      deviceId: deviceId,
      sessionId: sessionId,
      seq: seq,
      payload: AckPayload(ackSeq: ackSeq, ackId: ackId),
    );
  }

  String _expectEndpoint(Map<String, Object?> decoded) {
    final endpoint = decoded['endpoint'];
    if (endpoint is! String) {
      throw const PairingProtocolException(
        PairingProtocolIssue.invalidEndpoint,
        'QR endpoint must be a string.',
      );
    }

    final uri = Uri.tryParse(endpoint);
    if (uri == null ||
        uri.scheme != 'wss' ||
        uri.host.isEmpty ||
        uri.port != 38473 ||
        uri.path != '/ws' ||
        uri.hasQuery ||
        uri.fragment.isNotEmpty) {
      throw const PairingProtocolException(
        PairingProtocolIssue.invalidEndpoint,
        'QR endpoint must be wss://<host>:38473/ws.',
      );
    }

    return endpoint;
  }

  List<PairingCapability> _expectCapabilities(
    Map<String, Object?> decoded, {
    required String field,
  }) {
    final capabilities = decoded[field];
    if (capabilities is! List) {
      throw const PairingProtocolException(
        PairingProtocolIssue.emptyCapabilities,
        'Capability list must be present.',
      );
    }

    final parsed = _tryParseCapabilities(capabilities);
    if (parsed == null) {
      throw const PairingProtocolException(
        PairingProtocolIssue.unsupportedCapability,
        'Capabilities must contain only supported strings.',
      );
    }
    if (parsed.isEmpty) {
      throw const PairingProtocolException(
        PairingProtocolIssue.emptyCapabilities,
        'Capability list may not be empty.',
      );
    }

    return parsed;
  }

  List<PairingCapability>? _tryParseCapabilities(
    List<dynamic> rawCapabilities,
  ) {
    final parsed = <PairingCapability>[];
    final seen = <PairingCapability>{};
    for (final item in rawCapabilities) {
      if (item is! String) {
        return null;
      }
      final capability = PairingCapability.tryParse(item);
      if (capability == null) {
        return null;
      }
      if (!seen.add(capability)) {
        throw const PairingProtocolException(
          PairingProtocolIssue.duplicateCapabilities,
          'Duplicate capability found in protocol payload.',
        );
      }
      parsed.add(capability);
    }
    return parsed;
  }

  String _expectCanonicalUuid(
    Map<String, Object?> decoded,
    String key,
    PairingProtocolIssue failure,
  ) {
    final value = decoded[key];
    if (value is! String) {
      throw PairingProtocolException(failure, '$key must be a string.');
    }
    _validateCanonicalUuid(
      value,
      failure,
      '$key must be a lowercase canonical UUID.',
    );
    return value;
  }

  String _expectEncodedString(
    Map<String, Object?> decoded,
    String key, {
    required PairingProtocolIssue failure,
  }) {
    final value = decoded[key];
    if (value is! String) {
      throw PairingProtocolException(failure, '$key must be a string.');
    }
    _validateEncoded(value, failure, '$key must be base64url/base64 encoded.');
    return value;
  }

  String _expectLength(
    Map<String, Object?> decoded,
    String key, {
    required int min,
    required int max,
    required PairingProtocolIssue failure,
  }) {
    final value = decoded[key];
    if (value is! String) {
      throw PairingProtocolException(failure, '$key must be a string.');
    }
    _validateLength(
      value,
      min: min,
      max: max,
      failure: failure,
      message: '$key must be between $min and $max characters.',
    );
    return value;
  }

  int _expectInt(Map<String, Object?> decoded, String key) {
    final value = decoded[key];
    if (value is! int) {
      throw PairingProtocolException(
        PairingProtocolIssue.invalidStructure,
        '$key must be an integer.',
      );
    }
    return value;
  }

  void _validateAllowedKeys(
    Map<String, Object?> decoded, {
    required Set<String> allowedKeys,
  }) {
    final unexpectedKeys = decoded.keys
        .where((String key) => !allowedKeys.contains(key))
        .toList();
    if (unexpectedKeys.isNotEmpty) {
      throw PairingProtocolException(
        PairingProtocolIssue.invalidStructure,
        'Unexpected QR keys: ${unexpectedKeys.join(', ')}.',
      );
    }
  }

  void _validateCanonicalUuid(
    String value,
    PairingProtocolIssue failure,
    String message,
  ) {
    if (!_canonicalUuidPattern.hasMatch(value)) {
      throw PairingProtocolException(failure, message);
    }
  }

  void _validateEncoded(
    String value,
    PairingProtocolIssue failure,
    String message,
  ) {
    if (!_base64ishPattern.hasMatch(value)) {
      throw PairingProtocolException(failure, message);
    }
  }

  void _validateLength(
    String value, {
    required int min,
    required int max,
    required PairingProtocolIssue failure,
    required String message,
  }) {
    final length = value.runes.length;
    if (length < min || length > max) {
      throw PairingProtocolException(failure, message);
    }
  }

  Map<String, Object?>? _tryDecodeMap(String rawValue) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawValue);
    } on FormatException {
      return null;
    }

    if (decoded is! Map<String, Object?>) {
      return null;
    }
    return decoded;
  }
}
