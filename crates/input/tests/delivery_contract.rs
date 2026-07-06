use std::sync::Arc;

use input::{
    DeliveryCoordinator, DeliveryMethod, DeliveryRequest, DeliveryResult, DeliveryStrategy,
    DesktopDeliveryMode,
};
use protocol::{CanonicalUuid, DeliveryMode, DeliveryTarget};

fn canonical_uuid(seed: &str) -> CanonicalUuid {
    CanonicalUuid::parse_str(seed).expect("test UUID should be canonical")
}

fn sample_request(mode: DesktopDeliveryMode) -> DeliveryRequest {
    DeliveryRequest {
        request_id: canonical_uuid("11111111-1111-1111-1111-111111111111"),
        text: "hello world".to_owned(),
        protocol_mode: DeliveryMode::Commit,
        target: DeliveryTarget::Focused,
        desktop_mode: mode,
    }
}

struct StubStrategy {
    strategy_name: &'static str,
    result: DeliveryResult,
}

impl DeliveryStrategy for StubStrategy {
    fn strategy_name(&self) -> &'static str {
        self.strategy_name
    }

    fn deliver(&self, _request: &DeliveryRequest) -> DeliveryResult {
        self.result.clone()
    }
}

#[test]
fn coordinator_keeps_fallback_metadata_in_automatic_mode() {
    let request = sample_request(DesktopDeliveryMode::Automatic);
    let coordinator = DeliveryCoordinator::new(Arc::new(StubStrategy {
        strategy_name: "stub",
        result: DeliveryResult::clipboard_fallback(
            request.request_id,
            DeliveryMethod::ClipboardPaste,
            DeliveryMethod::ClipboardPaste,
        ),
    }));

    let result = coordinator.deliver(request.clone());

    assert_eq!(result.request_id, request.request_id);
    assert_eq!(result.success_method, Some(DeliveryMethod::ClipboardPaste));
    assert_eq!(result.fallback_to, Some(DeliveryMethod::ClipboardPaste));
    assert_eq!(
        serde_json::to_value(&result).unwrap()["user_visible_status"],
        "clipboard_fallback"
    );
}

#[test]
fn coordinator_keeps_clipboard_only_results_in_single_shape() {
    let request = sample_request(DesktopDeliveryMode::ClipboardOnly);
    let coordinator = DeliveryCoordinator::new(Arc::new(StubStrategy {
        strategy_name: "stub",
        result: DeliveryResult::clipboard_only(request.request_id),
    }));

    let result = coordinator.deliver(request);

    assert_eq!(result.success_method, Some(DeliveryMethod::ClipboardOnly));
    assert_eq!(result.fallback_to, None);
    assert_eq!(result.fail_reason, None);
    assert_eq!(
        serde_json::to_value(&result).unwrap()["user_visible_status"],
        "clipboard_only"
    );
}
