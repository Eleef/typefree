use protocol::{
    AckMessage, AckPayload, CanonicalUuid, Capability, ErrorCode, ErrorMessage, ErrorPayload,
    HelloAckMessage, HelloAckPayload, MessageType, PROTOCOL_VERSION, ProtocolMessage,
};
use serde::Serialize;

use super::{PairingError, new_canonical_uuid};

pub(super) const BRIDGE_PROBE_TEXT: &str = "[voiceinputbridge-probe]";
pub(super) const SESSION_TIMESTAMP_SKEW_MS: u64 = 120_000;
const RESPONSE_CACHE_LIMIT: usize = 16;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ConnectionState {
    Unpaired,
    Connecting,
    Connected,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct ConnectionStatusSnapshot {
    pub state: ConnectionState,
    pub note: String,
    pub active_session_id: Option<String>,
    pub active_pairing_id: Option<String>,
    pub active_device_id: Option<String>,
    pub active_phone_name: Option<String>,
    pub last_probe_ack_seq: Option<u64>,
    pub updated_at: Option<u64>,
}

impl ConnectionStatusSnapshot {
    pub(super) fn unpaired(note: String) -> Self {
        Self {
            state: ConnectionState::Unpaired,
            note,
            active_session_id: None,
            active_pairing_id: None,
            active_device_id: None,
            active_phone_name: None,
            last_probe_ack_seq: None,
            updated_at: None,
        }
    }

    pub(super) fn from_active(active: &ActiveSession) -> Self {
        Self {
            state: active.connection_state(),
            note: active.connection_note(),
            active_session_id: Some(active.session_id.to_string()),
            active_pairing_id: Some(active.pairing_id.to_string()),
            active_device_id: Some(active.device_id.to_string()),
            active_phone_name: Some(active.phone_name.clone()),
            last_probe_ack_seq: active.last_probe_ack_seq,
            updated_at: Some(active.last_activity_at),
        }
    }

    pub(super) fn failed(failure: &ConnectionFailure) -> Self {
        Self {
            state: ConnectionState::Failed,
            note: failure.note.clone(),
            active_session_id: None,
            active_pairing_id: failure.pairing_id.map(|value| value.to_string()),
            active_device_id: failure.device_id.map(|value| value.to_string()),
            active_phone_name: failure.phone_name.clone(),
            last_probe_ack_seq: failure.last_probe_ack_seq,
            updated_at: Some(failure.updated_at),
        }
    }
}

#[derive(Debug, Clone)]
pub(super) struct ActiveSession {
    pub pairing_id: CanonicalUuid,
    pub device_id: CanonicalUuid,
    pub phone_name: String,
    pub session_id: CanonicalUuid,
    pub next_client_seq: u64,
    pub next_server_seq: u64,
    pub last_probe_ack_seq: Option<u64>,
    pub last_activity_at: u64,
    pub probe_verified: bool,
    response_cache: Vec<CachedResponse>,
}

impl ActiveSession {
    pub(super) fn new(
        pairing_id: CanonicalUuid,
        device_id: CanonicalUuid,
        phone_name: String,
        session_id: CanonicalUuid,
        now_ms: u64,
    ) -> Self {
        Self {
            pairing_id,
            device_id,
            phone_name,
            session_id,
            next_client_seq: 2,
            next_server_seq: 3,
            last_probe_ack_seq: None,
            last_activity_at: now_ms,
            probe_verified: false,
            response_cache: Vec::new(),
        }
    }

    pub(super) fn cache_response(&mut self, request_id: CanonicalUuid, response_json: String) {
        if let Some(existing) = self
            .response_cache
            .iter_mut()
            .find(|entry| entry.request_id == request_id)
        {
            existing.response_json = response_json;
            return;
        }

        self.response_cache.push(CachedResponse {
            request_id,
            response_json,
        });
        if self.response_cache.len() > RESPONSE_CACHE_LIMIT {
            self.response_cache.remove(0);
        }
    }

    pub(super) fn cached_response(&self, request_id: CanonicalUuid) -> Option<&str> {
        self.response_cache
            .iter()
            .find(|entry| entry.request_id == request_id)
            .map(|entry| entry.response_json.as_str())
    }

    pub(super) fn mark_message_responded(&mut self, now_ms: u64) {
        self.last_activity_at = now_ms;
        self.next_client_seq = self.next_client_seq.saturating_add(2);
        self.next_server_seq = self.next_server_seq.saturating_add(2);
    }

    pub(super) fn mark_probe_acknowledged(&mut self, ack_seq: u64, now_ms: u64) {
        self.last_probe_ack_seq = Some(ack_seq);
        self.probe_verified = true;
        self.mark_message_responded(now_ms);
    }

    pub(super) fn connection_state(&self) -> ConnectionState {
        if self.probe_verified {
            ConnectionState::Connected
        } else {
            ConnectionState::Connecting
        }
    }

    pub(super) fn connection_note(&self) -> String {
        if self.probe_verified {
            format!(
                "{} acknowledged the bridge probe. The reusable session is ready.",
                self.phone_name
            )
        } else {
            format!(
                "{} completed hello. Waiting for the bridge probe to finish.",
                self.phone_name
            )
        }
    }
}

#[derive(Debug, Clone)]
pub(super) struct ConnectionFailure {
    pub pairing_id: Option<CanonicalUuid>,
    pub device_id: Option<CanonicalUuid>,
    pub phone_name: Option<String>,
    pub note: String,
    pub updated_at: u64,
    pub last_probe_ack_seq: Option<u64>,
}

impl ConnectionFailure {
    pub(super) fn for_trusted_device(
        pairing_id: CanonicalUuid,
        device_id: CanonicalUuid,
        phone_name: impl Into<String>,
        note: impl Into<String>,
        updated_at: u64,
    ) -> Self {
        Self {
            pairing_id: Some(pairing_id),
            device_id: Some(device_id),
            phone_name: Some(phone_name.into()),
            note: note.into(),
            updated_at,
            last_probe_ack_seq: None,
        }
    }

    pub(super) fn from_active(
        active: &ActiveSession,
        note: impl Into<String>,
        updated_at: u64,
    ) -> Self {
        Self {
            pairing_id: Some(active.pairing_id),
            device_id: Some(active.device_id),
            phone_name: Some(active.phone_name.clone()),
            note: note.into(),
            updated_at,
            last_probe_ack_seq: active.last_probe_ack_seq,
        }
    }
}

#[derive(Debug)]
pub(super) struct SessionResponse {
    pub response_json: String,
    pub close_after_send: bool,
}

#[derive(Debug, Clone)]
struct CachedResponse {
    request_id: CanonicalUuid,
    response_json: String,
}

pub(super) fn build_hello_ack_message(
    session_id: CanonicalUuid,
    device_id: CanonicalUuid,
    now_ms: u64,
) -> Result<String, PairingError> {
    let message = HelloAckMessage {
        v: PROTOCOL_VERSION,
        kind: MessageType::HelloAck,
        id: new_canonical_uuid()?,
        ts: now_ms,
        session_id,
        seq: 1,
        device_id,
        payload: HelloAckPayload {
            session_id,
            server_caps: Capability::ALL.to_vec(),
            seq_start: 1,
        },
        sig: String::new(),
    };

    serde_json::to_string(&ProtocolMessage::HelloAck(message))
        .map_err(|error| PairingError::InvalidPairingMessage(error.to_string()))
}

pub(super) fn build_ack_message(
    session_id: CanonicalUuid,
    device_id: CanonicalUuid,
    seq: u64,
    ack_seq: u64,
    ack_id: CanonicalUuid,
    now_ms: u64,
) -> Result<String, PairingError> {
    let message = AckMessage {
        v: PROTOCOL_VERSION,
        kind: MessageType::Ack,
        id: new_canonical_uuid()?,
        ts: now_ms,
        session_id,
        seq,
        device_id,
        payload: AckPayload { ack_seq, ack_id },
        sig: String::new(),
    };

    serde_json::to_string(&ProtocolMessage::Ack(message))
        .map_err(|error| PairingError::InvalidPairingMessage(error.to_string()))
}

pub(super) fn build_session_error_message(
    session_id: CanonicalUuid,
    seq: u64,
    device_id: CanonicalUuid,
    code: ErrorCode,
    message: &str,
    retryable: bool,
    now_ms: u64,
) -> Result<String, PairingError> {
    let error_message = ErrorMessage {
        v: PROTOCOL_VERSION,
        kind: MessageType::Error,
        id: new_canonical_uuid()?,
        ts: now_ms,
        session_id: Some(session_id),
        seq: Some(seq),
        device_id,
        payload: ErrorPayload {
            code,
            message: message.to_owned(),
            retryable,
        },
        sig: String::new(),
    };

    serde_json::to_string(&ProtocolMessage::Error(error_message))
        .map_err(|error| PairingError::InvalidPairingMessage(error.to_string()))
}

pub(super) fn timestamp_has_skew(timestamp_ms: u64, now_ms: u64) -> bool {
    timestamp_ms.abs_diff(now_ms) > SESSION_TIMESTAMP_SKEW_MS
}
