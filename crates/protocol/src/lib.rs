pub mod envelope;
pub mod error_codes;
pub mod messages;
pub mod validation;

pub use envelope::{CanonicalUuid, MessageMetadata, MessageType};
pub use error_codes::ErrorCode;
pub use messages::{
    AckMessage, AckPayload, Capability, DeliveryMode, DeliveryTarget, ErrorMessage, ErrorPayload,
    HelloAckMessage, HelloAckPayload, HelloMessage, HelloPayload, InsertTextMessage,
    InsertTextPayload, PairAcceptMessage, PairAcceptPayload, PairAcceptPolicy, PairRequestMessage,
    PairRequestPayload, ProtocolMessage, QrPayload,
};
pub use validation::{
    ProtocolError, ValidationError, parse_message_json, parse_message_value, parse_qr_payload_json,
    validate_message, validate_qr_payload,
};

pub const PROTOCOL_SCHEMA_PATH: &str = "schemas/protocol-v1.schema.json";
pub const PROTOCOL_VERSION: u8 = 1;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BootstrapContractStatus {
    FrozenV1,
}

pub fn bootstrap_contract_status() -> BootstrapContractStatus {
    BootstrapContractStatus::FrozenV1
}

#[cfg(test)]
mod tests {
    use super::{BootstrapContractStatus, PROTOCOL_VERSION, bootstrap_contract_status};

    #[test]
    fn reports_frozen_contract_status() {
        assert_eq!(
            bootstrap_contract_status(),
            BootstrapContractStatus::FrozenV1
        );
    }

    #[test]
    fn keeps_protocol_version_pinned_to_v1() {
        assert_eq!(PROTOCOL_VERSION, 1);
    }
}
