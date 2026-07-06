use base64::Engine as _;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use sha2::{Digest, Sha256};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticRedactionKind {
    Text,
    Token,
    PrivateKey,
    RawAudio,
}

impl DiagnosticRedactionKind {
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Text => "text",
            Self::Token => "token",
            Self::PrivateKey => "private_key",
            Self::RawAudio => "raw_audio",
        }
    }
}

#[must_use]
pub fn redact_diagnostic_fields(
    record: &Map<String, Value>,
    fingerprint_salt: Option<&[u8]>,
) -> Map<String, Value> {
    let mut redacted = Map::with_capacity(record.len());
    for (key, value) in record {
        if let Some(kind) = redaction_kind_for_key(key) {
            redacted.insert(
                format!("{key}_meta"),
                build_redaction_metadata(kind, value, fingerprint_salt),
            );
            continue;
        }

        redacted.insert(key.clone(), redact_nested_value(value, fingerprint_salt));
    }
    redacted
}

fn redact_nested_value(value: &Value, fingerprint_salt: Option<&[u8]>) -> Value {
    match value {
        Value::Object(map) => Value::Object(redact_diagnostic_fields(map, fingerprint_salt)),
        Value::Array(items) => Value::Array(
            items
                .iter()
                .map(|item| redact_nested_value(item, fingerprint_salt))
                .collect(),
        ),
        _ => value.clone(),
    }
}

fn redaction_kind_for_key(key: &str) -> Option<DiagnosticRedactionKind> {
    match key {
        "text"
        | "partial_text"
        | "final_text"
        | "candidate_text"
        | "confirmed_candidate_text"
        | "transcript_text"
        | "preview_text" => Some(DiagnosticRedactionKind::Text),
        "pair_token" | "token" | "access_token" | "refresh_token" | "challenge" | "sig" => {
            Some(DiagnosticRedactionKind::Token)
        }
        "private_key" | "private_key_pem" | "private_key_der" => {
            Some(DiagnosticRedactionKind::PrivateKey)
        }
        "raw_audio" | "raw_audio_base64" | "audio_bytes" | "audio_payload" => {
            Some(DiagnosticRedactionKind::RawAudio)
        }
        _ => None,
    }
}

fn build_redaction_metadata(
    kind: DiagnosticRedactionKind,
    value: &Value,
    fingerprint_salt: Option<&[u8]>,
) -> Value {
    match value {
        Value::String(text) => json!({
            "kind": kind.as_str(),
            "original_type": "string",
            "char_count": text.chars().count(),
            "utf8_length": text.len(),
            "salted_sha256": fingerprint_salt.map(|salt| fingerprint_bytes(text.as_bytes(), salt)),
        }),
        Value::Array(items) => json!({
            "kind": kind.as_str(),
            "original_type": "array",
            "item_count": items.len(),
            "salted_sha256": fingerprint_salt.map(|salt| fingerprint_json(value, salt)),
        }),
        Value::Object(object) => json!({
            "kind": kind.as_str(),
            "original_type": "object",
            "field_count": object.len(),
            "salted_sha256": fingerprint_salt.map(|salt| fingerprint_json(value, salt)),
        }),
        Value::Null => json!({
            "kind": kind.as_str(),
            "original_type": "null",
        }),
        Value::Bool(_) => json!({
            "kind": kind.as_str(),
            "original_type": "bool",
            "salted_sha256": fingerprint_salt.map(|salt| fingerprint_json(value, salt)),
        }),
        Value::Number(_) => json!({
            "kind": kind.as_str(),
            "original_type": "number",
            "salted_sha256": fingerprint_salt.map(|salt| fingerprint_json(value, salt)),
        }),
    }
}

fn fingerprint_json(value: &Value, salt: &[u8]) -> String {
    fingerprint_bytes(value.to_string().as_bytes(), salt)
}

fn fingerprint_bytes(bytes: &[u8], salt: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(salt);
    hasher.update(bytes);
    URL_SAFE_NO_PAD.encode(hasher.finalize())
}

#[cfg(test)]
mod tests {
    use serde_json::{Map, Value, json};

    use super::redact_diagnostic_fields;

    #[test]
    fn removes_forbidden_fields_and_keeps_safe_metadata() {
        let mut record = Map::new();
        record.insert(
            "event_name".to_owned(),
            Value::String("speech.failed".to_owned()),
        );
        record.insert(
            "error_code".to_owned(),
            Value::String("permission_denied".to_owned()),
        );
        record.insert("text".to_owned(), Value::String("hello world".to_owned()));
        record.insert(
            "pair_token".to_owned(),
            Value::String("secret-pair-token".to_owned()),
        );
        record.insert(
            "private_key_pem".to_owned(),
            Value::String("-----BEGIN PRIVATE KEY-----abc".to_owned()),
        );
        record.insert(
            "raw_audio".to_owned(),
            Value::Array(vec![json!(1), json!(2), json!(3)]),
        );

        let redacted = redact_diagnostic_fields(&record, Some(b"install-salt"));

        assert_eq!(redacted.get("event_name"), Some(&json!("speech.failed")));
        assert_eq!(
            redacted.get("error_code"),
            Some(&json!("permission_denied"))
        );
        assert!(!redacted.contains_key("text"));
        assert!(!redacted.contains_key("pair_token"));
        assert!(!redacted.contains_key("private_key_pem"));
        assert!(!redacted.contains_key("raw_audio"));
        assert_eq!(redacted["text_meta"]["kind"], "text");
        assert_eq!(redacted["pair_token_meta"]["kind"], "token");
        assert_eq!(redacted["private_key_pem_meta"]["kind"], "private_key");
        assert_eq!(redacted["raw_audio_meta"]["kind"], "raw_audio");
        assert_eq!(redacted["text_meta"]["char_count"], 11);
        assert_eq!(redacted["raw_audio_meta"]["item_count"], 3);
        assert!(redacted["text_meta"]["salted_sha256"].is_string());
    }

    #[test]
    fn redacts_nested_objects_recursively() {
        let record = json!({
            "event_name": "speech.failed",
            "payload": {
                "final_text": "never keep this",
                "session_id": "123",
                "pair_token": "secret"
            }
        });

        let Value::Object(map) = record else {
            panic!("record should be an object");
        };
        let redacted = redact_diagnostic_fields(&map, None);
        let payload = redacted["payload"].as_object().unwrap();

        assert_eq!(payload["session_id"], "123");
        assert!(!payload.contains_key("final_text"));
        assert!(!payload.contains_key("pair_token"));
        assert_eq!(payload["final_text_meta"]["kind"], "text");
        assert_eq!(payload["pair_token_meta"]["kind"], "token");
    }
}
