use diagnostics::{DiagnosticFamily, family_for_delivery_result};
use std::fmt;
use std::sync::Arc;

use input::{
    DeliveryCoordinator, DeliveryFailureReason, DeliveryRequest, DeliveryResult, DeliveryStrategy,
    DesktopDeliveryMode, UserVisibleStatus,
};
use protocol::ErrorCode;
use serde::Serialize;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct DeliveryResultSummarySnapshot {
    pub request_id: String,
    pub status: UserVisibleStatus,
    pub diagnostic_family: Option<DiagnosticFamily>,
    pub error_code_name: Option<String>,
    pub status_label: String,
    pub headline: String,
    pub detail: String,
    pub next_action: String,
    pub method_label: String,
    pub failure_label: String,
    pub latency_label: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct RetainedRecoveryTextSnapshot {
    pub request_id: String,
    pub status: UserVisibleStatus,
    pub status_label: String,
    pub headline: String,
    pub detail: String,
    pub next_action: String,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct DeliveryOverviewSnapshot {
    pub mode: DesktopDeliveryMode,
    pub strategy_label: String,
    pub note: String,
    pub last_result: Option<DeliveryResult>,
    pub recent_summary: Option<DeliveryResultSummarySnapshot>,
    pub retained_recovery_text: Option<RetainedRecoveryTextSnapshot>,
}

pub struct DeliveryService {
    coordinator: DeliveryCoordinator,
    last_result: Option<DeliveryResult>,
    retained_recovery_text: Option<RetainedRecoveryTextSnapshot>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum DeliveryProtocolDisposition {
    Ack,
    Error { code: ErrorCode, message: String },
}

impl DeliveryService {
    #[must_use]
    pub fn new(strategy: Arc<dyn DeliveryStrategy>) -> Self {
        Self {
            coordinator: DeliveryCoordinator::new(strategy),
            last_result: None,
            retained_recovery_text: None,
        }
    }

    #[must_use]
    pub fn deliver(&mut self, request: DeliveryRequest) -> DeliveryResult {
        let request_text = request.text.clone();
        let result = self.coordinator.deliver(request);
        self.last_result = Some(result.clone());
        self.retained_recovery_text = Self::retained_recovery_text_for(&request_text, &result);
        result
    }

    pub fn clear_retained_recovery_text(&mut self) {
        self.retained_recovery_text = None;
    }

    #[must_use]
    pub fn snapshot(&self, mode: DesktopDeliveryMode) -> DeliveryOverviewSnapshot {
        DeliveryOverviewSnapshot {
            mode,
            strategy_label: self.coordinator.strategy_name().to_owned(),
            note: build_delivery_note(mode, self.last_result.as_ref()),
            last_result: self.last_result.clone(),
            recent_summary: self.last_result.as_ref().map(Self::recent_summary_for),
            retained_recovery_text: self.retained_recovery_text.clone(),
        }
    }

    #[must_use]
    pub fn error_code_for(result: &DeliveryResult) -> ErrorCode {
        match result.fail_reason {
            Some(DeliveryFailureReason::CapabilityLimited)
            | Some(DeliveryFailureReason::TargetUnavailable)
            | Some(DeliveryFailureReason::DeliveryUnavailable) => ErrorCode::CapabilityNotSupported,
            Some(DeliveryFailureReason::ClipboardUnavailable)
            | Some(DeliveryFailureReason::InjectionRejected) => ErrorCode::InputInjectionFailed,
            Some(DeliveryFailureReason::InternalError) => ErrorCode::ServerInternal,
            None => ErrorCode::ServerInternal,
        }
    }

    #[must_use]
    pub fn user_message_for(result: &DeliveryResult) -> String {
        let summary = Self::recent_summary_for(result);
        match result.user_visible_status {
            UserVisibleStatus::Delivered
            | UserVisibleStatus::ClipboardFallback
            | UserVisibleStatus::ClipboardOnly => summary.detail,
            UserVisibleStatus::LimitedTarget | UserVisibleStatus::Failed => {
                format!("{} {}", summary.detail, summary.next_action)
            }
        }
    }

    #[must_use]
    pub(crate) fn protocol_disposition_for(result: &DeliveryResult) -> DeliveryProtocolDisposition {
        match result.user_visible_status {
            UserVisibleStatus::Delivered
            | UserVisibleStatus::ClipboardFallback
            | UserVisibleStatus::ClipboardOnly => DeliveryProtocolDisposition::Ack,
            UserVisibleStatus::LimitedTarget | UserVisibleStatus::Failed => {
                DeliveryProtocolDisposition::Error {
                    code: Self::error_code_for(result),
                    message: Self::user_message_for(result),
                }
            }
        }
    }

    #[must_use]
    pub fn recent_summary_for(result: &DeliveryResult) -> DeliveryResultSummarySnapshot {
        let (headline, detail, next_action) = describe_result(result);
        DeliveryResultSummarySnapshot {
            request_id: result.request_id.to_string(),
            status: result.user_visible_status,
            diagnostic_family: family_for_delivery_result(result),
            error_code_name: family_for_delivery_result(result)
                .map(|_| Self::error_code_for(result).name().to_owned()),
            status_label: status_label(result.user_visible_status).to_owned(),
            headline: headline.to_owned(),
            detail,
            next_action,
            method_label: method_label(result.success_method, result.fallback_to),
            failure_label: failure_label(result.fail_reason),
            latency_label: format!("{} ms", result.latency_ms),
        }
    }

    #[must_use]
    pub fn retained_recovery_text_for(
        text: &str,
        result: &DeliveryResult,
    ) -> Option<RetainedRecoveryTextSnapshot> {
        let (headline, detail, next_action) = recovery_text_copy_for(result);
        Some(RetainedRecoveryTextSnapshot {
            request_id: result.request_id.to_string(),
            status: result.user_visible_status,
            status_label: status_label(result.user_visible_status).to_owned(),
            headline: headline.to_owned(),
            detail,
            next_action,
            text: text.to_owned(),
        })
        .filter(|_| result.user_visible_status != UserVisibleStatus::Delivered)
    }
}

impl fmt::Debug for DeliveryService {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter
            .debug_struct("DeliveryService")
            .field("strategy_label", &self.coordinator.strategy_name())
            .field("last_result", &self.last_result)
            .finish()
    }
}

fn build_delivery_note(mode: DesktopDeliveryMode, result: Option<&DeliveryResult>) -> String {
    if let Some(result) = result {
        return match result.user_visible_status {
            UserVisibleStatus::Delivered => {
                "Latest desktop delivery completed through the typed strategy contract.".to_owned()
            }
            UserVisibleStatus::ClipboardFallback => {
                "Latest desktop delivery used a clipboard fallback path.".to_owned()
            }
            UserVisibleStatus::ClipboardOnly => {
                "Latest desktop delivery stayed in clipboard-only mode.".to_owned()
            }
            UserVisibleStatus::LimitedTarget => {
                "Latest desktop delivery hit a boundary-aware limited target result.".to_owned()
            }
            UserVisibleStatus::Failed => {
                "Latest desktop delivery failed inside the typed strategy contract.".to_owned()
            }
        };
    }

    match mode {
        DesktopDeliveryMode::Automatic => {
            "Automatic mode is active. Future Windows stories will plug Unicode and fallback execution into this contract."
                .to_owned()
        }
        DesktopDeliveryMode::ClipboardOnly => {
            "Clipboard-only mode is active. Future Windows stories will route requests through the clipboard path only."
                .to_owned()
        }
    }
}

fn describe_result(result: &DeliveryResult) -> (&'static str, String, String) {
    match result.user_visible_status {
        UserVisibleStatus::Delivered => (
            "Text delivered to the active target",
            "Desktop completed the request through the primary input path.".to_owned(),
            "Keep typing in the current window.".to_owned(),
        ),
        UserVisibleStatus::ClipboardFallback => (
            "Clipboard recovery completed",
            "Desktop switched to the clipboard recovery path after the direct path could not complete."
                .to_owned(),
            "If text did not appear automatically, paste in the current window.".to_owned(),
        ),
        UserVisibleStatus::ClipboardOnly => (
            "Copied to the clipboard",
            "Desktop ran in clipboard-only mode for this request.".to_owned(),
            "Paste in the target window.".to_owned(),
        ),
        UserVisibleStatus::LimitedTarget => (
            "Current window is limited",
            detail_for_failure(result.fail_reason),
            next_action_for_failure(result.fail_reason),
        ),
        UserVisibleStatus::Failed => (
            "Delivery stopped before recovery completed",
            detail_for_failure(result.fail_reason),
            next_action_for_failure(result.fail_reason),
        ),
    }
}

fn recovery_text_copy_for(result: &DeliveryResult) -> (&'static str, String, String) {
    match result.user_visible_status {
        UserVisibleStatus::Delivered => (
            "No retained recovery text",
            "Desktop completed the request through the primary input path.".to_owned(),
            "Keep typing in the current window.".to_owned(),
        ),
        UserVisibleStatus::ClipboardFallback | UserVisibleStatus::ClipboardOnly => (
            "Last confirmed text is still available",
            "Desktop kept the latest confirmed text in the shell so manual paste remains possible even after a degraded path."
                .to_owned(),
            "Use the retained text only if the clipboard recovery path did not leave the text where you need it."
                .to_owned(),
        ),
        UserVisibleStatus::LimitedTarget | UserVisibleStatus::Failed => (
            "Last confirmed text is retained locally",
            "Desktop did not complete delivery, but the latest confirmed text is still available in the shell for recovery."
                .to_owned(),
            next_action_for_failure(result.fail_reason),
        ),
    }
}

fn status_label(status: UserVisibleStatus) -> &'static str {
    match status {
        UserVisibleStatus::Delivered => "Delivered",
        UserVisibleStatus::ClipboardFallback => "Clipboard fallback",
        UserVisibleStatus::ClipboardOnly => "Clipboard only",
        UserVisibleStatus::LimitedTarget => "Limited target",
        UserVisibleStatus::Failed => "Failed",
    }
}

fn method_label(
    success_method: Option<input::DeliveryMethod>,
    fallback_to: Option<input::DeliveryMethod>,
) -> String {
    let Some(success_method) = success_method else {
        return "No successful method recorded".to_owned();
    };
    let success_label = humanize_method(success_method);
    if fallback_to.is_none() || fallback_to == Some(success_method) {
        return success_label.to_owned();
    }

    format!(
        "{} via {}",
        success_label,
        humanize_method(fallback_to.expect("fallback presence checked")),
    )
}

fn humanize_method(method: input::DeliveryMethod) -> &'static str {
    match method {
        input::DeliveryMethod::Unicode => "Unicode path",
        input::DeliveryMethod::ClipboardPaste => "Clipboard paste",
        input::DeliveryMethod::ClipboardOnly => "Clipboard only",
    }
}

fn failure_label(reason: Option<DeliveryFailureReason>) -> String {
    match reason {
        Some(DeliveryFailureReason::CapabilityLimited) => "Target capability limited".to_owned(),
        Some(DeliveryFailureReason::TargetUnavailable) => "Target unavailable".to_owned(),
        Some(DeliveryFailureReason::ClipboardUnavailable) => "Clipboard unavailable".to_owned(),
        Some(DeliveryFailureReason::InjectionRejected) => "Injection rejected".to_owned(),
        Some(DeliveryFailureReason::DeliveryUnavailable) => {
            "Delivery strategy unavailable".to_owned()
        }
        Some(DeliveryFailureReason::InternalError) => "Internal delivery error".to_owned(),
        None => "No failure reason recorded".to_owned(),
    }
}

fn detail_for_failure(reason: Option<DeliveryFailureReason>) -> String {
    match reason {
        Some(DeliveryFailureReason::CapabilityLimited) => {
            "The current target does not support the requested delivery path.".to_owned()
        }
        Some(DeliveryFailureReason::TargetUnavailable) => {
            "Desktop could not find a usable focused target for delivery.".to_owned()
        }
        Some(DeliveryFailureReason::ClipboardUnavailable) => {
            "Desktop could not safely preserve the clipboard for recovery.".to_owned()
        }
        Some(DeliveryFailureReason::InjectionRejected) => {
            "The current target rejected desktop input injection.".to_owned()
        }
        Some(DeliveryFailureReason::DeliveryUnavailable) => {
            "Desktop has no available delivery path for this request.".to_owned()
        }
        Some(DeliveryFailureReason::InternalError) | None => {
            "Desktop hit an internal delivery error before a supported path completed.".to_owned()
        }
    }
}

fn next_action_for_failure(reason: Option<DeliveryFailureReason>) -> String {
    match reason {
        Some(DeliveryFailureReason::CapabilityLimited)
        | Some(DeliveryFailureReason::TargetUnavailable)
        | Some(DeliveryFailureReason::InjectionRejected) => {
            "Switch focus to a standard text field, or use clipboard-only mode.".to_owned()
        }
        Some(DeliveryFailureReason::ClipboardUnavailable) => {
            "Retry after other apps release the clipboard, or open diagnostics if it keeps failing."
                .to_owned()
        }
        Some(DeliveryFailureReason::DeliveryUnavailable) => {
            "Retry after the desktop delivery service becomes available.".to_owned()
        }
        Some(DeliveryFailureReason::InternalError) | None => {
            "Retry once. If it keeps happening, open diagnostics.".to_owned()
        }
    }
}

#[cfg(test)]
mod tests {
    use input::{DeliveryFailureReason, DeliveryMethod};
    use protocol::CanonicalUuid;

    use super::{DeliveryProtocolDisposition, DeliveryService};

    fn request_id() -> CanonicalUuid {
        CanonicalUuid::parse_str("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa").unwrap()
    }

    #[test]
    fn protocol_disposition_acks_recoverable_outcomes() {
        for result in [
            input::DeliveryResult::delivered(request_id(), DeliveryMethod::Unicode),
            input::DeliveryResult::clipboard_fallback(
                request_id(),
                DeliveryMethod::ClipboardPaste,
                DeliveryMethod::ClipboardPaste,
            ),
            input::DeliveryResult::clipboard_only(request_id()),
        ] {
            assert_eq!(
                DeliveryService::protocol_disposition_for(&result),
                DeliveryProtocolDisposition::Ack
            );
        }
    }

    #[test]
    fn protocol_disposition_errors_on_blocking_outcomes_with_next_action() {
        let result = input::DeliveryResult::failure(
            request_id(),
            DeliveryFailureReason::ClipboardUnavailable,
            input::UserVisibleStatus::Failed,
        );

        let disposition = DeliveryService::protocol_disposition_for(&result);
        let DeliveryProtocolDisposition::Error { code, message } = disposition else {
            panic!("blocking failures should emit an error disposition");
        };

        assert_eq!(code, protocol::ErrorCode::InputInjectionFailed);
        assert!(message.contains("clipboard"));
        assert!(message.contains("Retry"));
    }

    #[test]
    fn recent_summary_stays_user_safe_for_clipboard_fallback() {
        let mut result = input::DeliveryResult::clipboard_fallback(
            request_id(),
            DeliveryMethod::ClipboardPaste,
            DeliveryMethod::ClipboardPaste,
        );
        result.latency_ms = 37;

        let summary = DeliveryService::recent_summary_for(&result);

        assert_eq!(summary.request_id, request_id().to_string());
        assert_eq!(summary.status_label, "Clipboard fallback");
        assert_eq!(summary.headline, "Clipboard recovery completed");
        assert_eq!(summary.method_label, "Clipboard paste");
        assert_eq!(summary.failure_label, "No failure reason recorded");
        assert_eq!(summary.latency_label, "37 ms");
        assert!(summary.next_action.contains("paste"));
    }

    #[test]
    fn retains_recovery_text_for_non_primary_outcomes() {
        let result = input::DeliveryResult::failure(
            request_id(),
            DeliveryFailureReason::InjectionRejected,
            input::UserVisibleStatus::LimitedTarget,
        );

        let retained =
            DeliveryService::retained_recovery_text_for("hello from recovery", &result).unwrap();

        assert_eq!(retained.status_label, "Limited target");
        assert_eq!(retained.text, "hello from recovery");
        assert!(retained.headline.contains("retained"));
    }

    #[test]
    fn clears_recovery_text_for_primary_delivery_success() {
        let result = input::DeliveryResult::delivered(request_id(), DeliveryMethod::Unicode);

        assert_eq!(
            DeliveryService::retained_recovery_text_for("hello", &result),
            None
        );
    }
}
