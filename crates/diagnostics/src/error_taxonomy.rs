use input::{DeliveryFailureReason, DeliveryResult, UserVisibleStatus};
use protocol::ErrorCode;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticFamily {
    Recognition,
    Connection,
    Authentication,
    Delivery,
    CapabilityBoundary,
    InternalError,
}

impl DiagnosticFamily {
    pub const ALL: [Self; 6] = [
        Self::Recognition,
        Self::Connection,
        Self::Authentication,
        Self::Delivery,
        Self::CapabilityBoundary,
        Self::InternalError,
    ];

    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Recognition => "recognition",
            Self::Connection => "connection",
            Self::Authentication => "authentication",
            Self::Delivery => "delivery",
            Self::CapabilityBoundary => "capability_boundary",
            Self::InternalError => "internal_error",
        }
    }
}

#[must_use]
pub const fn family_for_protocol_error(code: ErrorCode) -> DiagnosticFamily {
    match code {
        ErrorCode::AuthTlsPinMismatch
        | ErrorCode::AuthPairingNotFound
        | ErrorCode::AuthDeviceRevoked
        | ErrorCode::AuthSignatureInvalid
        | ErrorCode::AuthSignatureRequired
        | ErrorCode::PairTokenExpired
        | ErrorCode::PairTokenInvalid
        | ErrorCode::PairUserRejected
        | ErrorCode::ProtocolInvalidMessage
        | ErrorCode::ProtocolSeqMismatch
        | ErrorCode::ProtocolTimestampSkew => DiagnosticFamily::Authentication,
        ErrorCode::ProtocolVersionUnsupported
        | ErrorCode::CapabilityNotSupported
        | ErrorCode::TextTooLarge => DiagnosticFamily::CapabilityBoundary,
        ErrorCode::InputInjectionFailed => DiagnosticFamily::Delivery,
        ErrorCode::ServerInternal => DiagnosticFamily::InternalError,
    }
}

#[must_use]
pub const fn family_for_delivery_failure(
    reason: Option<DeliveryFailureReason>,
    status: UserVisibleStatus,
) -> Option<DiagnosticFamily> {
    match status {
        UserVisibleStatus::Delivered
        | UserVisibleStatus::ClipboardFallback
        | UserVisibleStatus::ClipboardOnly => None,
        UserVisibleStatus::LimitedTarget | UserVisibleStatus::Failed => match reason {
            Some(DeliveryFailureReason::CapabilityLimited)
            | Some(DeliveryFailureReason::TargetUnavailable)
            | Some(DeliveryFailureReason::DeliveryUnavailable) => {
                Some(DiagnosticFamily::CapabilityBoundary)
            }
            Some(DeliveryFailureReason::ClipboardUnavailable)
            | Some(DeliveryFailureReason::InjectionRejected) => Some(DiagnosticFamily::Delivery),
            Some(DeliveryFailureReason::InternalError) | None => {
                Some(DiagnosticFamily::InternalError)
            }
        },
    }
}

#[must_use]
pub const fn family_for_delivery_result(result: &DeliveryResult) -> Option<DiagnosticFamily> {
    family_for_delivery_failure(result.fail_reason, result.user_visible_status)
}

#[cfg(test)]
mod tests {
    use input::{DeliveryFailureReason, DeliveryMethod};
    use protocol::{CanonicalUuid, ErrorCode};

    use super::{DiagnosticFamily, family_for_delivery_result, family_for_protocol_error};

    fn request_id() -> CanonicalUuid {
        CanonicalUuid::parse_str("aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa").unwrap()
    }

    #[test]
    fn keeps_protocol_error_mapping_exhaustive() {
        for code in ErrorCode::ALL {
            let family = family_for_protocol_error(code);
            assert!(
                DiagnosticFamily::ALL.contains(&family),
                "protocol code {code:?} did not map into the shared taxonomy"
            );
        }
    }

    #[test]
    fn groups_protocol_errors_into_expected_families() {
        assert_eq!(
            family_for_protocol_error(ErrorCode::AuthTlsPinMismatch),
            DiagnosticFamily::Authentication
        );
        assert_eq!(
            family_for_protocol_error(ErrorCode::ProtocolSeqMismatch),
            DiagnosticFamily::Authentication
        );
        assert_eq!(
            family_for_protocol_error(ErrorCode::CapabilityNotSupported),
            DiagnosticFamily::CapabilityBoundary
        );
        assert_eq!(
            family_for_protocol_error(ErrorCode::InputInjectionFailed),
            DiagnosticFamily::Delivery
        );
        assert_eq!(
            family_for_protocol_error(ErrorCode::ServerInternal),
            DiagnosticFamily::InternalError
        );
    }

    #[test]
    fn delivery_results_only_emit_failure_families_for_blocking_outcomes() {
        let delivered = input::DeliveryResult::delivered(request_id(), DeliveryMethod::Unicode);
        assert_eq!(family_for_delivery_result(&delivered), None);

        let limited_target = input::DeliveryResult::failure(
            request_id(),
            DeliveryFailureReason::CapabilityLimited,
            input::UserVisibleStatus::LimitedTarget,
        );
        assert_eq!(
            family_for_delivery_result(&limited_target),
            Some(DiagnosticFamily::CapabilityBoundary)
        );

        let failed = input::DeliveryResult::failure(
            request_id(),
            DeliveryFailureReason::ClipboardUnavailable,
            input::UserVisibleStatus::Failed,
        );
        assert_eq!(
            family_for_delivery_result(&failed),
            Some(DiagnosticFamily::Delivery)
        );
    }
}
