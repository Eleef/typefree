use serde::{Deserialize, Serialize};

use crate::envelope::{CanonicalUuid, MessageMetadata, MessageType};
use crate::error_codes::ErrorCode;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Capability {
    InsertText,
}

impl Capability {
    pub const ALL: [Self; 1] = [Self::InsertText];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::InsertText => "insert_text",
        }
    }

    pub fn supports_label(label: &str) -> bool {
        Self::ALL
            .iter()
            .any(|capability| capability.as_str() == label)
    }
}

impl AsRef<str> for Capability {
    fn as_ref(&self) -> &str {
        self.as_str()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeliveryMode {
    Commit,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeliveryTarget {
    Focused,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct QrPayload {
    pub v: u8,
    pub pc_id: CanonicalUuid,
    pub pc_name: String,
    pub endpoint: String,
    pub tls_spki_sha256: String,
    pub pair_token: String,
    pub expires_at: u64,
    pub cap: Vec<Capability>,
    pub challenge: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PairRequestPayload {
    pub pair_token: String,
    pub challenge: String,
    pub phone_pubkey: String,
    pub phone_name: String,
    pub app_version: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PairAcceptPolicy {
    pub max_text_chars: u16,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PairAcceptPayload {
    pub pairing_id: CanonicalUuid,
    pub pc_pubkey: String,
    pub server_time: u64,
    pub policy: PairAcceptPolicy,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HelloPayload {
    pub pairing_id: CanonicalUuid,
    pub client_caps: Vec<Capability>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub required_server_caps: Vec<String>,
    pub last_ack_seq: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HelloAckPayload {
    pub session_id: CanonicalUuid,
    pub server_caps: Vec<Capability>,
    pub seq_start: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct InsertTextPayload {
    pub text: String,
    pub mode: DeliveryMode,
    pub target: DeliveryTarget,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AckPayload {
    pub ack_seq: u64,
    pub ack_id: CanonicalUuid,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ErrorPayload {
    pub code: ErrorCode,
    pub message: String,
    pub retryable: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PairRequestMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub device_id: CanonicalUuid,
    pub payload: PairRequestPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PairAcceptMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub device_id: CanonicalUuid,
    pub payload: PairAcceptPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HelloMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub session_id: CanonicalUuid,
    pub seq: u64,
    pub device_id: CanonicalUuid,
    pub payload: HelloPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HelloAckMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub session_id: CanonicalUuid,
    pub seq: u64,
    pub device_id: CanonicalUuid,
    pub payload: HelloAckPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct InsertTextMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub session_id: CanonicalUuid,
    pub seq: u64,
    pub device_id: CanonicalUuid,
    pub payload: InsertTextPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AckMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub session_id: CanonicalUuid,
    pub seq: u64,
    pub device_id: CanonicalUuid,
    pub payload: AckPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ErrorMessage {
    pub v: u8,
    #[serde(rename = "type")]
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub session_id: Option<CanonicalUuid>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub seq: Option<u64>,
    pub device_id: CanonicalUuid,
    pub payload: ErrorPayload,
    #[serde(default)]
    pub sig: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(untagged)]
pub enum ProtocolMessage {
    PairRequest(PairRequestMessage),
    PairAccept(PairAcceptMessage),
    Hello(HelloMessage),
    HelloAck(HelloAckMessage),
    InsertText(InsertTextMessage),
    Ack(AckMessage),
    Error(ErrorMessage),
}

impl ProtocolMessage {
    pub fn kind(&self) -> MessageType {
        match self {
            Self::PairRequest(_) => MessageType::PairRequest,
            Self::PairAccept(_) => MessageType::PairAccept,
            Self::Hello(_) => MessageType::Hello,
            Self::HelloAck(_) => MessageType::HelloAck,
            Self::InsertText(_) => MessageType::InsertText,
            Self::Ack(_) => MessageType::Ack,
            Self::Error(_) => MessageType::Error,
        }
    }

    pub fn metadata(&self) -> MessageMetadata {
        match self {
            Self::PairRequest(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: None,
                seq: None,
            },
            Self::PairAccept(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: None,
                seq: None,
            },
            Self::Hello(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: Some(message.session_id),
                seq: Some(message.seq),
            },
            Self::HelloAck(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: Some(message.session_id),
                seq: Some(message.seq),
            },
            Self::InsertText(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: Some(message.session_id),
                seq: Some(message.seq),
            },
            Self::Ack(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: Some(message.session_id),
                seq: Some(message.seq),
            },
            Self::Error(message) => MessageMetadata {
                kind: self.kind(),
                id: message.id,
                ts: message.ts,
                device_id: message.device_id,
                session_id: message.session_id,
                seq: message.seq,
            },
        }
    }
}
