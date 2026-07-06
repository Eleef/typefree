pub fn bootstrap_event_names() -> Vec<&'static str> {
    vec![
        "session.state_changed",
        "pairing.requested",
        "delivery.result_ready",
        "diagnostics.export_ready",
    ]
}
