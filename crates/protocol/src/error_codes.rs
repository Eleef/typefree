use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(try_from = "u16", into = "u16")]
#[repr(u16)]
pub enum ErrorCode {
    AuthTlsPinMismatch = 1001,
    AuthPairingNotFound = 1002,
    AuthDeviceRevoked = 1003,
    AuthSignatureInvalid = 1004,
    AuthSignatureRequired = 1005,
    PairTokenExpired = 2001,
    PairTokenInvalid = 2002,
    PairUserRejected = 2003,
    ProtocolVersionUnsupported = 3001,
    ProtocolInvalidMessage = 3002,
    ProtocolSeqMismatch = 3003,
    ProtocolTimestampSkew = 3004,
    CapabilityNotSupported = 4001,
    TextTooLarge = 4002,
    InputInjectionFailed = 4003,
    ServerInternal = 5001,
}

impl ErrorCode {
    pub const ALL: [Self; 16] = [
        Self::AuthTlsPinMismatch,
        Self::AuthPairingNotFound,
        Self::AuthDeviceRevoked,
        Self::AuthSignatureInvalid,
        Self::AuthSignatureRequired,
        Self::PairTokenExpired,
        Self::PairTokenInvalid,
        Self::PairUserRejected,
        Self::ProtocolVersionUnsupported,
        Self::ProtocolInvalidMessage,
        Self::ProtocolSeqMismatch,
        Self::ProtocolTimestampSkew,
        Self::CapabilityNotSupported,
        Self::TextTooLarge,
        Self::InputInjectionFailed,
        Self::ServerInternal,
    ];

    pub const fn code(self) -> u16 {
        self as u16
    }

    pub const fn name(self) -> &'static str {
        match self {
            Self::AuthTlsPinMismatch => "ERR_AUTH_TLS_PIN_MISMATCH",
            Self::AuthPairingNotFound => "ERR_AUTH_PAIRING_NOT_FOUND",
            Self::AuthDeviceRevoked => "ERR_AUTH_DEVICE_REVOKED",
            Self::AuthSignatureInvalid => "ERR_AUTH_SIGNATURE_INVALID",
            Self::AuthSignatureRequired => "ERR_AUTH_SIGNATURE_REQUIRED",
            Self::PairTokenExpired => "ERR_PAIR_TOKEN_EXPIRED",
            Self::PairTokenInvalid => "ERR_PAIR_TOKEN_INVALID",
            Self::PairUserRejected => "ERR_PAIR_USER_REJECTED",
            Self::ProtocolVersionUnsupported => "ERR_PROTOCOL_VERSION_UNSUPPORTED",
            Self::ProtocolInvalidMessage => "ERR_PROTOCOL_INVALID_MESSAGE",
            Self::ProtocolSeqMismatch => "ERR_PROTOCOL_SEQ_MISMATCH",
            Self::ProtocolTimestampSkew => "ERR_PROTOCOL_TIMESTAMP_SKEW",
            Self::CapabilityNotSupported => "ERR_CAPABILITY_NOT_SUPPORTED",
            Self::TextTooLarge => "ERR_TEXT_TOO_LARGE",
            Self::InputInjectionFailed => "ERR_INPUT_INJECTION_FAILED",
            Self::ServerInternal => "ERR_SERVER_INTERNAL",
        }
    }
}

impl TryFrom<u16> for ErrorCode {
    type Error = String;

    fn try_from(value: u16) -> Result<Self, Self::Error> {
        match value {
            1001 => Ok(Self::AuthTlsPinMismatch),
            1002 => Ok(Self::AuthPairingNotFound),
            1003 => Ok(Self::AuthDeviceRevoked),
            1004 => Ok(Self::AuthSignatureInvalid),
            1005 => Ok(Self::AuthSignatureRequired),
            2001 => Ok(Self::PairTokenExpired),
            2002 => Ok(Self::PairTokenInvalid),
            2003 => Ok(Self::PairUserRejected),
            3001 => Ok(Self::ProtocolVersionUnsupported),
            3002 => Ok(Self::ProtocolInvalidMessage),
            3003 => Ok(Self::ProtocolSeqMismatch),
            3004 => Ok(Self::ProtocolTimestampSkew),
            4001 => Ok(Self::CapabilityNotSupported),
            4002 => Ok(Self::TextTooLarge),
            4003 => Ok(Self::InputInjectionFailed),
            5001 => Ok(Self::ServerInternal),
            _ => Err(format!("unsupported protocol error code: {value}")),
        }
    }
}

impl From<ErrorCode> for u16 {
    fn from(value: ErrorCode) -> Self {
        value.code()
    }
}

#[cfg(test)]
mod tests {
    use super::ErrorCode;

    #[test]
    fn keeps_seq_mismatch_mapping_stable() {
        assert_eq!(ErrorCode::ProtocolSeqMismatch.code(), 3003);
        assert_eq!(
            ErrorCode::ProtocolSeqMismatch.name(),
            "ERR_PROTOCOL_SEQ_MISMATCH"
        );
    }
}
