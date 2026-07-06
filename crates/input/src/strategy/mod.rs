use std::sync::Arc;
use std::time::Instant;

use protocol::{CanonicalUuid, DeliveryMode as ProtocolDeliveryMode, DeliveryTarget};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DesktopDeliveryMode {
    Automatic,
    ClipboardOnly,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeliveryMethod {
    Unicode,
    ClipboardPaste,
    ClipboardOnly,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeliveryFailureReason {
    CapabilityLimited,
    TargetUnavailable,
    ClipboardUnavailable,
    InjectionRejected,
    DeliveryUnavailable,
    InternalError,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum UserVisibleStatus {
    Delivered,
    ClipboardFallback,
    ClipboardOnly,
    LimitedTarget,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeliveryRequest {
    pub request_id: CanonicalUuid,
    pub text: String,
    pub protocol_mode: ProtocolDeliveryMode,
    pub target: DeliveryTarget,
    pub desktop_mode: DesktopDeliveryMode,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct DeliveryResult {
    pub request_id: CanonicalUuid,
    pub success_method: Option<DeliveryMethod>,
    pub fallback_to: Option<DeliveryMethod>,
    pub fail_reason: Option<DeliveryFailureReason>,
    pub latency_ms: u64,
    pub user_visible_status: UserVisibleStatus,
}

impl DeliveryResult {
    #[must_use]
    pub fn delivered(request_id: CanonicalUuid, success_method: DeliveryMethod) -> Self {
        Self {
            request_id,
            success_method: Some(success_method),
            fallback_to: None,
            fail_reason: None,
            latency_ms: 0,
            user_visible_status: UserVisibleStatus::Delivered,
        }
    }

    #[must_use]
    pub fn clipboard_fallback(
        request_id: CanonicalUuid,
        success_method: DeliveryMethod,
        fallback_to: DeliveryMethod,
    ) -> Self {
        Self {
            request_id,
            success_method: Some(success_method),
            fallback_to: Some(fallback_to),
            fail_reason: None,
            latency_ms: 0,
            user_visible_status: UserVisibleStatus::ClipboardFallback,
        }
    }

    #[must_use]
    pub fn clipboard_only(request_id: CanonicalUuid) -> Self {
        Self {
            request_id,
            success_method: Some(DeliveryMethod::ClipboardOnly),
            fallback_to: None,
            fail_reason: None,
            latency_ms: 0,
            user_visible_status: UserVisibleStatus::ClipboardOnly,
        }
    }

    #[must_use]
    pub fn failure(
        request_id: CanonicalUuid,
        fail_reason: DeliveryFailureReason,
        user_visible_status: UserVisibleStatus,
    ) -> Self {
        Self {
            request_id,
            success_method: None,
            fallback_to: None,
            fail_reason: Some(fail_reason),
            latency_ms: 0,
            user_visible_status,
        }
    }
}

pub trait DeliveryStrategy: Send + Sync {
    fn strategy_name(&self) -> &'static str;

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult;
}

#[derive(Clone)]
pub struct DeliveryCoordinator {
    strategy: Arc<dyn DeliveryStrategy>,
}

impl DeliveryCoordinator {
    #[must_use]
    pub fn new(strategy: Arc<dyn DeliveryStrategy>) -> Self {
        Self { strategy }
    }

    #[must_use]
    pub fn strategy_name(&self) -> &'static str {
        self.strategy.strategy_name()
    }

    #[must_use]
    pub fn deliver(&self, request: DeliveryRequest) -> DeliveryResult {
        let started = Instant::now();
        let mut result = self.strategy.deliver(&request);
        result.request_id = request.request_id;
        result.latency_ms = u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX);
        result
    }
}

#[derive(Debug, Default)]
pub struct NoopDeliveryStrategy;

impl NoopDeliveryStrategy {
    #[must_use]
    pub const fn new() -> Self {
        Self
    }
}

impl DeliveryStrategy for NoopDeliveryStrategy {
    fn strategy_name(&self) -> &'static str {
        "noop_delivery_strategy"
    }

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
        match request.desktop_mode {
            DesktopDeliveryMode::Automatic => DeliveryResult::failure(
                request.request_id,
                DeliveryFailureReason::DeliveryUnavailable,
                UserVisibleStatus::LimitedTarget,
            ),
            DesktopDeliveryMode::ClipboardOnly => DeliveryResult::failure(
                request.request_id,
                DeliveryFailureReason::ClipboardUnavailable,
                UserVisibleStatus::Failed,
            ),
        }
    }
}
