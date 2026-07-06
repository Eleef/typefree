import 'package:mobile/core/protocol/error_codes.dart';

enum PairingCompatibilityIssue {
  protocolVersionUnsupported,
  capabilityNotSupported,
}

class PairingCompatibilityProjection {
  const PairingCompatibilityProjection({
    required this.issue,
    required this.pairingTitle,
    required this.pairingMessage,
    required this.pairingRecoveryAction,
    required this.bridgeNote,
    required this.bridgeRecoveryAction,
  });

  final PairingCompatibilityIssue issue;
  final String pairingTitle;
  final String pairingMessage;
  final String pairingRecoveryAction;
  final String bridgeNote;
  final String bridgeRecoveryAction;
}

PairingCompatibilityIssue? pairingCompatibilityIssueForProtocolError(
  ProtocolErrorCode? code,
) {
  return switch (code) {
    ProtocolErrorCode.protocolVersionUnsupported =>
      PairingCompatibilityIssue.protocolVersionUnsupported,
    ProtocolErrorCode.capabilityNotSupported =>
      PairingCompatibilityIssue.capabilityNotSupported,
    _ => null,
  };
}

PairingCompatibilityProjection? pairingCompatibilityProjectionForProtocolError(
  ProtocolErrorCode? code,
) {
  return switch (pairingCompatibilityIssueForProtocolError(code)) {
    PairingCompatibilityIssue.protocolVersionUnsupported =>
      const PairingCompatibilityProjection(
        issue: PairingCompatibilityIssue.protocolVersionUnsupported,
        pairingTitle: 'This desktop needs a compatible Typefree build',
        pairingMessage:
            'The secure pairing channel reached the desktop, but the phone and desktop are not on compatible Typefree builds yet.',
        pairingRecoveryAction:
            'Update Typefree on the phone and desktop, then scan a fresh QR code.',
        bridgeNote:
            'The saved trusted desktop could not reopen the secure bridge because the phone and desktop are not on compatible Typefree builds yet.',
        bridgeRecoveryAction:
            'Update Typefree on both devices, then reconnect or pair again.',
      ),
    PairingCompatibilityIssue.capabilityNotSupported =>
      const PairingCompatibilityProjection(
        issue: PairingCompatibilityIssue.capabilityNotSupported,
        pairingTitle: 'This desktop build cannot finish secure pairing yet',
        pairingMessage:
            'The secure pairing channel reached the desktop, but that desktop build does not support the secure bridge feature this phone expects.',
        pairingRecoveryAction:
            'Update the desktop app to a compatible build, then scan a fresh QR code.',
        bridgeNote:
            'The saved trusted desktop reached the desktop, but that build does not support the secure bridge feature this phone expects.',
        bridgeRecoveryAction:
            'Update the desktop app to a compatible build, then reconnect or pair again.',
      ),
    null => null,
  };
}
