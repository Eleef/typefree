use std::fmt;

use serde::de::Error as _;
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct CanonicalUuid(Uuid);

impl CanonicalUuid {
    pub fn parse_str(input: &str) -> Result<Self, String> {
        if input.is_empty() {
            return Err("uuid value cannot be empty".to_owned());
        }

        if input
            .chars()
            .any(|character| character.is_ascii_uppercase())
        {
            return Err("uuid must use canonical lowercase format".to_owned());
        }

        let parsed =
            Uuid::parse_str(input).map_err(|error| format!("invalid uuid value: {error}"))?;
        let canonical = parsed.to_string();
        if canonical != input {
            return Err("uuid must use canonical lowercase hyphenated format".to_owned());
        }

        Ok(Self(parsed))
    }

    pub const fn into_inner(self) -> Uuid {
        self.0
    }
}

impl fmt::Display for CanonicalUuid {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.0.to_string())
    }
}

impl Serialize for CanonicalUuid {
    fn serialize<S>(&self, serializer: S) -> Result<S::Ok, S::Error>
    where
        S: Serializer,
    {
        serializer.serialize_str(&self.0.to_string())
    }
}

impl<'de> Deserialize<'de> for CanonicalUuid {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        let raw = String::deserialize(deserializer)?;
        Self::parse_str(&raw).map_err(D::Error::custom)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MessageType {
    PairRequest,
    PairAccept,
    Hello,
    HelloAck,
    InsertText,
    Ack,
    Error,
}

impl MessageType {
    pub const ALL: [Self; 7] = [
        Self::PairRequest,
        Self::PairAccept,
        Self::Hello,
        Self::HelloAck,
        Self::InsertText,
        Self::Ack,
        Self::Error,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::PairRequest => "pair_request",
            Self::PairAccept => "pair_accept",
            Self::Hello => "hello",
            Self::HelloAck => "hello_ack",
            Self::InsertText => "insert_text",
            Self::Ack => "ack",
            Self::Error => "error",
        }
    }
}

impl fmt::Display for MessageType {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(self.as_str())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MessageMetadata {
    pub kind: MessageType,
    pub id: CanonicalUuid,
    pub ts: u64,
    pub device_id: CanonicalUuid,
    pub session_id: Option<CanonicalUuid>,
    pub seq: Option<u64>,
}

#[cfg(test)]
mod tests {
    use super::CanonicalUuid;

    #[test]
    fn rejects_uppercase_uuid_strings() {
        let result = CanonicalUuid::parse_str("AAAAAAAA-1111-4111-8111-111111111111");
        assert!(result.is_err());
    }
}
