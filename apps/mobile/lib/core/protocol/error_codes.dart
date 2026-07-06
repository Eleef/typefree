enum ProtocolErrorCode {
  authTlsPinMismatch(1001),
  authPairingNotFound(1002),
  authDeviceRevoked(1003),
  authSignatureInvalid(1004),
  authSignatureRequired(1005),
  pairTokenExpired(2001),
  pairTokenInvalid(2002),
  pairUserRejected(2003),
  protocolVersionUnsupported(3001),
  protocolInvalidMessage(3002),
  protocolSeqMismatch(3003),
  protocolTimestampSkew(3004),
  capabilityNotSupported(4001),
  textTooLarge(4002),
  inputInjectionFailed(4003),
  serverInternal(5001);

  const ProtocolErrorCode(this.value);

  final int value;

  String get name => switch (this) {
    ProtocolErrorCode.authTlsPinMismatch => 'ERR_AUTH_TLS_PIN_MISMATCH',
    ProtocolErrorCode.authPairingNotFound => 'ERR_AUTH_PAIRING_NOT_FOUND',
    ProtocolErrorCode.authDeviceRevoked => 'ERR_AUTH_DEVICE_REVOKED',
    ProtocolErrorCode.authSignatureInvalid => 'ERR_AUTH_SIGNATURE_INVALID',
    ProtocolErrorCode.authSignatureRequired => 'ERR_AUTH_SIGNATURE_REQUIRED',
    ProtocolErrorCode.pairTokenExpired => 'ERR_PAIR_TOKEN_EXPIRED',
    ProtocolErrorCode.pairTokenInvalid => 'ERR_PAIR_TOKEN_INVALID',
    ProtocolErrorCode.pairUserRejected => 'ERR_PAIR_USER_REJECTED',
    ProtocolErrorCode.protocolVersionUnsupported =>
      'ERR_PROTOCOL_VERSION_UNSUPPORTED',
    ProtocolErrorCode.protocolInvalidMessage => 'ERR_PROTOCOL_INVALID_MESSAGE',
    ProtocolErrorCode.protocolSeqMismatch => 'ERR_PROTOCOL_SEQ_MISMATCH',
    ProtocolErrorCode.protocolTimestampSkew => 'ERR_PROTOCOL_TIMESTAMP_SKEW',
    ProtocolErrorCode.capabilityNotSupported => 'ERR_CAPABILITY_NOT_SUPPORTED',
    ProtocolErrorCode.textTooLarge => 'ERR_TEXT_TOO_LARGE',
    ProtocolErrorCode.inputInjectionFailed => 'ERR_INPUT_INJECTION_FAILED',
    ProtocolErrorCode.serverInternal => 'ERR_SERVER_INTERNAL',
  };

  static ProtocolErrorCode? tryParse(int value) {
    for (final code in values) {
      if (code.value == value) {
        return code;
      }
    }
    return null;
  }
}
