use std::net::Ipv4Addr;

use protocol::parse_qr_payload_json;
use tempfile::tempdir;
use voiceinput_core::{
    CertificateStatus, PairingEntryState, PairingService, VoiceInputPaths, select_private_ipv4,
};

const BASE_TIME_MS: u64 = 1_710_000_000_000;

#[test]
fn selects_only_private_ipv4_candidates() {
    let selected = select_private_ipv4([
        Ipv4Addr::new(8, 8, 8, 8),
        Ipv4Addr::new(192, 168, 1, 24),
        Ipv4Addr::new(10, 0, 0, 7),
    ]);

    assert_eq!(selected, Some(Ipv4Addr::new(10, 0, 0, 7)));
}

#[test]
fn ensure_pairing_entry_generates_valid_qr_payload() {
    let temp = tempdir().unwrap();
    let paths = VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
    let service = PairingService::new(paths.clone(), vec![Ipv4Addr::new(192, 168, 1, 20)]);

    let snapshot = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();

    assert_eq!(snapshot.state, PairingEntryState::Ready);
    assert_eq!(snapshot.certificate_status, CertificateStatus::Generated);
    assert_eq!(
        snapshot.endpoint.as_deref(),
        Some("wss://192.168.1.20:38473/ws")
    );
    assert_eq!(snapshot.expires_in_seconds, Some(60));

    let qr_payload = parse_qr_payload_json(snapshot.qr_payload_json.as_deref().unwrap()).unwrap();
    assert_eq!(qr_payload.endpoint, "wss://192.168.1.20:38473/ws");
    assert_eq!(qr_payload.pc_name, snapshot.pc_name);
    assert_eq!(
        qr_payload.tls_spki_sha256,
        snapshot.tls_spki_sha256.unwrap()
    );
    assert!(paths.certs_dir().join("desktop-cert.pem").exists());
    assert!(paths.certs_dir().join("desktop-key.pem").exists());
    assert!(paths.certs_dir().join("desktop-cert.json").exists());
}

#[test]
fn consumed_and_expired_tokens_require_refresh() {
    let temp = tempdir().unwrap();
    let paths = VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
    let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);

    let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
    let token = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap())
        .unwrap()
        .pair_token;

    let consumed = service
        .consume_pair_token_at(&token, BASE_TIME_MS + 1_000)
        .unwrap();
    assert_eq!(consumed.state, PairingEntryState::Consumed);
    assert!(consumed.refresh_required);
    assert!(consumed.qr_payload_json.is_none());
    assert!(
        service
            .consume_pair_token_at(&token, BASE_TIME_MS + 2_000)
            .is_err()
    );

    let refreshed = service
        .refresh_pairing_entry_at(BASE_TIME_MS + 3_000)
        .unwrap();
    assert_eq!(refreshed.state, PairingEntryState::Ready);

    let expired = service
        .ensure_pairing_entry_at(BASE_TIME_MS + 64_000)
        .unwrap();
    assert_eq!(expired.state, PairingEntryState::Expired);
    assert!(expired.refresh_required);
    assert_eq!(expired.expires_in_seconds, Some(0));
}

#[test]
fn existing_tls_material_is_reused() {
    let temp = tempdir().unwrap();
    let paths = VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));

    let first_snapshot = PairingService::new(paths.clone(), vec![Ipv4Addr::new(192, 168, 1, 20)])
        .ensure_pairing_entry_at(BASE_TIME_MS)
        .unwrap();

    let second_snapshot = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)])
        .ensure_pairing_entry_at(BASE_TIME_MS + 10_000)
        .unwrap();

    assert_eq!(
        first_snapshot.tls_spki_sha256,
        second_snapshot.tls_spki_sha256
    );
    assert_eq!(
        second_snapshot.certificate_status,
        CertificateStatus::Existing
    );
}
