pub mod config;
pub mod delivery;
pub mod pairing;

pub use config::{ConfigError, DesktopConfig, DesktopConfigStore, VoiceInputPaths};
pub use delivery::DeliveryOverviewSnapshot;
pub use diagnostics::{
    DiagnosticFamily, DiagnosticsExportResult, DiagnosticsSnapshot, EnhancedDiagnosticsStatus,
};
pub use input::{DeliveryResult, DesktopDeliveryMode};
pub use pairing::{
    AUTOMATION_BRIDGE_PROBE_TEXT, AutomationApprovalResult, AutomationPairRequestOutcome,
    AutomationSessionResponse, CertificateStatus, ConnectionState, ConnectionStatusSnapshot,
    DesktopSettingsSnapshot, PairingEntrySnapshot, PairingEntryState, PairingError,
    PairingIpv4Candidate, PairingIpv4CandidateSnapshot, PairingIpv4SelectionSource, PairingService,
    PendingPairRequestSnapshot, TrustedDeviceSnapshot, TrustedDeviceState, select_private_ipv4,
};
