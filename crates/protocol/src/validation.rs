use std::collections::BTreeSet;
use std::error::Error;
use std::fmt;

use serde_json::Value;

use crate::PROTOCOL_VERSION;
use crate::envelope::MessageType;
use crate::messages::{
    Capability, HelloAckMessage, HelloMessage, InsertTextMessage, PairAcceptPayload,
    PairRequestPayload, ProtocolMessage, QrPayload,
};

const MAX_TEXT_CHARS: usize = 4000;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ValidationError {
    UnsupportedVersion(u8),
    UnexpectedMessageType {
        expected: MessageType,
        found: MessageType,
    },
    InvalidSignatureEncoding,
    InvalidEncodedField {
        field: &'static str,
    },
    TooShort {
        field: &'static str,
        min: usize,
    },
    TooLong {
        field: &'static str,
        max: usize,
    },
    DuplicateCapability {
        field: &'static str,
    },
    EmptyCapabilitySet {
        field: &'static str,
    },
    InvalidEndpoint,
    ZeroSequence {
        message_type: MessageType,
    },
    ErrorSessionScopeMismatch,
    HelloAckSessionMismatch,
}

impl fmt::Display for ValidationError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::UnsupportedVersion(found) => {
                write!(formatter, "unsupported protocol version: {found}")
            }
            Self::UnexpectedMessageType { expected, found } => {
                write!(
                    formatter,
                    "message type mismatch: expected {}, found {}",
                    expected, found
                )
            }
            Self::InvalidSignatureEncoding => formatter.write_str(
                "sig is reserved and may be empty, but non-empty values must be base64/base64url",
            ),
            Self::InvalidEncodedField { field } => {
                write!(
                    formatter,
                    "field '{field}' must use base64 or base64url characters"
                )
            }
            Self::TooShort { field, min } => {
                write!(
                    formatter,
                    "field '{field}' must be at least {min} characters long"
                )
            }
            Self::TooLong { field, max } => {
                write!(
                    formatter,
                    "field '{field}' must be at most {max} characters long"
                )
            }
            Self::DuplicateCapability { field } => {
                write!(
                    formatter,
                    "field '{field}' contains duplicated capabilities"
                )
            }
            Self::EmptyCapabilitySet { field } => {
                write!(
                    formatter,
                    "field '{field}' must contain at least one capability"
                )
            }
            Self::InvalidEndpoint => formatter.write_str("endpoint must use wss://<host>:38473/ws"),
            Self::ZeroSequence { message_type } => {
                write!(
                    formatter,
                    "message '{}' must use a sequence number greater than zero",
                    message_type
                )
            }
            Self::ErrorSessionScopeMismatch => formatter.write_str(
                "error messages must provide both session_id and seq together or omit both",
            ),
            Self::HelloAckSessionMismatch => {
                formatter.write_str("hello_ack payload.session_id must match envelope session_id")
            }
        }
    }
}

impl Error for ValidationError {}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtocolError {
    InvalidJson(String),
    MissingTypeField,
    UnknownMessageType(String),
    Validation(ValidationError),
}

impl fmt::Display for ProtocolError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidJson(error) => write!(formatter, "invalid protocol json: {error}"),
            Self::MissingTypeField => {
                formatter.write_str("protocol message is missing the 'type' field")
            }
            Self::UnknownMessageType(message_type) => {
                write!(formatter, "unknown protocol message type: {message_type}")
            }
            Self::Validation(error) => error.fmt(formatter),
        }
    }
}

impl Error for ProtocolError {}

impl From<ValidationError> for ProtocolError {
    fn from(value: ValidationError) -> Self {
        Self::Validation(value)
    }
}

pub fn parse_message_json(input: &str) -> Result<ProtocolMessage, ProtocolError> {
    let value = serde_json::from_str::<Value>(input)
        .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?;
    parse_message_value(value)
}

pub fn parse_message_value(value: Value) -> Result<ProtocolMessage, ProtocolError> {
    let message_type = value
        .get("type")
        .and_then(Value::as_str)
        .ok_or(ProtocolError::MissingTypeField)?;

    let message = match message_type {
        "pair_request" => ProtocolMessage::PairRequest(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        "pair_accept" => ProtocolMessage::PairAccept(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        "hello" => ProtocolMessage::Hello(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        "hello_ack" => ProtocolMessage::HelloAck(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        "insert_text" => ProtocolMessage::InsertText(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        "ack" => ProtocolMessage::Ack(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        "error" => ProtocolMessage::Error(
            serde_json::from_value(value)
                .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?,
        ),
        other => return Err(ProtocolError::UnknownMessageType(other.to_owned())),
    };

    validate_message(&message)?;
    Ok(message)
}

pub fn parse_qr_payload_json(input: &str) -> Result<QrPayload, ProtocolError> {
    let payload = serde_json::from_str::<QrPayload>(input)
        .map_err(|error| ProtocolError::InvalidJson(error.to_string()))?;
    validate_qr_payload(&payload)?;
    Ok(payload)
}

pub fn validate_message(message: &ProtocolMessage) -> Result<(), ValidationError> {
    match message {
        ProtocolMessage::PairRequest(message) => {
            validate_version(message.v)?;
            validate_kind(message.kind, MessageType::PairRequest)?;
            validate_reserved_sig(&message.sig)?;
            validate_pair_request_payload(&message.payload)?;
        }
        ProtocolMessage::PairAccept(message) => {
            validate_version(message.v)?;
            validate_kind(message.kind, MessageType::PairAccept)?;
            validate_reserved_sig(&message.sig)?;
            validate_pair_accept_payload(&message.payload)?;
        }
        ProtocolMessage::Hello(message) => {
            validate_version(message.v)?;
            validate_kind(message.kind, MessageType::Hello)?;
            validate_reserved_sig(&message.sig)?;
            validate_session_scope(message.kind, message.seq)?;
            validate_hello(message)?;
        }
        ProtocolMessage::HelloAck(message) => {
            validate_hello_ack(message)?;
        }
        ProtocolMessage::InsertText(message) => {
            validate_insert_text(message)?;
        }
        ProtocolMessage::Ack(message) => {
            validate_version(message.v)?;
            validate_kind(message.kind, MessageType::Ack)?;
            validate_reserved_sig(&message.sig)?;
            validate_session_scope(message.kind, message.seq)?;
            if message.payload.ack_seq == 0 {
                return Err(ValidationError::ZeroSequence {
                    message_type: MessageType::Ack,
                });
            }
        }
        ProtocolMessage::Error(message) => {
            validate_version(message.v)?;
            validate_kind(message.kind, MessageType::Error)?;
            validate_reserved_sig(&message.sig)?;
            if message.session_id.is_some() ^ message.seq.is_some() {
                return Err(ValidationError::ErrorSessionScopeMismatch);
            }
            if let Some(sequence) = message.seq {
                validate_session_scope(message.kind, sequence)?;
            }
            validate_length("message", &message.payload.message, 1, 256)?;
        }
    }

    Ok(())
}

pub fn validate_qr_payload(payload: &QrPayload) -> Result<(), ValidationError> {
    validate_version(payload.v)?;
    validate_length("pc_name", &payload.pc_name, 1, 64)?;
    validate_length("pair_token", &payload.pair_token, 16, 256)?;
    validate_length("challenge", &payload.challenge, 8, 128)?;
    validate_encoded_field("tls_spki_sha256", &payload.tls_spki_sha256)?;
    validate_capabilities("cap", &payload.cap)?;
    if !is_valid_ws_endpoint(&payload.endpoint) {
        return Err(ValidationError::InvalidEndpoint);
    }

    Ok(())
}

fn validate_pair_request_payload(payload: &PairRequestPayload) -> Result<(), ValidationError> {
    validate_length("pair_token", &payload.pair_token, 16, 256)?;
    validate_length("challenge", &payload.challenge, 8, 128)?;
    validate_encoded_field("phone_pubkey", &payload.phone_pubkey)?;
    validate_length("phone_name", &payload.phone_name, 1, 64)?;
    validate_length("app_version", &payload.app_version, 1, 32)?;
    Ok(())
}

fn validate_pair_accept_payload(payload: &PairAcceptPayload) -> Result<(), ValidationError> {
    validate_encoded_field("pc_pubkey", &payload.pc_pubkey)?;
    if payload.policy.max_text_chars == 0 || payload.policy.max_text_chars as usize > MAX_TEXT_CHARS
    {
        return Err(ValidationError::TooLong {
            field: "policy.max_text_chars",
            max: MAX_TEXT_CHARS,
        });
    }

    Ok(())
}

fn validate_hello_ack(message: &HelloAckMessage) -> Result<(), ValidationError> {
    validate_version(message.v)?;
    validate_kind(message.kind, MessageType::HelloAck)?;
    validate_reserved_sig(&message.sig)?;
    validate_session_scope(message.kind, message.seq)?;
    validate_capabilities("server_caps", &message.payload.server_caps)?;
    if message.session_id != message.payload.session_id {
        return Err(ValidationError::HelloAckSessionMismatch);
    }

    Ok(())
}

fn validate_hello(message: &HelloMessage) -> Result<(), ValidationError> {
    validate_capabilities("client_caps", &message.payload.client_caps)?;
    validate_capability_labels(
        "required_server_caps",
        &message.payload.required_server_caps,
        false,
    )?;
    Ok(())
}

fn validate_insert_text(message: &InsertTextMessage) -> Result<(), ValidationError> {
    validate_version(message.v)?;
    validate_kind(message.kind, MessageType::InsertText)?;
    validate_reserved_sig(&message.sig)?;
    validate_session_scope(message.kind, message.seq)?;
    validate_length("text", &message.payload.text, 1, MAX_TEXT_CHARS)?;
    Ok(())
}

fn validate_version(version: u8) -> Result<(), ValidationError> {
    if version == PROTOCOL_VERSION {
        Ok(())
    } else {
        Err(ValidationError::UnsupportedVersion(version))
    }
}

fn validate_kind(found: MessageType, expected: MessageType) -> Result<(), ValidationError> {
    if found == expected {
        Ok(())
    } else {
        Err(ValidationError::UnexpectedMessageType { expected, found })
    }
}

fn validate_reserved_sig(sig: &str) -> Result<(), ValidationError> {
    if sig.is_empty() {
        return Ok(());
    }

    if is_base64ish(sig) {
        Ok(())
    } else {
        Err(ValidationError::InvalidSignatureEncoding)
    }
}

fn validate_encoded_field(field: &'static str, value: &str) -> Result<(), ValidationError> {
    if is_base64ish(value) {
        Ok(())
    } else {
        Err(ValidationError::InvalidEncodedField { field })
    }
}

fn validate_length(
    field: &'static str,
    value: &str,
    min: usize,
    max: usize,
) -> Result<(), ValidationError> {
    let character_count = value.chars().count();
    if character_count < min {
        return Err(ValidationError::TooShort { field, min });
    }

    if character_count > max {
        return Err(ValidationError::TooLong { field, max });
    }

    Ok(())
}

fn validate_capabilities(
    field: &'static str,
    capabilities: &[Capability],
) -> Result<(), ValidationError> {
    validate_capability_collection(field, capabilities, true)
}

fn validate_capability_labels(
    field: &'static str,
    capabilities: &[String],
    require_non_empty: bool,
) -> Result<(), ValidationError> {
    validate_capability_collection(field, capabilities, require_non_empty)
}

fn validate_capability_collection<T>(
    field: &'static str,
    capabilities: &[T],
    require_non_empty: bool,
) -> Result<(), ValidationError>
where
    T: AsRef<str> + Ord,
{
    if require_non_empty && capabilities.is_empty() {
        return Err(ValidationError::EmptyCapabilitySet { field });
    }

    let mut unique = BTreeSet::new();
    for capability in capabilities {
        let capability = capability.as_ref();
        validate_length(field, capability, 1, 32)?;
        if !unique.insert(capability) {
            return Err(ValidationError::DuplicateCapability { field });
        }
    }

    Ok(())
}

fn validate_session_scope(message_type: MessageType, sequence: u64) -> Result<(), ValidationError> {
    if sequence == 0 {
        Err(ValidationError::ZeroSequence { message_type })
    } else {
        Ok(())
    }
}

fn is_valid_ws_endpoint(endpoint: &str) -> bool {
    let Some(stripped) = endpoint.strip_prefix("wss://") else {
        return false;
    };
    let Some(authority) = stripped.strip_suffix("/ws") else {
        return false;
    };

    !authority.is_empty()
        && authority.ends_with(":38473")
        && !authority.contains('/')
        && !authority.contains('?')
        && !authority.contains('#')
}

fn is_base64ish(value: &str) -> bool {
    if value.is_empty() {
        return false;
    }

    let mut seen_padding = false;
    let mut saw_data = false;
    let mut padding_count = 0;
    for character in value.chars() {
        match character {
            'A'..='Z' | 'a'..='z' | '0'..='9' | '+' | '/' | '-' | '_' if !seen_padding => {
                saw_data = true;
            }
            '=' if saw_data => {
                seen_padding = true;
                padding_count += 1;
                if padding_count > 2 {
                    return false;
                }
            }
            _ => return false,
        }
    }

    saw_data
}

#[cfg(test)]
mod tests {
    use crate::envelope::CanonicalUuid;
    use crate::error_codes::ErrorCode;
    use crate::messages::{
        DeliveryMode, DeliveryTarget, ErrorMessage, ErrorPayload, InsertTextPayload,
        PairAcceptPayload, PairAcceptPolicy, QrPayload,
    };
    use crate::{InsertTextMessage, ProtocolMessage};

    use super::{
        ProtocolError, ValidationError, parse_message_json, validate_message, validate_qr_payload,
    };

    #[test]
    fn rejects_duplicate_capabilities_in_qr_payload() {
        let payload = QrPayload {
            v: 1,
            pc_id: CanonicalUuid::parse_str("44444444-4444-4444-8444-444444444444").unwrap(),
            pc_name: "Desk".to_owned(),
            endpoint: "wss://192.168.1.20:38473/ws".to_owned(),
            tls_spki_sha256: "c3BraV9zaGEyNTY".to_owned(),
            pair_token: "0123456789abcdef".repeat(2),
            expires_at: 1_710_000_060_000,
            cap: vec![crate::Capability::InsertText, crate::Capability::InsertText],
            challenge: "challenge-123".to_owned(),
        };

        let error = validate_qr_payload(&payload).unwrap_err();
        assert_eq!(error, ValidationError::DuplicateCapability { field: "cap" });
    }

    #[test]
    fn rejects_seq_zero_during_message_parse() {
        let input = r#"{
          "v": 1,
          "type": "insert_text",
          "id": "66666666-6666-4666-8666-666666666666",
          "ts": 1710000002000,
          "session_id": "22222222-2222-4222-8222-222222222222",
          "seq": 0,
          "device_id": "11111111-1111-4111-8111-111111111111",
          "payload": {
            "text": "hello",
            "mode": "commit",
            "target": "focused"
          },
          "sig": ""
        }"#;

        let error = parse_message_json(input).unwrap_err();
        assert!(matches!(
            error,
            ProtocolError::Validation(ValidationError::ZeroSequence {
                message_type: crate::MessageType::InsertText
            })
        ));
    }

    #[test]
    fn accepts_future_required_server_caps_for_core_negotiation() {
        let input = r#"{
          "v": 1,
          "type": "hello",
          "id": "66666666-6666-4666-8666-666666666666",
          "ts": 1710000002000,
          "session_id": "22222222-2222-4222-8222-222222222222",
          "seq": 1,
          "device_id": "11111111-1111-4111-8111-111111111111",
          "payload": {
            "pairing_id": "33333333-3333-4333-8333-333333333333",
            "client_caps": ["insert_text"],
            "required_server_caps": ["clipboard_only"],
            "last_ack_seq": 0
          },
          "sig": ""
        }"#;

        let message = parse_message_json(input).unwrap();
        let ProtocolMessage::Hello(message) = message else {
            panic!("expected hello");
        };
        assert_eq!(
            message.payload.required_server_caps,
            vec!["clipboard_only".to_owned()]
        );
    }

    #[test]
    fn rejects_duplicate_required_server_caps_during_message_parse() {
        let input = r#"{
          "v": 1,
          "type": "hello",
          "id": "66666666-6666-4666-8666-666666666666",
          "ts": 1710000002000,
          "session_id": "22222222-2222-4222-8222-222222222222",
          "seq": 1,
          "device_id": "11111111-1111-4111-8111-111111111111",
          "payload": {
            "pairing_id": "33333333-3333-4333-8333-333333333333",
            "client_caps": ["insert_text"],
            "required_server_caps": ["insert_text", "insert_text"],
            "last_ack_seq": 0
          },
          "sig": ""
        }"#;

        let error = parse_message_json(input).unwrap_err();
        assert!(matches!(
            error,
            ProtocolError::Validation(ValidationError::DuplicateCapability {
                field: "required_server_caps"
            })
        ));
    }

    #[test]
    fn rejects_partial_error_session_scope() {
        let message = ProtocolMessage::Error(ErrorMessage {
            v: 1,
            kind: crate::MessageType::Error,
            id: CanonicalUuid::parse_str("88888888-8888-4888-8888-888888888888").unwrap(),
            ts: 1_710_000_003_000,
            session_id: Some(
                CanonicalUuid::parse_str("22222222-2222-4222-8222-222222222222").unwrap(),
            ),
            seq: None,
            device_id: CanonicalUuid::parse_str("44444444-4444-4444-8444-444444444444").unwrap(),
            payload: ErrorPayload {
                code: ErrorCode::ProtocolSeqMismatch,
                message: "Sequence mismatch".to_owned(),
                retryable: true,
            },
            sig: String::new(),
        });

        let error = validate_message(&message).unwrap_err();
        assert_eq!(error, ValidationError::ErrorSessionScopeMismatch);
    }

    #[test]
    fn accepts_valid_insert_text_message() {
        let message = ProtocolMessage::InsertText(InsertTextMessage {
            v: 1,
            kind: crate::MessageType::InsertText,
            id: CanonicalUuid::parse_str("66666666-6666-4666-8666-666666666666").unwrap(),
            ts: 1_710_000_002_000,
            session_id: CanonicalUuid::parse_str("22222222-2222-4222-8222-222222222222").unwrap(),
            seq: 2,
            device_id: CanonicalUuid::parse_str("11111111-1111-4111-8111-111111111111").unwrap(),
            payload: InsertTextPayload {
                text: "Hello".to_owned(),
                mode: DeliveryMode::Commit,
                target: DeliveryTarget::Focused,
            },
            sig: String::new(),
        });

        validate_message(&message).unwrap();
    }

    #[test]
    fn pair_accept_policy_rejects_too_large_limit() {
        let payload = PairAcceptPayload {
            pairing_id: CanonicalUuid::parse_str("33333333-3333-4333-8333-333333333333").unwrap(),
            pc_pubkey: "cGNfcHVia2V5".to_owned(),
            server_time: 1_710_000_001_000,
            policy: PairAcceptPolicy {
                max_text_chars: 4_001,
            },
        };

        let error = super::validate_pair_accept_payload(&payload).unwrap_err();
        assert_eq!(
            error,
            ValidationError::TooLong {
                field: "policy.max_text_chars",
                max: 4000,
            }
        );
    }

    #[test]
    fn rejects_encoded_fields_that_do_not_match_schema_padding_rules() {
        let payload = QrPayload {
            v: 1,
            pc_id: CanonicalUuid::parse_str("44444444-4444-4444-8444-444444444444").unwrap(),
            pc_name: "Desk".to_owned(),
            endpoint: "wss://192.168.1.20:38473/ws".to_owned(),
            tls_spki_sha256: "abc===".to_owned(),
            pair_token: "0123456789abcdef".repeat(2),
            expires_at: 1_710_000_060_000,
            cap: vec![crate::Capability::InsertText],
            challenge: "challenge-123".to_owned(),
        };

        let error = validate_qr_payload(&payload).unwrap_err();
        assert_eq!(
            error,
            ValidationError::InvalidEncodedField {
                field: "tls_spki_sha256",
            }
        );
    }

    #[test]
    fn rejects_reserved_sig_without_base64_payload() {
        let input = r#"{
          "v": 1,
          "type": "pair_request",
          "id": "55555555-5555-4555-8555-555555555555",
          "ts": 1710000000000,
          "device_id": "11111111-1111-4111-8111-111111111111",
          "payload": {
            "pair_token": "0123456789abcdef0123456789abcdef",
            "challenge": "challenge-123",
            "phone_pubkey": "cGhvbmVfcHVia2V5",
            "phone_name": "Pixel 8",
            "app_version": "0.1.0"
          },
          "sig": "="
        }"#;

        let error = parse_message_json(input).unwrap_err();
        assert!(matches!(
            error,
            ProtocolError::Validation(ValidationError::InvalidSignatureEncoding)
        ));
    }
}
