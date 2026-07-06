use protocol::{BootstrapContractStatus, PROTOCOL_SCHEMA_PATH, bootstrap_contract_status};

#[test]
fn points_to_repo_schema_path() {
    assert_eq!(PROTOCOL_SCHEMA_PATH, "schemas/protocol-v1.schema.json");
}

#[test]
fn bootstrap_contract_status_reports_frozen_contract() {
    assert_eq!(
        bootstrap_contract_status(),
        BootstrapContractStatus::FrozenV1
    );
}
