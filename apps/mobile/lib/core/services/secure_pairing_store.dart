import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mobile/core/protocol/message_models.dart';
import 'package:uuid/uuid.dart';

abstract interface class PairingIdentityStore {
  Future<MobilePairingIdentity> loadOrCreateIdentity();
}

abstract interface class PairingStateStore implements PairingIdentityStore {
  Future<TrustedDesktopBinding?> loadTrustedDesktop();

  Future<void> saveTrustedDesktop(TrustedDesktopBinding binding);

  Future<void> clearTrustedDesktop();
}

class TrustedDesktopBinding {
  const TrustedDesktopBinding({
    required this.pairingId,
    required this.pcId,
    required this.pcName,
    required this.endpoint,
    required this.tlsSpkiSha256,
    required this.pcPubkey,
    required this.maxTextChars,
    required this.lastAckSeq,
  });

  final String pairingId;
  final String pcId;
  final String pcName;
  final String endpoint;
  final String tlsSpkiSha256;
  final String pcPubkey;
  final int maxTextChars;
  final int lastAckSeq;

  TrustedDesktopBinding copyWith({
    String? pairingId,
    String? pcId,
    String? pcName,
    String? endpoint,
    String? tlsSpkiSha256,
    String? pcPubkey,
    int? maxTextChars,
    int? lastAckSeq,
  }) {
    return TrustedDesktopBinding(
      pairingId: pairingId ?? this.pairingId,
      pcId: pcId ?? this.pcId,
      pcName: pcName ?? this.pcName,
      endpoint: endpoint ?? this.endpoint,
      tlsSpkiSha256: tlsSpkiSha256 ?? this.tlsSpkiSha256,
      pcPubkey: pcPubkey ?? this.pcPubkey,
      maxTextChars: maxTextChars ?? this.maxTextChars,
      lastAckSeq: lastAckSeq ?? this.lastAckSeq,
    );
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'pairing_id': pairingId,
      'pc_id': pcId,
      'pc_name': pcName,
      'endpoint': endpoint,
      'tls_spki_sha256': tlsSpkiSha256,
      'pc_pubkey': pcPubkey,
      'max_text_chars': maxTextChars,
      'last_ack_seq': lastAckSeq,
    };
  }

  factory TrustedDesktopBinding.fromJson(Map<String, Object?> json) {
    final pairingId = json['pairing_id'];
    final pcId = json['pc_id'];
    final pcName = json['pc_name'];
    final endpoint = json['endpoint'];
    final tlsSpkiSha256 = json['tls_spki_sha256'];
    final pcPubkey = json['pc_pubkey'];
    final maxTextChars = json['max_text_chars'];
    final lastAckSeq = json['last_ack_seq'];
    if (pairingId is! String ||
        pcId is! String ||
        pcName is! String ||
        endpoint is! String ||
        tlsSpkiSha256 is! String ||
        pcPubkey is! String ||
        maxTextChars is! int ||
        lastAckSeq is! int) {
      throw const FormatException('trusted desktop binding is malformed');
    }

    return TrustedDesktopBinding(
      pairingId: pairingId,
      pcId: pcId,
      pcName: pcName,
      endpoint: endpoint,
      tlsSpkiSha256: tlsSpkiSha256,
      pcPubkey: pcPubkey,
      maxTextChars: maxTextChars,
      lastAckSeq: lastAckSeq,
    );
  }
}

class SecurePairingStore implements PairingStateStore {
  SecurePairingStore({
    FlutterSecureStorage? storage,
    Ed25519? algorithm,
    Uuid? uuid,
    String Function(String deviceId)? deviceNameBuilder,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _algorithm = algorithm ?? Ed25519(),
       _uuid = uuid ?? const Uuid(),
       _deviceNameBuilder = deviceNameBuilder ?? _defaultDeviceNameBuilder;

  static const String _deviceIdKey = 'pairing.device_id';
  static const String _phoneNameKey = 'pairing.phone_name';
  static const String _phonePublicKeyKey = 'pairing.phone_public_key';
  static const String _phonePrivateKeyKey = 'pairing.phone_private_key';
  static const String _trustedDesktopKey = 'pairing.trusted_desktop';

  final FlutterSecureStorage _storage;
  final Ed25519 _algorithm;
  final Uuid _uuid;
  final String Function(String deviceId) _deviceNameBuilder;

  @override
  Future<MobilePairingIdentity> loadOrCreateIdentity() async {
    final deviceId = await _storage.read(key: _deviceIdKey);
    final phoneName = await _storage.read(key: _phoneNameKey);
    final phonePublicKey = await _storage.read(key: _phonePublicKeyKey);

    if (deviceId != null && phoneName != null && phonePublicKey != null) {
      return MobilePairingIdentity(
        deviceId: deviceId,
        phoneName: phoneName,
        phonePublicKey: phonePublicKey,
      );
    }

    final keyPair = await _algorithm.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    final privateKeyBytes = await keyPair.extractPrivateKeyBytes();
    final createdDeviceId = _uuid.v4();
    final createdPhoneName = _deviceNameBuilder(createdDeviceId);
    final createdPhonePublicKey = _toBase64UrlNoPadding(publicKey.bytes);

    await _storage.write(key: _deviceIdKey, value: createdDeviceId);
    await _storage.write(key: _phoneNameKey, value: createdPhoneName);
    await _storage.write(key: _phonePublicKeyKey, value: createdPhonePublicKey);
    await _storage.write(
      key: _phonePrivateKeyKey,
      value: _toBase64UrlNoPadding(privateKeyBytes),
    );

    return MobilePairingIdentity(
      deviceId: createdDeviceId,
      phoneName: createdPhoneName,
      phonePublicKey: createdPhonePublicKey,
    );
  }

  @override
  Future<TrustedDesktopBinding?> loadTrustedDesktop() async {
    final raw = await _storage.read(key: _trustedDesktopKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }

    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException(
        'trusted desktop binding must be a JSON object',
      );
    }

    return TrustedDesktopBinding.fromJson(decoded);
  }

  @override
  Future<void> saveTrustedDesktop(TrustedDesktopBinding binding) {
    return _storage.write(
      key: _trustedDesktopKey,
      value: jsonEncode(binding.toJson()),
    );
  }

  @override
  Future<void> clearTrustedDesktop() {
    return _storage.delete(key: _trustedDesktopKey);
  }

  String _toBase64UrlNoPadding(List<int> bytes) {
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static String _defaultDeviceNameBuilder(String deviceId) {
    final suffix = deviceId.split('-').first.toUpperCase();
    return 'Android-$suffix';
  }
}
