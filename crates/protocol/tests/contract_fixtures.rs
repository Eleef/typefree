use std::fs;
use std::path::{Path, PathBuf};

use protocol::{ErrorCode, ProtocolMessage, QrPayload, parse_message_json, parse_qr_payload_json};
use serde_json::Value;

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
}

fn schema_path() -> PathBuf {
    repo_root().join("schemas").join("protocol-v1.schema.json")
}

fn fixture_dir() -> PathBuf {
    repo_root().join("tests").join("fixtures").join("protocol")
}

fn read_json(path: &Path) -> Value {
    serde_json::from_str(&fs::read_to_string(path).expect("fixture should exist"))
        .expect("fixture should be valid json")
}

#[test]
fn schema_error_codes_match_runtime_registry() {
    let schema = read_json(&schema_path());
    let schema_codes = schema["$defs"]["ErrorCode"]["enum"]
        .as_array()
        .expect("schema error code enum should exist")
        .iter()
        .map(|value| value.as_u64().expect("error code should be numeric") as u16)
        .collect::<Vec<_>>();

    let runtime_codes = ErrorCode::ALL
        .iter()
        .copied()
        .map(ErrorCode::code)
        .collect::<Vec<_>>();

    assert_eq!(schema_codes, runtime_codes);
}

#[test]
fn schema_exposes_qr_payload_and_message_refs() {
    let schema = read_json(&schema_path());

    assert!(schema["$defs"]["QrPayload"].is_object());

    let refs = schema["oneOf"]
        .as_array()
        .expect("schema oneOf should exist")
        .iter()
        .map(|entry| entry["$ref"].as_str().expect("ref should be string"))
        .collect::<Vec<_>>();

    assert_eq!(
        refs,
        vec![
            "#/$defs/PairRequestMessage",
            "#/$defs/PairAcceptMessage",
            "#/$defs/HelloMessage",
            "#/$defs/HelloAckMessage",
            "#/$defs/InsertTextMessage",
            "#/$defs/AckMessage",
            "#/$defs/ErrorMessage",
        ]
    );
}

#[test]
fn protocol_fixtures_roundtrip_through_runtime_types() {
    let fixture_names = [
        "pair_request.json",
        "pair_accept.json",
        "hello.json",
        "hello_ack.json",
        "insert_text.json",
        "ack.json",
        "error-seq-mismatch.json",
    ];

    for fixture_name in fixture_names {
        let path = fixture_dir().join(fixture_name);
        let raw = fs::read_to_string(&path).expect("fixture file should exist");
        let expected = serde_json::from_str::<Value>(&raw).expect("fixture should parse");
        let message = parse_message_json(&raw).expect("fixture should satisfy runtime contract");
        let actual = serde_json::to_value(&message).expect("runtime model should serialize");
        assert_eq!(
            expected, actual,
            "fixture drift detected for {fixture_name}"
        );

        match message {
            ProtocolMessage::PairRequest(_)
            | ProtocolMessage::PairAccept(_)
            | ProtocolMessage::Hello(_)
            | ProtocolMessage::HelloAck(_)
            | ProtocolMessage::InsertText(_)
            | ProtocolMessage::Ack(_)
            | ProtocolMessage::Error(_) => {}
        }
    }
}

#[test]
fn qr_fixture_roundtrips_through_runtime_type() {
    let path = fixture_dir().join("qr-payload.json");
    let raw = fs::read_to_string(&path).expect("qr fixture should exist");
    let expected = serde_json::from_str::<Value>(&raw).expect("qr fixture should parse");
    let payload = parse_qr_payload_json(&raw).expect("qr payload should satisfy runtime contract");
    let actual = serde_json::to_value(&payload).expect("qr payload should serialize");
    assert_eq!(expected, actual);

    let typed: QrPayload = payload;
    assert_eq!(typed.cap.len(), 1);
}
