enum PairingCapability {
  insertText;

  String get wireValue => switch (this) {
    PairingCapability.insertText => 'insert_text',
  };

  static PairingCapability? tryParse(String value) {
    return switch (value) {
      'insert_text' => PairingCapability.insertText,
      _ => null,
    };
  }
}

enum DeliveryMode {
  commit;

  String get wireValue => switch (this) {
    DeliveryMode.commit => 'commit',
  };
}

enum DeliveryTarget {
  focused;

  String get wireValue => switch (this) {
    DeliveryTarget.focused => 'focused',
  };
}

class PairingQrPayload {
  const PairingQrPayload({
    required this.version,
    required this.pcId,
    required this.pcName,
    required this.endpoint,
    required this.tlsSpkiSha256,
    required this.pairToken,
    required this.expiresAt,
    required this.capabilities,
    required this.challenge,
  });

  final int version;
  final String pcId;
  final String pcName;
  final String endpoint;
  final String tlsSpkiSha256;
  final String pairToken;
  final DateTime expiresAt;
  final List<PairingCapability> capabilities;
  final String challenge;

  bool isExpiredAt(DateTime moment) => !expiresAt.isAfter(moment);
}

class MobilePairingIdentity {
  const MobilePairingIdentity({
    required this.deviceId,
    required this.phoneName,
    required this.phonePublicKey,
  });

  final String deviceId;
  final String phoneName;
  final String phonePublicKey;
}

class PairRequestPayload {
  const PairRequestPayload({
    required this.pairToken,
    required this.challenge,
    required this.phonePubkey,
    required this.phoneName,
    required this.appVersion,
  });

  final String pairToken;
  final String challenge;
  final String phonePubkey;
  final String phoneName;
  final String appVersion;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'pair_token': pairToken,
      'challenge': challenge,
      'phone_pubkey': phonePubkey,
      'phone_name': phoneName,
      'app_version': appVersion,
    };
  }
}

class PairRequestMessage {
  const PairRequestMessage({
    required this.version,
    required this.id,
    required this.timestampMs,
    required this.deviceId,
    required this.payload,
    this.signature = '',
  });

  final int version;
  final String id;
  final int timestampMs;
  final String deviceId;
  final PairRequestPayload payload;
  final String signature;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': 'pair_request',
      'id': id,
      'ts': timestampMs,
      'device_id': deviceId,
      'payload': payload.toJson(),
      'sig': signature,
    };
  }
}

class PairAcceptPolicy {
  const PairAcceptPolicy({required this.maxTextChars});

  final int maxTextChars;
}

class PairAcceptPayload {
  const PairAcceptPayload({
    required this.pairingId,
    required this.pcPubkey,
    required this.serverTimeMs,
    required this.policy,
  });

  final String pairingId;
  final String pcPubkey;
  final int serverTimeMs;
  final PairAcceptPolicy policy;
}

class PairAcceptMessage {
  const PairAcceptMessage({
    required this.id,
    required this.deviceId,
    required this.payload,
  });

  final String id;
  final String deviceId;
  final PairAcceptPayload payload;
}

class HelloPayload {
  const HelloPayload({
    required this.pairingId,
    required this.clientCapabilities,
    this.requiredServerCapabilities = const <String>[],
    required this.lastAckSeq,
  });

  final String pairingId;
  final List<PairingCapability> clientCapabilities;
  final List<String> requiredServerCapabilities;
  final int lastAckSeq;

  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'pairing_id': pairingId,
      'client_caps': clientCapabilities
          .map((capability) => capability.wireValue)
          .toList(growable: false),
      'last_ack_seq': lastAckSeq,
    };
    if (requiredServerCapabilities.isNotEmpty) {
      json['required_server_caps'] = requiredServerCapabilities;
    }
    return json;
  }
}

class HelloMessage {
  const HelloMessage({
    required this.version,
    required this.id,
    required this.timestampMs,
    required this.sessionId,
    required this.seq,
    required this.deviceId,
    required this.payload,
    this.signature = '',
  });

  final int version;
  final String id;
  final int timestampMs;
  final String sessionId;
  final int seq;
  final String deviceId;
  final HelloPayload payload;
  final String signature;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': 'hello',
      'id': id,
      'ts': timestampMs,
      'session_id': sessionId,
      'seq': seq,
      'device_id': deviceId,
      'payload': payload.toJson(),
      'sig': signature,
    };
  }
}

class HelloAckPayload {
  const HelloAckPayload({
    required this.sessionId,
    required this.serverCapabilities,
    required this.seqStart,
  });

  final String sessionId;
  final List<PairingCapability> serverCapabilities;
  final int seqStart;
}

class HelloAckMessage {
  const HelloAckMessage({
    required this.version,
    required this.id,
    required this.deviceId,
    required this.sessionId,
    required this.seq,
    required this.payload,
  });

  final int version;
  final String id;
  final String deviceId;
  final String sessionId;
  final int seq;
  final HelloAckPayload payload;
}

class InsertTextPayload {
  const InsertTextPayload({
    required this.text,
    required this.mode,
    required this.target,
  });

  final String text;
  final DeliveryMode mode;
  final DeliveryTarget target;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'text': text,
      'mode': mode.wireValue,
      'target': target.wireValue,
    };
  }
}

class InsertTextMessage {
  const InsertTextMessage({
    required this.version,
    required this.id,
    required this.timestampMs,
    required this.sessionId,
    required this.seq,
    required this.deviceId,
    required this.payload,
    this.signature = '',
  });

  final int version;
  final String id;
  final int timestampMs;
  final String sessionId;
  final int seq;
  final String deviceId;
  final InsertTextPayload payload;
  final String signature;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'v': version,
      'type': 'insert_text',
      'id': id,
      'ts': timestampMs,
      'session_id': sessionId,
      'seq': seq,
      'device_id': deviceId,
      'payload': payload.toJson(),
      'sig': signature,
    };
  }
}

class AckPayload {
  const AckPayload({required this.ackSeq, required this.ackId});

  final int ackSeq;
  final String ackId;
}

class AckMessage {
  const AckMessage({
    required this.id,
    required this.deviceId,
    required this.sessionId,
    required this.seq,
    required this.payload,
  });

  final String id;
  final String deviceId;
  final String sessionId;
  final int seq;
  final AckPayload payload;
}

class ProtocolErrorPayload {
  const ProtocolErrorPayload({
    required this.code,
    required this.message,
    required this.retryable,
  });

  final int code;
  final String message;
  final bool retryable;
}

class ProtocolErrorMessage {
  const ProtocolErrorMessage({
    required this.id,
    required this.deviceId,
    required this.payload,
    this.sessionId,
    this.seq,
  });

  final String id;
  final String deviceId;
  final String? sessionId;
  final int? seq;
  final ProtocolErrorPayload payload;
}
