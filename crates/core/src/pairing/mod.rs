mod network;
mod session;
mod tls_material;
mod transport;
mod trusted_devices;

use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

use input::{
    DeliveryRequest, DeliveryResult, DeliveryStrategy, DesktopDeliveryMode, NoopDeliveryStrategy,
};
use protocol::{
    CanonicalUuid, Capability, ErrorCode, ErrorMessage, ErrorPayload, HelloMessage,
    InsertTextMessage, MessageType, PROTOCOL_VERSION, PairAcceptMessage, PairAcceptPayload,
    PairAcceptPolicy, ProtocolError, ProtocolMessage, QrPayload, ValidationError,
    parse_message_json, parse_qr_payload_json,
};
use serde::Serialize;
use thiserror::Error;
use tokio::sync::oneshot;
use uuid::Uuid;

use crate::config::{ConfigError, DesktopConfig, DesktopConfigStore, VoiceInputPaths};
use crate::delivery::{DeliveryOverviewSnapshot, DeliveryProtocolDisposition, DeliveryService};
use diagnostics::{
    DiagnosticsExportEnvironment, DiagnosticsExportResult, DiagnosticsLogContext,
    DiagnosticsRecord, DiagnosticsRecorder, DiagnosticsSnapshot, DiagnosticsStoreError,
    EnhancedDiagnosticsStatus,
};

use network::ranked_private_ipv4_candidates;
use network::sort_candidates;
pub use network::{PairingIpv4Candidate, select_private_ipv4};
use session::{
    ActiveSession, BRIDGE_PROBE_TEXT, ConnectionFailure, SessionResponse, build_ack_message,
    build_hello_ack_message, build_session_error_message, timestamp_has_skew,
};
pub use session::{ConnectionState, ConnectionStatusSnapshot};
pub use tls_material::CertificateStatus;
use tls_material::{DesktopTlsMaterial, TlsMaterialStore};
use transport::{PairingTransport, PairingTransportError};
use trusted_devices::{PairedDeviceRecord, PairedDevicesStore, TrustedDevicesError};

const PAIRING_TOKEN_TTL_MS: u64 = 60_000;
const PAIRING_ENDPOINT_PORT: u16 = 38_473;
const PAIRING_ENDPOINT_PATH: &str = "/ws";
const MAX_TEXT_CHARS: u16 = 4_000;
pub const AUTOMATION_BRIDGE_PROBE_TEXT: &str = BRIDGE_PROBE_TEXT;

#[derive(Debug, Clone, PartialEq, Eq)]
struct TransportErrorDescriptor {
    code: ErrorCode,
    message: String,
    retryable: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct HelloCompatibilityFailure {
    code: ErrorCode,
    response_message: String,
    failure_note: String,
    retryable: bool,
}

#[derive(Debug, Error)]
pub enum PairingError {
    #[error(transparent)]
    Config(#[from] ConfigError),
    #[error(transparent)]
    Diagnostics(#[from] DiagnosticsStoreError),
    #[error("no private IPv4 interface is available for pairing")]
    NoPrivateIpv4,
    #[error(transparent)]
    TlsMaterial(#[from] tls_material::TlsMaterialError),
    #[error(transparent)]
    TrustedDevices(#[from] TrustedDevicesError),
    #[error(transparent)]
    Transport(#[from] PairingTransportError),
    #[error("generated QR payload does not satisfy the frozen protocol contract: {0}")]
    InvalidProtocolContract(String),
    #[error("pairing service state is unavailable")]
    StateUnavailable,
    #[error("pair token is invalid, expired, or has already been consumed")]
    InvalidPairToken,
    #[error("pending pair request '{0}' was not found")]
    UnknownPendingRequest(String),
    #[error("pending pair request channel closed before the decision could be delivered")]
    PendingRequestClosed,
    #[error("trusted device '{0}' was not found")]
    UnknownPairedDevice(String),
    #[error("trusted device '{0}' has been revoked")]
    DeviceRevoked(String),
    #[error("pairing message does not satisfy the frozen protocol contract: {0}")]
    InvalidPairingMessage(String),
    #[error("canonical UUID validation failed for '{0}'")]
    InvalidUuid(String),
    #[error("requested pairing IPv4 '{0}' is not available on this desktop")]
    UnknownPairingIpv4(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum PairingEntryState {
    Ready,
    Expired,
    Consumed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum TrustedDeviceState {
    Trusted,
    Revoked,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum PairingIpv4SelectionSource {
    Recommended,
    UserSelected,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct PairingIpv4CandidateSnapshot {
    pub ip: String,
    pub interface_name: String,
    pub interface_alias: String,
    pub is_virtual: bool,
    pub is_tunnel_or_vpn: bool,
    pub is_loopback_like: bool,
    pub priority_score: i32,
    pub priority_label: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct PendingPairRequestSnapshot {
    pub request_id: String,
    pub device_id: String,
    pub phone_name: String,
    pub app_version: String,
    pub received_at: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct TrustedDeviceSnapshot {
    pub pairing_id: String,
    pub device_id: String,
    pub display_name: String,
    pub phone_name: String,
    pub app_version: String,
    pub trust_state: TrustedDeviceState,
    pub paired_at: u64,
    pub last_seen_at: u64,
    pub revoked_at: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct PairingEntrySnapshot {
    pub state: PairingEntryState,
    pub refresh_required: bool,
    pub refresh_reason: Option<String>,
    pub pc_id: String,
    pub pc_name: String,
    pub endpoint: Option<String>,
    pub selected_ipv4: Option<String>,
    pub recommended_ipv4: Option<String>,
    pub selected_source: PairingIpv4SelectionSource,
    pub selection_note: Option<String>,
    pub ip_candidates: Vec<PairingIpv4CandidateSnapshot>,
    pub tls_spki_sha256: Option<String>,
    pub expires_at: Option<u64>,
    pub expires_in_seconds: Option<u64>,
    pub certificate_status: CertificateStatus,
    pub qr_payload_json: Option<String>,
    pub certificate_note: String,
    pub cert_directory: String,
    pub delivery: DeliveryOverviewSnapshot,
    pub connection: ConnectionStatusSnapshot,
    pub pending_requests: Vec<PendingPairRequestSnapshot>,
    pub trusted_devices: Vec<TrustedDeviceSnapshot>,
    pub trusted_devices_path: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct DesktopSettingsSnapshot {
    pub pc_id: String,
    pub pc_name: String,
    pub delivery_mode: DesktopDeliveryMode,
    pub preferred_locale: String,
    pub autostart_preference: Option<bool>,
    pub autostart_prompt_dismissed: bool,
    pub should_prompt_for_autostart: bool,
    pub trusted_device_count: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case", tag = "status")]
pub enum AutomationPairRequestOutcome {
    Pending { request_id: String },
    Immediate { response_json: String },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct AutomationApprovalResult {
    pub snapshot: PairingEntrySnapshot,
    pub response_json: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct AutomationSessionResponse {
    pub response_json: String,
    pub close_after_send: bool,
}

pub struct PairingService {
    core: PairingCore,
    transport: Option<PairingTransport>,
}

#[derive(Debug)]
struct SnapshotCollections {
    cert_directory: String,
    trusted_devices_path: String,
    pending_requests: Vec<PendingPairRequestSnapshot>,
    trusted_devices: Vec<TrustedDeviceSnapshot>,
}

#[derive(Debug, Clone)]
struct PairingCore {
    shared: Arc<Mutex<PairingServiceInner>>,
}

#[derive(Debug)]
struct PairingServiceInner {
    config_store: DesktopConfigStore,
    tls_store: TlsMaterialStore,
    paired_devices_store: PairedDevicesStore,
    delivery_service: DeliveryService,
    diagnostics: DiagnosticsRecorder,
    pairing_ip_candidates: Vec<PairingIpv4Candidate>,
    session: Option<PairingSession>,
    active_session: Option<ActiveSession>,
    last_connection_failure: Option<ConnectionFailure>,
    pending_requests: Vec<PendingPairRequest>,
}

#[derive(Debug, Clone)]
struct PairingSession {
    payload: QrPayload,
    qr_payload_json: String,
    consumed: bool,
}

#[derive(Debug, Clone)]
struct PairingIpSelection<'a> {
    candidates: &'a [PairingIpv4Candidate],
    recommended: &'a PairingIpv4Candidate,
    selected: &'a PairingIpv4Candidate,
    source: PairingIpv4SelectionSource,
    note: Option<String>,
    endpoint: String,
}

#[derive(Debug)]
struct PendingPairRequest {
    request_id: CanonicalUuid,
    device_id: CanonicalUuid,
    phone_name: String,
    phone_pubkey: String,
    app_version: String,
    received_at: u64,
    response_tx: Option<oneshot::Sender<String>>,
}

pub(super) enum PairRequestOutcome {
    Pending {
        request_id: CanonicalUuid,
        response_rx: oneshot::Receiver<String>,
    },
    Immediate(String),
}

impl From<SessionResponse> for AutomationSessionResponse {
    fn from(value: SessionResponse) -> Self {
        Self {
            response_json: value.response_json,
            close_after_send: value.close_after_send,
        }
    }
}

impl PairingService {
    pub fn from_environment() -> Result<Self, PairingError> {
        Self::from_environment_with_delivery_strategy(Arc::new(NoopDeliveryStrategy::new()))
    }

    pub fn from_environment_with_delivery_strategy(
        strategy: Arc<dyn DeliveryStrategy>,
    ) -> Result<Self, PairingError> {
        let paths = VoiceInputPaths::from_environment()?;
        let pairing_ip_candidates = ranked_private_ipv4_candidates()?;
        let mut service = Self::new_with_delivery_strategy(paths, pairing_ip_candidates, strategy);
        service.start_transport()?;
        Ok(service)
    }

    #[must_use]
    pub fn new(paths: VoiceInputPaths, private_ipv4_candidates: Vec<Ipv4Addr>) -> Self {
        Self::new_with_delivery_strategy(
            paths,
            private_ipv4_candidates
                .into_iter()
                .map(PairingIpv4Candidate::from_ipv4)
                .collect(),
            Arc::new(NoopDeliveryStrategy::new()),
        )
    }

    #[must_use]
    pub fn new_with_delivery_strategy(
        paths: VoiceInputPaths,
        mut pairing_ip_candidates: Vec<PairingIpv4Candidate>,
        strategy: Arc<dyn DeliveryStrategy>,
    ) -> Self {
        sort_candidates(&mut pairing_ip_candidates);
        let core = PairingCore {
            shared: Arc::new(Mutex::new(PairingServiceInner {
                config_store: DesktopConfigStore::new(paths.clone()),
                tls_store: TlsMaterialStore::new(paths.clone()),
                paired_devices_store: PairedDevicesStore::new(paths.clone()),
                delivery_service: DeliveryService::new(strategy),
                diagnostics: DiagnosticsRecorder::new(
                    paths.logs_dir().to_owned(),
                    paths.diagnostics_dir().to_owned(),
                ),
                pairing_ip_candidates,
                session: None,
                active_session: None,
                last_connection_failure: None,
                pending_requests: Vec::new(),
            })),
        };

        Self {
            core,
            transport: None,
        }
    }

    pub fn start_transport(&mut self) -> Result<(), PairingError> {
        if self.transport.is_some() {
            return Ok(());
        }

        self.core.ensure_transport_identity(current_time_millis())?;
        self.transport = Some(PairingTransport::start(self.core.clone())?);
        Ok(())
    }

    pub fn ensure_pairing_entry(&self) -> Result<PairingEntrySnapshot, PairingError> {
        self.ensure_pairing_entry_at(current_time_millis())
    }

    pub fn ensure_pairing_entry_at(
        &self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.ensure_pairing_entry_at(now_ms)
    }

    pub fn refresh_pairing_entry(&self) -> Result<PairingEntrySnapshot, PairingError> {
        self.refresh_pairing_entry_at(current_time_millis())
    }

    pub fn refresh_pairing_entry_at(
        &self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.refresh_pairing_entry_at(now_ms)
    }

    pub fn clear_retained_recovery_text(&self) -> Result<PairingEntrySnapshot, PairingError> {
        self.clear_retained_recovery_text_at(current_time_millis())
    }

    pub fn clear_retained_recovery_text_at(
        &self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.clear_retained_recovery_text_at(now_ms)
    }

    pub fn consume_pair_token_at(
        &self,
        pair_token: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.consume_pair_token_at(pair_token, now_ms)
    }

    pub fn approve_pending_request(
        &self,
        request_id: &str,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.approve_pending_request_at(request_id, current_time_millis())
    }

    pub fn approve_pending_request_at(
        &self,
        request_id: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.approve_pending_request_at(request_id, now_ms)
    }

    pub fn reject_pending_request(
        &self,
        request_id: &str,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.reject_pending_request_at(request_id, current_time_millis())
    }

    pub fn reject_pending_request_at(
        &self,
        request_id: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.reject_pending_request_at(request_id, now_ms)
    }

    pub fn revoke_trusted_device(
        &self,
        pairing_id: &str,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.revoke_trusted_device_at(pairing_id, current_time_millis())
    }

    pub fn revoke_trusted_device_at(
        &self,
        pairing_id: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.revoke_trusted_device_at(pairing_id, now_ms)
    }

    pub fn ensure_trusted_device_active_at(
        &self,
        pairing_id: &str,
        device_id: &str,
        now_ms: u64,
    ) -> Result<(), PairingError> {
        self.core
            .ensure_trusted_device_active_at(pairing_id, device_id, now_ms)
    }

    pub fn connection_status(&self) -> Result<ConnectionStatusSnapshot, PairingError> {
        self.connection_status_at(current_time_millis())
    }

    pub fn set_delivery_mode(
        &self,
        mode: DesktopDeliveryMode,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.set_delivery_mode_at(mode, current_time_millis())
    }

    pub fn set_delivery_mode_at(
        &self,
        mode: DesktopDeliveryMode,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.set_delivery_mode_at(mode, now_ms)
    }

    pub fn set_pairing_ipv4(&self, ipv4: &str) -> Result<PairingEntrySnapshot, PairingError> {
        self.set_pairing_ipv4_at(ipv4, current_time_millis())
    }

    pub fn set_pairing_ipv4_at(
        &self,
        ipv4: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.set_pairing_ipv4_at(ipv4, now_ms)
    }

    pub fn clear_pairing_ipv4_preference(&self) -> Result<PairingEntrySnapshot, PairingError> {
        self.clear_pairing_ipv4_preference_at(current_time_millis())
    }

    pub fn clear_pairing_ipv4_preference_at(
        &self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        self.core.clear_pairing_ipv4_preference_at(now_ms)
    }

    pub fn connection_status_at(
        &self,
        now_ms: u64,
    ) -> Result<ConnectionStatusSnapshot, PairingError> {
        self.core.connection_status_at(now_ms)
    }

    pub fn settings_snapshot(&self) -> Result<DesktopSettingsSnapshot, PairingError> {
        self.core.settings_snapshot()
    }

    pub fn set_autostart_preference(
        &self,
        enabled: bool,
    ) -> Result<DesktopSettingsSnapshot, PairingError> {
        self.core.set_autostart_preference(enabled)
    }

    pub fn dismiss_autostart_prompt(&self) -> Result<DesktopSettingsSnapshot, PairingError> {
        self.core.dismiss_autostart_prompt()
    }

    pub fn set_preferred_locale(
        &self,
        preferred_locale: &str,
    ) -> Result<DesktopSettingsSnapshot, PairingError> {
        self.core.set_preferred_locale(preferred_locale)
    }

    pub fn diagnostics_snapshot(&self) -> Result<DiagnosticsSnapshot, PairingError> {
        self.core.diagnostics_snapshot()
    }

    pub fn export_diagnostics(&self) -> Result<DiagnosticsExportResult, PairingError> {
        self.core.export_diagnostics_at(current_time_millis())
    }

    pub fn enhanced_diagnostics_status(&self) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        self.core
            .enhanced_diagnostics_status_at(current_time_millis())
    }

    pub fn enable_enhanced_diagnostics(
        &self,
        requested_hours: Option<u8>,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        self.core
            .enable_enhanced_diagnostics_at(current_time_millis(), requested_hours)
    }

    pub fn disable_enhanced_diagnostics(&self) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        self.core
            .disable_enhanced_diagnostics_at(current_time_millis())
    }

    pub fn automation_register_pair_request(
        &self,
        raw_message: &str,
    ) -> Result<AutomationPairRequestOutcome, PairingError> {
        self.automation_register_pair_request_at(raw_message, current_time_millis())
    }

    pub fn automation_register_pair_request_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<AutomationPairRequestOutcome, PairingError> {
        self.core
            .automation_register_pair_request_at(raw_message, now_ms)
    }

    pub fn automation_approve_pending_request_with_response(
        &self,
        request_id: &str,
    ) -> Result<AutomationApprovalResult, PairingError> {
        self.automation_approve_pending_request_with_response_at(request_id, current_time_millis())
    }

    pub fn automation_approve_pending_request_with_response_at(
        &self,
        request_id: &str,
        now_ms: u64,
    ) -> Result<AutomationApprovalResult, PairingError> {
        self.core
            .automation_approve_pending_request_with_response_at(request_id, now_ms)
    }

    pub fn automation_establish_session_from_hello(
        &self,
        raw_message: &str,
    ) -> Result<AutomationSessionResponse, PairingError> {
        self.automation_establish_session_from_hello_at(raw_message, current_time_millis())
    }

    pub fn automation_establish_session_from_hello_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<AutomationSessionResponse, PairingError> {
        self.core
            .automation_establish_session_from_hello_at(raw_message, now_ms)
    }

    pub fn automation_handle_session_frame(
        &self,
        raw_message: &str,
    ) -> Result<AutomationSessionResponse, PairingError> {
        self.automation_handle_session_frame_at(raw_message, current_time_millis())
    }

    pub fn automation_handle_session_frame_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<AutomationSessionResponse, PairingError> {
        self.core
            .automation_handle_session_frame_at(raw_message, now_ms)
    }
}

impl PairingCore {
    fn lock(&self) -> Result<MutexGuard<'_, PairingServiceInner>, PairingError> {
        self.shared
            .lock()
            .map_err(|_| PairingError::StateUnavailable)
    }

    fn diagnostics_snapshot(&self) -> Result<DiagnosticsSnapshot, PairingError> {
        let inner = self.lock()?;
        Ok(inner.diagnostics_snapshot())
    }

    fn export_diagnostics_at(&self, now_ms: u64) -> Result<DiagnosticsExportResult, PairingError> {
        let mut inner = self.lock()?;
        inner.export_diagnostics_at(now_ms)
    }

    fn enhanced_diagnostics_status_at(
        &self,
        now_ms: u64,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        let mut inner = self.lock()?;
        inner.enhanced_diagnostics_status_at(now_ms)
    }

    fn enable_enhanced_diagnostics_at(
        &self,
        now_ms: u64,
        requested_hours: Option<u8>,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        let mut inner = self.lock()?;
        inner.enable_enhanced_diagnostics_at(now_ms, requested_hours)
    }

    fn disable_enhanced_diagnostics_at(
        &self,
        now_ms: u64,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        let mut inner = self.lock()?;
        inner.disable_enhanced_diagnostics_at(now_ms)
    }

    fn ensure_transport_identity(&self, now_ms: u64) -> Result<(), PairingError> {
        let inner = self.lock()?;
        let config = inner.config_store.load_or_create()?;
        inner.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&inner.pairing_ip_candidates),
            now_ms,
        )?;
        Ok(())
    }

    fn ensure_pairing_entry_at(&self, now_ms: u64) -> Result<PairingEntrySnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.ensure_pairing_entry_at(now_ms)
    }

    fn refresh_pairing_entry_at(&self, now_ms: u64) -> Result<PairingEntrySnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.refresh_pairing_entry_at(now_ms)
    }

    fn clear_retained_recovery_text_at(
        &self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.clear_retained_recovery_text_at(now_ms)
    }

    fn consume_pair_token_at(
        &self,
        pair_token: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.consume_pair_token_at(pair_token, now_ms)
    }

    fn set_delivery_mode_at(
        &self,
        mode: DesktopDeliveryMode,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.config_store.set_delivery_mode(mode)?;
        inner.ensure_pairing_entry_at(now_ms)
    }

    fn set_pairing_ipv4_at(
        &self,
        ipv4: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let requested_ip = ipv4
            .parse::<Ipv4Addr>()
            .map_err(|_| PairingError::UnknownPairingIpv4(ipv4.to_owned()))?;
        let mut inner = self.lock()?;
        if !inner
            .pairing_ip_candidates
            .iter()
            .any(|candidate| candidate.ip == requested_ip)
        {
            return Err(PairingError::UnknownPairingIpv4(ipv4.to_owned()));
        }
        inner
            .config_store
            .set_preferred_pairing_ipv4(Some(requested_ip))?;
        inner.refresh_pairing_entry_at(now_ms)
    }

    fn clear_pairing_ipv4_preference_at(
        &self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.config_store.set_preferred_pairing_ipv4(None)?;
        inner.refresh_pairing_entry_at(now_ms)
    }

    fn approve_pending_request_at(
        &self,
        request_id: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        Ok(self
            .approve_pending_request_with_response_at_impl(request_id, now_ms, true)?
            .snapshot)
    }

    fn approve_pending_request_with_response_at_impl(
        &self,
        request_id: &str,
        now_ms: u64,
        require_response_receiver: bool,
    ) -> Result<AutomationApprovalResult, PairingError> {
        let request_id = parse_uuid(request_id)?;
        let mut inner = self.lock()?;
        let config = inner.config_store.load_or_create()?;
        let tls_material = inner.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&inner.pairing_ip_candidates),
            now_ms,
        )?;

        let mut paired_devices = inner.paired_devices_store.load_or_default()?;
        let pending = take_pending_request(&mut inner.pending_requests, request_id)
            .ok_or_else(|| PairingError::UnknownPendingRequest(request_id.to_string()))?;
        let previous_devices = paired_devices.clone();
        let Some(response_tx) = pending.response_tx else {
            return Err(PairingError::PendingRequestClosed);
        };

        let pairing_id = new_canonical_uuid()?;
        paired_devices.upsert(PairedDeviceRecord {
            pairing_id,
            phone_device_id: pending.device_id,
            phone_name: pending.phone_name.clone(),
            phone_pubkey: pending.phone_pubkey.clone(),
            display_name: pending.phone_name.clone(),
            app_version: pending.app_version.clone(),
            pc_id: config.pc_id,
            pc_tls_spki_sha256: tls_material.tls_spki_sha256.clone(),
            paired_at: now_ms,
            last_seen_at: now_ms,
            revoked: false,
            revoked_at: None,
        });
        inner.paired_devices_store.save(&paired_devices)?;

        let response_json = build_pair_accept_message(
            pending.device_id,
            pairing_id,
            &tls_material.public_key_base64,
            now_ms,
        )?;
        if response_tx.send(response_json.clone()).is_err() && require_response_receiver {
            inner.paired_devices_store.save(&previous_devices)?;
            return Err(PairingError::PendingRequestClosed);
        }

        let selection = resolve_pairing_ip_selection(&config, &inner.pairing_ip_candidates)?;

        Ok(AutomationApprovalResult {
            snapshot: inner.snapshot_at(&config, &tls_material, now_ms, selection)?,
            response_json,
        })
    }

    fn reject_pending_request_at(
        &self,
        request_id: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let request_id = parse_uuid(request_id)?;
        let mut inner = self.lock()?;
        let config = inner.config_store.load_or_create()?;
        let tls_material = inner.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&inner.pairing_ip_candidates),
            now_ms,
        )?;
        let pending = take_pending_request(&mut inner.pending_requests, request_id)
            .ok_or_else(|| PairingError::UnknownPendingRequest(request_id.to_string()))?;

        if let Some(response_tx) = pending.response_tx {
            let response_json = build_error_message(
                pending.device_id,
                ErrorCode::PairUserRejected,
                "Desktop user rejected the pairing request.",
                true,
                now_ms,
            )?;
            response_tx
                .send(response_json)
                .map_err(|_| PairingError::PendingRequestClosed)?;
        }

        let selection = resolve_pairing_ip_selection(&config, &inner.pairing_ip_candidates)?;
        inner.snapshot_at(&config, &tls_material, now_ms, selection)
    }

    fn revoke_trusted_device_at(
        &self,
        pairing_id: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let pairing_id = parse_uuid(pairing_id)?;
        let mut inner = self.lock()?;
        let config = inner.config_store.load_or_create()?;
        let tls_material = inner.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&inner.pairing_ip_candidates),
            now_ms,
        )?;
        let mut paired_devices = inner.paired_devices_store.load_or_default()?;
        let updated = paired_devices.revoke(pairing_id, now_ms);
        if !updated {
            return Err(PairingError::UnknownPairedDevice(pairing_id.to_string()));
        }
        inner.paired_devices_store.save(&paired_devices)?;
        if inner
            .active_session
            .as_ref()
            .is_some_and(|active_session| active_session.pairing_id == pairing_id)
        {
            if let Some(active_session) = inner.active_session.as_ref() {
                inner.last_connection_failure = Some(ConnectionFailure::from_active(
                    active_session,
                    "Desktop revoked the trusted device while its reusable session was active.",
                    now_ms,
                ));
            }
            inner.active_session = None;
        }
        let selection = resolve_pairing_ip_selection(&config, &inner.pairing_ip_candidates)?;
        inner.snapshot_at(&config, &tls_material, now_ms, selection)
    }

    fn ensure_trusted_device_active_at(
        &self,
        pairing_id: &str,
        device_id: &str,
        now_ms: u64,
    ) -> Result<(), PairingError> {
        let pairing_id = parse_uuid(pairing_id)?;
        let device_id = parse_uuid(device_id)?;
        let inner = self.lock()?;
        let mut paired_devices = inner.paired_devices_store.load_or_default()?;
        let record = paired_devices
            .devices
            .iter_mut()
            .find(|record| record.pairing_id == pairing_id);
        let Some(record) = record else {
            return Err(PairingError::UnknownPairedDevice(pairing_id.to_string()));
        };
        if record.phone_device_id != device_id {
            return Err(PairingError::UnknownPairedDevice(pairing_id.to_string()));
        }
        if record.revoked {
            return Err(PairingError::DeviceRevoked(pairing_id.to_string()));
        }
        record.last_seen_at = now_ms;
        inner.paired_devices_store.save(&paired_devices)?;
        Ok(())
    }

    fn connection_status_at(&self, now_ms: u64) -> Result<ConnectionStatusSnapshot, PairingError> {
        let inner = self.lock()?;
        inner.connection_status_at(now_ms)
    }

    fn settings_snapshot(&self) -> Result<DesktopSettingsSnapshot, PairingError> {
        let inner = self.lock()?;
        inner.settings_snapshot()
    }

    fn automation_register_pair_request_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<AutomationPairRequestOutcome, PairingError> {
        Ok(match self.register_pair_request_at(raw_message, now_ms)? {
            PairRequestOutcome::Pending { request_id, .. } => {
                AutomationPairRequestOutcome::Pending {
                    request_id: request_id.to_string(),
                }
            }
            PairRequestOutcome::Immediate(response_json) => {
                AutomationPairRequestOutcome::Immediate { response_json }
            }
        })
    }

    #[cfg_attr(not(test), allow(dead_code))]
    fn automation_approve_pending_request_with_response_at(
        &self,
        request_id: &str,
        now_ms: u64,
    ) -> Result<AutomationApprovalResult, PairingError> {
        self.approve_pending_request_with_response_at_impl(request_id, now_ms, false)
    }

    fn automation_establish_session_from_hello_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<AutomationSessionResponse, PairingError> {
        let message = match parse_message_json(raw_message) {
            Ok(ProtocolMessage::Hello(message)) => message,
            Ok(other) => {
                return Ok(AutomationSessionResponse {
                    response_json: self.build_transport_error_message(
                        Some(other.metadata().device_id),
                        "Desktop pairing automation only accepts hello at this step.",
                        now_ms,
                    )?,
                    close_after_send: true,
                });
            }
            Err(error) => {
                return Ok(AutomationSessionResponse {
                    response_json: self.build_transport_protocol_error_message(
                        None,
                        &error,
                        "Desktop pairing automation rejected the hello frame",
                        now_ms,
                    )?,
                    close_after_send: true,
                });
            }
        };

        Ok(self
            .establish_session_from_hello_at(message, now_ms)?
            .into())
    }

    fn automation_handle_session_frame_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<AutomationSessionResponse, PairingError> {
        Ok(self.handle_session_frame_at(raw_message, now_ms)?.into())
    }

    fn set_autostart_preference(
        &self,
        enabled: bool,
    ) -> Result<DesktopSettingsSnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.set_autostart_preference(enabled)
    }

    fn dismiss_autostart_prompt(&self) -> Result<DesktopSettingsSnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.dismiss_autostart_prompt()
    }

    fn set_preferred_locale(
        &self,
        preferred_locale: &str,
    ) -> Result<DesktopSettingsSnapshot, PairingError> {
        let mut inner = self.lock()?;
        inner.set_preferred_locale(preferred_locale)
    }

    pub(super) fn build_transport_error_message(
        &self,
        candidate_device_id: Option<CanonicalUuid>,
        message: &str,
        now_ms: u64,
    ) -> Result<String, PairingError> {
        build_error_message(
            generated_error_device_id(candidate_device_id),
            ErrorCode::ProtocolInvalidMessage,
            message,
            false,
            now_ms,
        )
    }

    pub(super) fn build_transport_protocol_error_message(
        &self,
        candidate_device_id: Option<CanonicalUuid>,
        error: &ProtocolError,
        context: &str,
        now_ms: u64,
    ) -> Result<String, PairingError> {
        let descriptor = describe_transport_protocol_error(error, context);
        build_error_message(
            generated_error_device_id(candidate_device_id),
            descriptor.code,
            &descriptor.message,
            descriptor.retryable,
            now_ms,
        )
    }

    pub(super) fn establish_session_from_hello_at(
        &self,
        message: HelloMessage,
        now_ms: u64,
    ) -> Result<SessionResponse, PairingError> {
        let mut inner = self.lock()?;
        let config = inner.config_store.load_or_create()?;
        if timestamp_has_skew(message.ts, now_ms) {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::ProtocolTimestampSkew,
                    "Desktop rejected hello because the timestamp was outside the allowed window.",
                    true,
                    now_ms,
                )?,
                close_after_send: true,
            });
        }
        if message.seq != 1 {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::ProtocolSeqMismatch,
                    "Desktop hello must start with seq 1 for a fresh reusable session.",
                    true,
                    now_ms,
                )?,
                close_after_send: true,
            });
        }

        let mut paired_devices = inner.paired_devices_store.load_or_default()?;
        let trusted_device = paired_devices.devices.iter_mut().find(|record| {
            record.pairing_id == message.payload.pairing_id
                && record.phone_device_id == message.device_id
        });
        let Some(trusted_device) = trusted_device else {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::AuthPairingNotFound,
                    "Desktop does not recognize this pairing_id/device_id combination.",
                    false,
                    now_ms,
                )?,
                close_after_send: true,
            });
        };
        if trusted_device.revoked {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::AuthDeviceRevoked,
                    "Desktop revoked this trusted device. Pair again before reconnecting.",
                    false,
                    now_ms,
                )?,
                close_after_send: true,
            });
        }

        if let Some(failure) = evaluate_hello_compatibility(&message, &trusted_device.phone_name) {
            let HelloCompatibilityFailure {
                code,
                response_message,
                failure_note,
                retryable,
            } = failure;
            inner.last_connection_failure = Some(ConnectionFailure::for_trusted_device(
                trusted_device.pairing_id,
                trusted_device.phone_device_id,
                trusted_device.phone_name.clone(),
                failure_note,
                now_ms,
            ));
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    code,
                    &response_message,
                    retryable,
                    now_ms,
                )?,
                close_after_send: true,
            });
        }

        trusted_device.last_seen_at = now_ms;
        let trusted_phone_name = trusted_device.phone_name.clone();
        let pairing_id = trusted_device.pairing_id;
        inner.paired_devices_store.save(&paired_devices)?;

        inner.active_session = Some(ActiveSession::new(
            pairing_id,
            message.device_id,
            trusted_phone_name,
            message.session_id,
            now_ms,
        ));
        inner.last_connection_failure = None;

        Ok(SessionResponse {
            response_json: build_hello_ack_message(message.session_id, config.pc_id, now_ms)?,
            close_after_send: false,
        })
    }

    pub(super) fn handle_session_frame_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<SessionResponse, PairingError> {
        let message = match parse_message_json(raw_message) {
            Ok(ProtocolMessage::InsertText(message)) => message,
            Ok(other) => {
                return Ok(SessionResponse {
                    response_json: self.build_transport_error_message(
                        Some(other.metadata().device_id),
                        "Trusted sessions only accept insert_text after hello_ack.",
                        now_ms,
                    )?,
                    close_after_send: true,
                });
            }
            Err(error) => {
                return Ok(SessionResponse {
                    response_json: self.build_transport_protocol_error_message(
                        None,
                        &error,
                        "Desktop session rejected the message",
                        now_ms,
                    )?,
                    close_after_send: true,
                });
            }
        };

        self.handle_insert_text_at(message, now_ms)
    }

    pub(super) fn mark_session_closed_at(
        &self,
        session_id: CanonicalUuid,
        note: &str,
        now_ms: u64,
    ) -> Result<(), PairingError> {
        let mut inner = self.lock()?;
        let Some(active_session) = inner.active_session.as_ref() else {
            return Ok(());
        };
        if active_session.session_id != session_id {
            return Ok(());
        }

        let failure = ConnectionFailure::from_active(active_session, note, now_ms);
        inner.active_session = None;
        inner.last_connection_failure = Some(failure);
        Ok(())
    }

    pub(super) fn register_pair_request_at(
        &self,
        raw_message: &str,
        now_ms: u64,
    ) -> Result<PairRequestOutcome, PairingError> {
        let message = match parse_message_json(raw_message) {
            Ok(ProtocolMessage::PairRequest(message)) => message,
            Ok(other) => {
                return Ok(PairRequestOutcome::Immediate(build_error_message(
                    generated_error_device_id(Some(other.metadata().device_id)),
                    ErrorCode::ProtocolInvalidMessage,
                    "Desktop pairing only accepts pair_request messages on /ws.",
                    false,
                    now_ms,
                )?));
            }
            Err(error) => {
                return Ok(PairRequestOutcome::Immediate(build_error_message(
                    generated_error_device_id(None),
                    ErrorCode::ProtocolInvalidMessage,
                    &format!("Desktop pairing rejected the message: {error}"),
                    false,
                    now_ms,
                )?));
            }
        };

        let mut inner = self.lock()?;
        let pending_duplicate = inner
            .pending_requests
            .iter()
            .any(|pending| pending.request_id == message.id);
        if pending_duplicate {
            return Ok(PairRequestOutcome::Immediate(build_error_message(
                message.device_id,
                ErrorCode::ProtocolInvalidMessage,
                "Pair request is already pending approval on the desktop.",
                false,
                now_ms,
            )?));
        }

        let session = inner
            .session
            .as_mut()
            .ok_or(PairingError::InvalidPairToken)?;
        if session.is_expired(now_ms) {
            return Ok(PairRequestOutcome::Immediate(build_error_message(
                message.device_id,
                ErrorCode::PairTokenExpired,
                "Desktop pairing token expired. Refresh the QR code and scan again.",
                false,
                now_ms,
            )?));
        }
        if session.consumed
            || session.payload.pair_token != message.payload.pair_token
            || session.payload.challenge != message.payload.challenge
        {
            return Ok(PairRequestOutcome::Immediate(build_error_message(
                message.device_id,
                ErrorCode::PairTokenInvalid,
                "Desktop pairing token was invalid or already used.",
                false,
                now_ms,
            )?));
        }
        session.consumed = true;
        let (response_tx, response_rx) = oneshot::channel();
        inner.pending_requests.push(PendingPairRequest {
            request_id: message.id,
            device_id: message.device_id,
            phone_name: message.payload.phone_name,
            phone_pubkey: message.payload.phone_pubkey,
            app_version: message.payload.app_version,
            received_at: now_ms,
            response_tx: Some(response_tx),
        });

        Ok(PairRequestOutcome::Pending {
            request_id: message.id,
            response_rx,
        })
    }

    fn handle_insert_text_at(
        &self,
        message: InsertTextMessage,
        now_ms: u64,
    ) -> Result<SessionResponse, PairingError> {
        let mut inner = self.lock()?;
        let config = inner.config_store.load_or_create()?;
        if timestamp_has_skew(message.ts, now_ms) {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::ProtocolTimestampSkew,
                    "Desktop rejected insert_text because the timestamp was outside the allowed window.",
                    true,
                    now_ms,
                )?,
                close_after_send: false,
            });
        }

        let mut paired_devices = inner.paired_devices_store.load_or_default()?;
        let Some(active_session) = inner.active_session.as_ref() else {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::AuthPairingNotFound,
                    "Desktop has no active reusable session for this device.",
                    false,
                    now_ms,
                )?,
                close_after_send: true,
            });
        };

        let active_pairing_id = active_session.pairing_id;
        let active_device_id = active_session.device_id;
        let active_next_client_seq = active_session.next_client_seq;
        let active_next_server_seq = active_session.next_server_seq;
        let active_probe_verified = active_session.probe_verified;

        if active_session.session_id != message.session_id
            || active_session.device_id != message.device_id
        {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::ProtocolSeqMismatch,
                    "Desktop rejected the message because the reusable session is stale or superseded.",
                    false,
                    now_ms,
                )?,
                close_after_send: true,
            });
        }

        let trusted_device = paired_devices.devices.iter_mut().find(|record| {
            record.pairing_id == active_pairing_id && record.phone_device_id == active_device_id
        });
        let Some(trusted_device) = trusted_device else {
            let failure = ConnectionFailure::from_active(
                active_session,
                "Desktop could not find the trusted device backing this session anymore.",
                now_ms,
            );
            inner.last_connection_failure = Some(failure);
            inner.active_session = None;
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::AuthPairingNotFound,
                    "Desktop lost the trust record for this reusable session.",
                    false,
                    now_ms,
                )?,
                close_after_send: true,
            });
        };
        if trusted_device.revoked {
            let failure = ConnectionFailure::from_active(
                active_session,
                "Desktop revoked the trusted device while the reusable session was open.",
                now_ms,
            );
            inner.last_connection_failure = Some(failure);
            inner.active_session = None;
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::AuthDeviceRevoked,
                    "Desktop revoked this trusted device. Pair again before sending bridge traffic.",
                    false,
                    now_ms,
                )?,
                close_after_send: true,
            });
        }

        if let Some(cached) = active_session.cached_response(message.id) {
            return Ok(SessionResponse {
                response_json: cached.to_owned(),
                close_after_send: false,
            });
        }

        if message.seq != active_next_client_seq {
            return Ok(SessionResponse {
                response_json: build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    ErrorCode::ProtocolSeqMismatch,
                    &format!(
                        "Desktop expected client seq {} for the active reusable session.",
                        active_next_client_seq
                    ),
                    true,
                    now_ms,
                )?,
                close_after_send: false,
            });
        }

        if !active_probe_verified && message.payload.text != BRIDGE_PROBE_TEXT {
            let response_json = build_session_error_message(
                message.session_id,
                message.seq,
                message.device_id,
                ErrorCode::CapabilityNotSupported,
                "Desktop requires the reusable-session probe before text delivery begins.",
                true,
                now_ms,
            )?;
            let active_session = inner
                .active_session
                .as_mut()
                .expect("active session should still be present");
            active_session.cache_response(message.id, response_json.clone());
            active_session.mark_message_responded(now_ms);
            return Ok(SessionResponse {
                response_json,
                close_after_send: false,
            });
        }

        if message.payload.text != BRIDGE_PROBE_TEXT {
            let result = inner.delivery_service.deliver(DeliveryRequest {
                request_id: message.id,
                text: message.payload.text.clone(),
                protocol_mode: message.payload.mode,
                target: message.payload.target,
                desktop_mode: config.delivery_mode,
            });
            inner.record_delivery_diagnostics(
                &result,
                &message,
                config.delivery_mode,
                &active_pairing_id,
                now_ms,
            );
            trusted_device.last_seen_at = now_ms;
            inner.paired_devices_store.save(&paired_devices)?;

            let response_json = match DeliveryService::protocol_disposition_for(&result) {
                DeliveryProtocolDisposition::Ack => build_ack_message(
                    message.session_id,
                    config.pc_id,
                    active_next_server_seq,
                    message.seq,
                    message.id,
                    now_ms,
                )?,
                DeliveryProtocolDisposition::Error {
                    code,
                    message: error_message,
                } => build_session_error_message(
                    message.session_id,
                    message.seq,
                    message.device_id,
                    code,
                    &error_message,
                    true,
                    now_ms,
                )?,
            };

            let active_session = inner
                .active_session
                .as_mut()
                .expect("active session should still be present");
            active_session.cache_response(message.id, response_json.clone());
            active_session.mark_message_responded(now_ms);
            return Ok(SessionResponse {
                response_json,
                close_after_send: false,
            });
        }

        let response_json = build_ack_message(
            message.session_id,
            config.pc_id,
            active_next_server_seq,
            message.seq,
            message.id,
            now_ms,
        )?;
        let active_session = inner
            .active_session
            .as_mut()
            .expect("active session should still be present");
        active_session.cache_response(message.id, response_json.clone());
        active_session.mark_probe_acknowledged(message.seq, now_ms);
        trusted_device.last_seen_at = now_ms;
        inner.paired_devices_store.save(&paired_devices)?;

        Ok(SessionResponse {
            response_json,
            close_after_send: false,
        })
    }
}

impl PairingServiceInner {
    fn ensure_pairing_entry_at(
        &mut self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let config = self.config_store.load_or_create()?;
        let tls_material = self.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&self.pairing_ip_candidates),
            now_ms,
        )?;
        let selection = resolve_pairing_ip_selection(&config, &self.pairing_ip_candidates)?;

        if self
            .session
            .as_ref()
            .is_none_or(|session| session.payload.endpoint != selection.endpoint)
        {
            self.session = Some(create_pairing_session(
                &config,
                &tls_material,
                selection.selected.ip,
                now_ms,
            )?);
        }

        self.snapshot_at(&config, &tls_material, now_ms, selection)
    }

    fn refresh_pairing_entry_at(
        &mut self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let config = self.config_store.load_or_create()?;
        let tls_material = self.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&self.pairing_ip_candidates),
            now_ms,
        )?;
        let selection = resolve_pairing_ip_selection(&config, &self.pairing_ip_candidates)?;
        self.session = Some(create_pairing_session(
            &config,
            &tls_material,
            selection.selected.ip,
            now_ms,
        )?);

        self.snapshot_at(&config, &tls_material, now_ms, selection)
    }

    fn clear_retained_recovery_text_at(
        &mut self,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let config = self.config_store.load_or_create()?;
        let tls_material = self.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&self.pairing_ip_candidates),
            now_ms,
        )?;
        self.delivery_service.clear_retained_recovery_text();
        let selection = resolve_pairing_ip_selection(&config, &self.pairing_ip_candidates)?;
        self.snapshot_at(&config, &tls_material, now_ms, selection)
    }

    fn consume_pair_token_at(
        &mut self,
        pair_token: &str,
        now_ms: u64,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let config = self.config_store.load_or_create()?;
        let tls_material = self.tls_store.load_or_create(
            &config.pc_name,
            &collect_private_ipv4s(&self.pairing_ip_candidates),
            now_ms,
        )?;
        let selection = resolve_pairing_ip_selection(&config, &self.pairing_ip_candidates)?;
        let session = self
            .session
            .as_mut()
            .ok_or(PairingError::StateUnavailable)?;
        if session.is_expired(now_ms)
            || session.payload.pair_token != pair_token
            || session.consumed
        {
            return Err(PairingError::InvalidPairToken);
        }
        session.consumed = true;
        self.snapshot_at(&config, &tls_material, now_ms, selection)
    }

    fn snapshot_at(
        &self,
        config: &DesktopConfig,
        tls_material: &DesktopTlsMaterial,
        now_ms: u64,
        selection: PairingIpSelection<'_>,
    ) -> Result<PairingEntrySnapshot, PairingError> {
        let session = self
            .session
            .as_ref()
            .ok_or(PairingError::StateUnavailable)?;
        let paired_devices = self.paired_devices_store.load_or_default()?;
        let delivery = self.delivery_service.snapshot(config.delivery_mode);
        let connection = build_connection_status_snapshot(
            self.active_session.as_ref(),
            self.last_connection_failure.as_ref(),
            &paired_devices.devices,
        );

        Ok(build_snapshot(
            config,
            tls_material,
            session,
            now_ms,
            selection,
            delivery,
            connection,
            SnapshotCollections {
                cert_directory: self.tls_store.paths().certs_dir().display().to_string(),
                trusted_devices_path: self.paired_devices_store.path().display().to_string(),
                pending_requests: self
                    .pending_requests
                    .iter()
                    .map(PendingPairRequest::to_snapshot)
                    .collect(),
                trusted_devices: paired_devices
                    .devices
                    .iter()
                    .map(TrustedDeviceSnapshot::from)
                    .collect(),
            },
        ))
    }

    fn connection_status_at(&self, _now_ms: u64) -> Result<ConnectionStatusSnapshot, PairingError> {
        let paired_devices = self.paired_devices_store.load_or_default()?;
        Ok(build_connection_status_snapshot(
            self.active_session.as_ref(),
            self.last_connection_failure.as_ref(),
            &paired_devices.devices,
        ))
    }

    fn settings_snapshot(&self) -> Result<DesktopSettingsSnapshot, PairingError> {
        let config = self.config_store.load_or_create()?;
        let paired_devices = self.paired_devices_store.load_or_default()?;
        Ok(build_settings_snapshot(&config, &paired_devices.devices))
    }

    fn set_autostart_preference(
        &mut self,
        enabled: bool,
    ) -> Result<DesktopSettingsSnapshot, PairingError> {
        let config = self.config_store.record_autostart_preference(enabled)?;
        let paired_devices = self.paired_devices_store.load_or_default()?;
        Ok(build_settings_snapshot(&config, &paired_devices.devices))
    }

    fn dismiss_autostart_prompt(&mut self) -> Result<DesktopSettingsSnapshot, PairingError> {
        let config = self.config_store.dismiss_autostart_prompt()?;
        let paired_devices = self.paired_devices_store.load_or_default()?;
        Ok(build_settings_snapshot(&config, &paired_devices.devices))
    }

    fn set_preferred_locale(
        &mut self,
        preferred_locale: &str,
    ) -> Result<DesktopSettingsSnapshot, PairingError> {
        let config = self.config_store.set_preferred_locale(preferred_locale)?;
        let paired_devices = self.paired_devices_store.load_or_default()?;
        Ok(build_settings_snapshot(&config, &paired_devices.devices))
    }

    fn record_delivery_diagnostics(
        &mut self,
        result: &DeliveryResult,
        request: &InsertTextMessage,
        desktop_mode: DesktopDeliveryMode,
        pairing_id: &CanonicalUuid,
        recorded_at: u64,
    ) {
        let summary = DeliveryService::recent_summary_for(result);
        let record = DiagnosticsRecord {
            recorded_at,
            request_id: summary.request_id.to_owned(),
            processing_path: processing_path_label(result).to_owned(),
            status: summary.status,
            status_label: summary.status_label.to_owned(),
            headline: summary.headline.to_owned(),
            detail: summary.detail.to_owned(),
            next_action: summary.next_action.to_owned(),
            method_label: summary.method_label.to_owned(),
            failure_label: summary.failure_label.to_owned(),
            latency_label: summary.latency_label.to_owned(),
            latency_ms: result.latency_ms,
            diagnostic_family: summary.diagnostic_family,
            error_code_name: summary.error_code_name,
        };
        let payload = serde_json::json!({
            "text": request.payload.text.clone(),
            "protocol_mode": &request.payload.mode,
            "target": &request.payload.target,
            "desktop_mode": desktop_mode,
        });
        self.diagnostics.record(
            record,
            DiagnosticsLogContext {
                session_id: Some(request.session_id.to_string()),
                pairing_id: Some(pairing_id.to_string()),
                device_id: Some(request.device_id.to_string()),
            },
            payload,
        );
    }

    fn diagnostics_snapshot(&self) -> DiagnosticsSnapshot {
        self.diagnostics.snapshot()
    }

    fn export_diagnostics_at(
        &mut self,
        now_ms: u64,
    ) -> Result<DiagnosticsExportResult, PairingError> {
        let config = self.config_store.load_or_create()?;
        let paired_devices = self.paired_devices_store.load_or_default()?;
        let connection = build_connection_status_snapshot(
            self.active_session.as_ref(),
            self.last_connection_failure.as_ref(),
            &paired_devices.devices,
        );
        let trusted_device_count = paired_devices
            .devices
            .iter()
            .filter(|record| !record.revoked)
            .count();
        let environment = DiagnosticsExportEnvironment {
            app_name: "VoiceInputBridge".to_owned(),
            app_version: env!("CARGO_PKG_VERSION").to_owned(),
            platform_os: std::env::consts::OS.to_owned(),
            platform_arch: std::env::consts::ARCH.to_owned(),
            pc_id: config.pc_id.to_string(),
            pc_name: config.pc_name.clone(),
            delivery_mode: delivery_mode_name(config.delivery_mode).to_owned(),
            connection_state: connection_state_name(connection.state).to_owned(),
            connection_note: connection.note,
            trusted_device_count,
        };

        Ok(self.diagnostics.export_package_at(now_ms, environment)?)
    }

    fn enhanced_diagnostics_status_at(
        &mut self,
        now_ms: u64,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        Ok(self.diagnostics.enhanced_status_at(now_ms)?)
    }

    fn enable_enhanced_diagnostics_at(
        &mut self,
        now_ms: u64,
        requested_hours: Option<u8>,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        Ok(self
            .diagnostics
            .enable_enhanced_mode_at(now_ms, requested_hours)?)
    }

    fn disable_enhanced_diagnostics_at(
        &mut self,
        now_ms: u64,
    ) -> Result<EnhancedDiagnosticsStatus, PairingError> {
        Ok(self.diagnostics.disable_enhanced_mode_at(now_ms)?)
    }
}

impl PairingSession {
    fn state_at(&self, now_ms: u64) -> PairingEntryState {
        if self.consumed {
            PairingEntryState::Consumed
        } else if self.is_expired(now_ms) {
            PairingEntryState::Expired
        } else {
            PairingEntryState::Ready
        }
    }

    fn is_expired(&self, now_ms: u64) -> bool {
        now_ms >= self.payload.expires_at
    }
}

impl PendingPairRequest {
    fn to_snapshot(&self) -> PendingPairRequestSnapshot {
        PendingPairRequestSnapshot {
            request_id: self.request_id.to_string(),
            device_id: self.device_id.to_string(),
            phone_name: self.phone_name.clone(),
            app_version: self.app_version.clone(),
            received_at: self.received_at,
        }
    }
}

fn processing_path_label(result: &DeliveryResult) -> &'static str {
    match result.user_visible_status {
        input::UserVisibleStatus::Delivered => "unicode",
        input::UserVisibleStatus::ClipboardFallback => "clipboard_fallback",
        input::UserVisibleStatus::ClipboardOnly => "clipboard_only",
        input::UserVisibleStatus::LimitedTarget => "limited_target",
        input::UserVisibleStatus::Failed => "failed",
    }
}

fn delivery_mode_name(mode: DesktopDeliveryMode) -> &'static str {
    match mode {
        DesktopDeliveryMode::Automatic => "automatic",
        DesktopDeliveryMode::ClipboardOnly => "clipboard_only",
    }
}

fn connection_state_name(state: ConnectionState) -> &'static str {
    match state {
        ConnectionState::Unpaired => "unpaired",
        ConnectionState::Connecting => "connecting",
        ConnectionState::Connected => "connected",
        ConnectionState::Failed => "failed",
    }
}

impl From<&PairedDeviceRecord> for TrustedDeviceSnapshot {
    fn from(value: &PairedDeviceRecord) -> Self {
        Self {
            pairing_id: value.pairing_id.to_string(),
            device_id: value.phone_device_id.to_string(),
            display_name: value.display_name.clone(),
            phone_name: value.phone_name.clone(),
            app_version: value.app_version.clone(),
            trust_state: if value.revoked {
                TrustedDeviceState::Revoked
            } else {
                TrustedDeviceState::Trusted
            },
            paired_at: value.paired_at,
            last_seen_at: value.last_seen_at,
            revoked_at: value.revoked_at,
        }
    }
}

impl From<&PairingIpv4Candidate> for PairingIpv4CandidateSnapshot {
    fn from(value: &PairingIpv4Candidate) -> Self {
        Self {
            ip: value.ip.to_string(),
            interface_name: value.interface_name.clone(),
            interface_alias: value.interface_alias.clone(),
            is_virtual: value.is_virtual,
            is_tunnel_or_vpn: value.is_tunnel_or_vpn,
            is_loopback_like: value.is_loopback_like,
            priority_score: value.priority_score,
            priority_label: value.priority_label().to_owned(),
        }
    }
}

fn collect_private_ipv4s(candidates: &[PairingIpv4Candidate]) -> Vec<Ipv4Addr> {
    candidates.iter().map(|candidate| candidate.ip).collect()
}

fn pairing_endpoint_for(ipv4: Ipv4Addr) -> String {
    format!("wss://{ipv4}:{PAIRING_ENDPOINT_PORT}{PAIRING_ENDPOINT_PATH}")
}

fn resolve_pairing_ip_selection<'a>(
    config: &DesktopConfig,
    candidates: &'a [PairingIpv4Candidate],
) -> Result<PairingIpSelection<'a>, PairingError> {
    let recommended = candidates.first().ok_or(PairingError::NoPrivateIpv4)?;
    let preferred_ip = config
        .preferred_pairing_ipv4
        .as_deref()
        .and_then(|raw| raw.parse::<Ipv4Addr>().ok());
    let (selected, source, note) = if let Some(preferred_ip) = preferred_ip {
        if let Some(candidate) = candidates
            .iter()
            .find(|candidate| candidate.ip == preferred_ip)
        {
            (candidate, PairingIpv4SelectionSource::UserSelected, None)
        } else {
            (
                recommended,
                PairingIpv4SelectionSource::Recommended,
                Some(format!(
                    "Preferred IP {preferred_ip} is no longer available. Falling back to the recommended network."
                )),
            )
        }
    } else {
        (recommended, PairingIpv4SelectionSource::Recommended, None)
    };

    Ok(PairingIpSelection {
        candidates,
        recommended,
        selected,
        source,
        note,
        endpoint: pairing_endpoint_for(selected.ip),
    })
}

fn create_pairing_session(
    config: &DesktopConfig,
    tls_material: &DesktopTlsMaterial,
    selected_ip: Ipv4Addr,
    now_ms: u64,
) -> Result<PairingSession, PairingError> {
    let payload = QrPayload {
        v: protocol::PROTOCOL_VERSION,
        pc_id: config.pc_id,
        pc_name: config.pc_name.clone(),
        endpoint: pairing_endpoint_for(selected_ip),
        tls_spki_sha256: tls_material.tls_spki_sha256.clone(),
        pair_token: Uuid::new_v4().simple().to_string(),
        expires_at: now_ms + PAIRING_TOKEN_TTL_MS,
        cap: Capability::ALL.to_vec(),
        challenge: Uuid::new_v4().simple().to_string(),
    };

    let qr_payload_json = serde_json::to_string(&payload)
        .map_err(|error| PairingError::InvalidProtocolContract(error.to_string()))?;
    parse_qr_payload_json(&qr_payload_json)
        .map_err(|error| PairingError::InvalidProtocolContract(error.to_string()))?;

    Ok(PairingSession {
        payload,
        qr_payload_json,
        consumed: false,
    })
}

fn build_snapshot(
    config: &DesktopConfig,
    tls_material: &DesktopTlsMaterial,
    session: &PairingSession,
    now_ms: u64,
    selection: PairingIpSelection<'_>,
    delivery: DeliveryOverviewSnapshot,
    connection: ConnectionStatusSnapshot,
    mut collections: SnapshotCollections,
) -> PairingEntrySnapshot {
    let state = session.state_at(now_ms);
    let refresh_required = state != PairingEntryState::Ready;
    let refresh_reason = match state {
        PairingEntryState::Ready => None,
        PairingEntryState::Expired => {
            Some("Pairing QR expired. Refresh to generate a new one-time token.".to_owned())
        }
        PairingEntryState::Consumed => Some(
            "Pairing QR has already been used. Refresh before another phone can pair.".to_owned(),
        ),
    };
    collections
        .trusted_devices
        .sort_by(|left, right| right.last_seen_at.cmp(&left.last_seen_at));

    PairingEntrySnapshot {
        state,
        refresh_required,
        refresh_reason,
        pc_id: config.pc_id.to_string(),
        pc_name: config.pc_name.clone(),
        endpoint: if state == PairingEntryState::Ready {
            Some(session.payload.endpoint.clone())
        } else {
            None
        },
        selected_ipv4: Some(selection.selected.ip.to_string()),
        recommended_ipv4: Some(selection.recommended.ip.to_string()),
        selected_source: selection.source,
        selection_note: selection.note,
        ip_candidates: selection
            .candidates
            .iter()
            .map(PairingIpv4CandidateSnapshot::from)
            .collect(),
        tls_spki_sha256: Some(tls_material.tls_spki_sha256.clone()),
        expires_at: Some(session.payload.expires_at),
        expires_in_seconds: if state == PairingEntryState::Ready {
            Some(
                session
                    .payload
                    .expires_at
                    .saturating_sub(now_ms)
                    .div_ceil(1000),
            )
        } else {
            Some(0)
        },
        certificate_status: tls_material.status,
        qr_payload_json: if state == PairingEntryState::Ready {
            Some(session.qr_payload_json.clone())
        } else {
            None
        },
        certificate_note: match tls_material.status {
            CertificateStatus::Generated => {
                "Generated local TLS material for first-time pairing.".to_owned()
            }
            CertificateStatus::Existing => {
                "Reusing existing local TLS material from the approved cert directory.".to_owned()
            }
        },
        cert_directory: collections.cert_directory,
        delivery,
        connection,
        pending_requests: collections.pending_requests,
        trusted_devices: collections.trusted_devices,
        trusted_devices_path: collections.trusted_devices_path,
    }
}

fn build_connection_status_snapshot(
    active_session: Option<&ActiveSession>,
    last_connection_failure: Option<&ConnectionFailure>,
    paired_devices: &[PairedDeviceRecord],
) -> ConnectionStatusSnapshot {
    if let Some(active_session) = active_session {
        return ConnectionStatusSnapshot::from_active(active_session);
    }
    if let Some(last_connection_failure) = last_connection_failure {
        return ConnectionStatusSnapshot::failed(last_connection_failure);
    }

    let has_trusted_devices = paired_devices.iter().any(|record| !record.revoked);
    if has_trusted_devices {
        ConnectionStatusSnapshot::unpaired(
            "A trusted device is stored. Open Android to re-establish the reusable bridge."
                .to_owned(),
        )
    } else {
        ConnectionStatusSnapshot::unpaired(
            "No trusted device is connected yet. Pair from Android before the bridge can reconnect."
                .to_owned(),
        )
    }
}

fn build_settings_snapshot(
    config: &DesktopConfig,
    paired_devices: &[PairedDeviceRecord],
) -> DesktopSettingsSnapshot {
    let trusted_device_count = paired_devices
        .iter()
        .filter(|record| !record.revoked)
        .count();

    DesktopSettingsSnapshot {
        pc_id: config.pc_id.to_string(),
        pc_name: config.pc_name.clone(),
        delivery_mode: config.delivery_mode,
        preferred_locale: config.preferred_locale.clone(),
        autostart_preference: config.autostart_preference,
        autostart_prompt_dismissed: config.autostart_prompt_dismissed,
        should_prompt_for_autostart: trusted_device_count > 0
            && config.autostart_preference.is_none()
            && !config.autostart_prompt_dismissed,
        trusted_device_count,
    }
}

fn take_pending_request(
    pending_requests: &mut Vec<PendingPairRequest>,
    request_id: CanonicalUuid,
) -> Option<PendingPairRequest> {
    let index = pending_requests
        .iter()
        .position(|pending| pending.request_id == request_id)?;
    Some(pending_requests.remove(index))
}

fn build_pair_accept_message(
    device_id: CanonicalUuid,
    pairing_id: CanonicalUuid,
    pc_pubkey: &str,
    now_ms: u64,
) -> Result<String, PairingError> {
    let message = PairAcceptMessage {
        v: protocol::PROTOCOL_VERSION,
        kind: MessageType::PairAccept,
        id: new_canonical_uuid()?,
        ts: now_ms,
        device_id,
        payload: PairAcceptPayload {
            pairing_id,
            pc_pubkey: pc_pubkey.to_owned(),
            server_time: now_ms,
            policy: PairAcceptPolicy {
                max_text_chars: MAX_TEXT_CHARS,
            },
        },
        sig: String::new(),
    };

    serde_json::to_string(&ProtocolMessage::PairAccept(message))
        .map_err(|error| PairingError::InvalidPairingMessage(error.to_string()))
}

fn describe_transport_protocol_error(
    error: &ProtocolError,
    context: &str,
) -> TransportErrorDescriptor {
    match error {
        ProtocolError::Validation(ValidationError::UnsupportedVersion(found)) => {
            TransportErrorDescriptor {
                code: ErrorCode::ProtocolVersionUnsupported,
                message: format!(
                    "Desktop only supports protocol v{PROTOCOL_VERSION}. Received v{found}. Update the app or desktop and reconnect."
                ),
                retryable: false,
            }
        }
        _ => TransportErrorDescriptor {
            code: ErrorCode::ProtocolInvalidMessage,
            message: format!("{context}: {error}"),
            retryable: false,
        },
    }
}

fn evaluate_hello_compatibility(
    message: &HelloMessage,
    phone_name: &str,
) -> Option<HelloCompatibilityFailure> {
    let missing_client_caps = Capability::ALL
        .iter()
        .copied()
        .filter(|capability| !message.payload.client_caps.contains(capability))
        .map(Capability::as_str)
        .collect::<Vec<_>>();
    if !missing_client_caps.is_empty() {
        let required = missing_client_caps.join(", ");
        return Some(HelloCompatibilityFailure {
            code: ErrorCode::CapabilityNotSupported,
            response_message: format!(
                "Desktop requires the {required} capability for reusable sessions. Update the app and reconnect."
            ),
            failure_note: format!(
                "{phone_name} needs a newer app build before this desktop can reopen the reusable session."
            ),
            retryable: false,
        });
    }

    let unsupported_required_caps = message
        .payload
        .required_server_caps
        .iter()
        .filter(|capability| !Capability::supports_label(capability))
        .cloned()
        .collect::<Vec<_>>();
    if !unsupported_required_caps.is_empty() {
        let unsupported = unsupported_required_caps.join(", ");
        return Some(HelloCompatibilityFailure {
            code: ErrorCode::CapabilityNotSupported,
            response_message: format!(
                "Desktop does not support the requested capabilities: {unsupported}. Update the app or desktop and reconnect."
            ),
            failure_note: format!(
                "{phone_name} requested desktop features this build does not support yet. Update the app or desktop and reconnect."
            ),
            retryable: false,
        });
    }

    None
}

fn build_error_message(
    device_id: CanonicalUuid,
    code: ErrorCode,
    message: &str,
    retryable: bool,
    now_ms: u64,
) -> Result<String, PairingError> {
    let error_message = ErrorMessage {
        v: protocol::PROTOCOL_VERSION,
        kind: MessageType::Error,
        id: new_canonical_uuid()?,
        ts: now_ms,
        session_id: None,
        seq: None,
        device_id,
        payload: ErrorPayload {
            code,
            message: message.to_owned(),
            retryable,
        },
        sig: String::new(),
    };

    serde_json::to_string(&ProtocolMessage::Error(error_message))
        .map_err(|error| PairingError::InvalidPairingMessage(error.to_string()))
}

fn generated_error_device_id(candidate: Option<CanonicalUuid>) -> CanonicalUuid {
    candidate.unwrap_or_else(|| {
        CanonicalUuid::parse_str("00000000-0000-4000-8000-000000000000")
            .expect("static error device identifier should be canonical")
    })
}

fn parse_uuid(raw: &str) -> Result<CanonicalUuid, PairingError> {
    CanonicalUuid::parse_str(raw).map_err(|_| PairingError::InvalidUuid(raw.to_owned()))
}

fn new_canonical_uuid() -> Result<CanonicalUuid, PairingError> {
    CanonicalUuid::parse_str(&Uuid::new_v4().to_string())
        .map_err(|_| PairingError::InvalidUuid("generated uuid".to_owned()))
}

fn current_time_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

#[cfg(test)]
mod tests {
    use std::net::Ipv4Addr;
    use std::sync::{Arc, Mutex};

    use input::{
        DeliveryFailureReason, DeliveryMethod, DeliveryRequest, DeliveryResult, DeliveryStrategy,
        DesktopDeliveryMode, NoopDeliveryStrategy, UserVisibleStatus,
    };
    use protocol::ErrorCode;
    use tempfile::tempdir;

    use super::{
        AutomationPairRequestOutcome, PairRequestOutcome, PairingEntryState, PairingError,
        PairingIpv4Candidate, PairingIpv4SelectionSource, PairingService, VoiceInputPaths,
        parse_message_json, parse_qr_payload_json,
    };

    const BASE_TIME_MS: u64 = 1_710_000_000_000;

    #[tokio::test]
    async fn approves_pair_requests_and_persists_trusted_devices() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths.clone(), vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        let qr_payload = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap()).unwrap();
        let request_json = pair_request_json(
            &qr_payload.pair_token,
            &qr_payload.challenge,
            "55555555-5555-4555-8555-555555555555",
            "c26fe4a9-c426-4f6f-8d4e-94f55979e7e1",
            "Android-LAB",
        );

        let outcome = service
            .core
            .register_pair_request_at(&request_json, BASE_TIME_MS + 1_000)
            .unwrap();
        let response_rx = match outcome {
            PairRequestOutcome::Pending { response_rx, .. } => response_rx,
            PairRequestOutcome::Immediate(_) => panic!("pair_request should require approval"),
        };

        let pending = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 1_100)
            .unwrap();
        assert_eq!(pending.state, PairingEntryState::Consumed);
        assert_eq!(pending.pending_requests.len(), 1);
        assert_eq!(pending.pending_requests[0].phone_name, "Android-LAB");

        let approved_snapshot = service
            .approve_pending_request_at(
                &pending.pending_requests[0].request_id,
                BASE_TIME_MS + 2_000,
            )
            .unwrap();
        assert!(approved_snapshot.pending_requests.is_empty());
        assert_eq!(approved_snapshot.trusted_devices.len(), 1);
        assert_eq!(
            approved_snapshot.trusted_devices[0].phone_name,
            "Android-LAB"
        );
        assert_eq!(
            approved_snapshot.trusted_devices[0].trust_state,
            super::TrustedDeviceState::Trusted
        );

        let response_json = response_rx.await.unwrap();
        let response = parse_message_json(&response_json).unwrap();
        let protocol::ProtocolMessage::PairAccept(pair_accept) = response else {
            panic!("approval should emit pair_accept");
        };
        assert_eq!(
            pair_accept.device_id.to_string(),
            "c26fe4a9-c426-4f6f-8d4e-94f55979e7e1"
        );
        assert_eq!(pair_accept.payload.policy.max_text_chars, 4_000);

        service
            .ensure_trusted_device_active_at(
                &pair_accept.payload.pairing_id.to_string(),
                "c26fe4a9-c426-4f6f-8d4e-94f55979e7e1",
                BASE_TIME_MS + 2_100,
            )
            .unwrap();

        let revoked_snapshot = service
            .revoke_trusted_device_at(
                &pair_accept.payload.pairing_id.to_string(),
                BASE_TIME_MS + 3_000,
            )
            .unwrap();
        assert_eq!(
            revoked_snapshot.trusted_devices[0].trust_state,
            super::TrustedDeviceState::Revoked
        );
        assert!(matches!(
            service.ensure_trusted_device_active_at(
                &pair_accept.payload.pairing_id.to_string(),
                "c26fe4a9-c426-4f6f-8d4e-94f55979e7e1",
                BASE_TIME_MS + 4_000,
            ),
            Err(PairingError::DeviceRevoked(_))
        ));

        assert!(paths.state_dir().join("paired_devices.json").exists());
    }

    #[tokio::test]
    async fn rejects_pair_requests_with_stable_protocol_error() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        let qr_payload = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap()).unwrap();
        let request_json = pair_request_json(
            &qr_payload.pair_token,
            &qr_payload.challenge,
            "66666666-6666-4666-8666-666666666666",
            "d6767be1-815c-4d6f-8608-0e6191ceca8a",
            "Android-Desk",
        );

        let outcome = service
            .core
            .register_pair_request_at(&request_json, BASE_TIME_MS + 1_000)
            .unwrap();
        let response_rx = match outcome {
            PairRequestOutcome::Pending { response_rx, .. } => response_rx,
            PairRequestOutcome::Immediate(_) => panic!("pair_request should require approval"),
        };

        let pending = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 1_100)
            .unwrap();
        let snapshot = service
            .reject_pending_request_at(
                &pending.pending_requests[0].request_id,
                BASE_TIME_MS + 2_000,
            )
            .unwrap();
        assert!(snapshot.pending_requests.is_empty());
        assert!(snapshot.trusted_devices.is_empty());

        let response_json = response_rx.await.unwrap();
        let response = parse_message_json(&response_json).unwrap();
        let protocol::ProtocolMessage::Error(error_message) = response else {
            panic!("rejection should emit error");
        };
        assert_eq!(
            error_message.payload.code,
            protocol::ErrorCode::PairUserRejected
        );
    }

    #[tokio::test]
    async fn approval_does_not_persist_trust_if_mobile_channel_is_closed() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths.clone(), vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        let qr_payload = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap()).unwrap();
        let request_json = pair_request_json(
            &qr_payload.pair_token,
            &qr_payload.challenge,
            "77777777-7777-4777-8777-777777777777",
            "7f98f812-a9ec-4478-8d53-7a3fdb2f0977",
            "Android-Transient",
        );

        let outcome = service
            .core
            .register_pair_request_at(&request_json, BASE_TIME_MS + 1_000)
            .unwrap();
        let response_rx = match outcome {
            PairRequestOutcome::Pending { response_rx, .. } => response_rx,
            PairRequestOutcome::Immediate(_) => panic!("pair_request should require approval"),
        };
        drop(response_rx);

        let pending = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 1_100)
            .unwrap();
        assert!(matches!(
            service.approve_pending_request_at(
                &pending.pending_requests[0].request_id,
                BASE_TIME_MS + 2_000,
            ),
            Err(PairingError::PendingRequestClosed)
        ));

        let snapshot = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 2_100)
            .unwrap();
        assert!(snapshot.pending_requests.is_empty());
        assert!(snapshot.trusted_devices.is_empty());

        let persisted =
            std::fs::read_to_string(paths.state_dir().join("paired_devices.json")).unwrap();
        let persisted: serde_json::Value = serde_json::from_str(&persisted).unwrap();
        assert_eq!(persisted["devices"].as_array().unwrap().len(), 0);
    }

    #[test]
    fn automation_pairing_flow_returns_pair_accept_without_live_mobile_channel() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        let qr_payload = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap()).unwrap();
        let request_json = pair_request_json(
            &qr_payload.pair_token,
            &qr_payload.challenge,
            "10101010-1010-4010-8010-101010101010",
            "0b0b0b0b-2222-40b0-80b0-0b0b0b0b0b0b",
            "Android-Automation",
        );

        let outcome = service
            .automation_register_pair_request_at(&request_json, BASE_TIME_MS + 1_000)
            .unwrap();
        let request_id = match outcome {
            AutomationPairRequestOutcome::Pending { request_id } => request_id,
            AutomationPairRequestOutcome::Immediate { response_json } => {
                panic!("automation pair_request unexpectedly short-circuited: {response_json}")
            }
        };

        let approval = service
            .automation_approve_pending_request_with_response_at(&request_id, BASE_TIME_MS + 2_000)
            .unwrap();

        assert!(approval.snapshot.pending_requests.is_empty());
        assert_eq!(approval.snapshot.trusted_devices.len(), 1);
        assert_eq!(
            approval.snapshot.trusted_devices[0].phone_name,
            "Android-Automation"
        );

        let response = parse_message_json(&approval.response_json).unwrap();
        let protocol::ProtocolMessage::PairAccept(pair_accept) = response else {
            panic!("automation approval should emit pair_accept");
        };
        assert_eq!(
            pair_accept.device_id.to_string(),
            "0b0b0b0b-2222-40b0-80b0-0b0b0b0b0b0b"
        );
    }

    #[test]
    fn automation_session_flow_delivers_text_and_records_diagnostics() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let recorded_texts = Arc::new(Mutex::new(Vec::new()));
        let service = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_ipv4(Ipv4Addr::new(
                192, 168, 1, 20,
            ))],
            Arc::new(RecordingStrategy {
                recorded_texts: recorded_texts.clone(),
            }),
        );

        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        let qr_payload = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap()).unwrap();
        let request_json = pair_request_json(
            &qr_payload.pair_token,
            &qr_payload.challenge,
            "20202020-2020-4020-8020-202020202020",
            "1c1c1c1c-3333-41c1-81c1-1c1c1c1c1c1c",
            "Android-Automation",
        );

        let outcome = service
            .automation_register_pair_request_at(&request_json, BASE_TIME_MS + 1_000)
            .unwrap();
        let request_id = match outcome {
            AutomationPairRequestOutcome::Pending { request_id } => request_id,
            AutomationPairRequestOutcome::Immediate { response_json } => {
                panic!("automation pair_request unexpectedly short-circuited: {response_json}")
            }
        };
        let approval = service
            .automation_approve_pending_request_with_response_at(&request_id, BASE_TIME_MS + 2_000)
            .unwrap();
        let pair_accept = match parse_message_json(&approval.response_json).unwrap() {
            protocol::ProtocolMessage::PairAccept(message) => message,
            _ => panic!("automation approval should emit pair_accept"),
        };

        let hello_json = hello_json(
            "30303030-3030-4030-8030-303030303030",
            "40404040-4040-4040-8040-404040404040",
            1,
            "1c1c1c1c-3333-41c1-81c1-1c1c1c1c1c1c",
            &pair_accept.payload.pairing_id.to_string(),
            0,
            BASE_TIME_MS + 3_000,
        );
        let hello_response = service
            .automation_establish_session_from_hello_at(&hello_json, BASE_TIME_MS + 3_000)
            .unwrap();
        assert!(!hello_response.close_after_send);
        let hello_ack = match parse_message_json(&hello_response.response_json).unwrap() {
            protocol::ProtocolMessage::HelloAck(message) => message,
            _ => panic!("automation hello should emit hello_ack"),
        };

        let probe_response = service
            .automation_handle_session_frame_at(
                &probe_insert_text_json(
                    "50505050-5050-4050-8050-505050505050",
                    "40404040-4040-4040-8040-404040404040",
                    hello_ack.payload.seq_start + 1,
                    "1c1c1c1c-3333-41c1-81c1-1c1c1c1c1c1c",
                    BASE_TIME_MS + 3_100,
                ),
                BASE_TIME_MS + 3_100,
            )
            .unwrap();
        assert!(!probe_response.close_after_send);
        let probe_ack = match parse_message_json(&probe_response.response_json).unwrap() {
            protocol::ProtocolMessage::Ack(message) => message,
            _ => panic!("automation probe should emit ack"),
        };
        assert_eq!(probe_ack.payload.ack_seq, 2);

        let insert_text_response = service
            .automation_handle_session_frame_at(
                &insert_text_json(
                    "60606060-6060-4060-8060-606060606060",
                    "40404040-4040-4040-8040-404040404040",
                    probe_ack.payload.ack_seq + 2,
                    "1c1c1c1c-3333-41c1-81c1-1c1c1c1c1c1c",
                    "automation_delivery_text",
                    BASE_TIME_MS + 3_200,
                ),
                BASE_TIME_MS + 3_200,
            )
            .unwrap();
        assert!(!insert_text_response.close_after_send);
        let insert_ack = match parse_message_json(&insert_text_response.response_json).unwrap() {
            protocol::ProtocolMessage::Ack(message) => message,
            _ => panic!("automation insert_text should emit ack"),
        };
        assert_eq!(insert_ack.payload.ack_seq, 4);

        assert_eq!(
            recorded_texts.lock().unwrap().as_slice(),
            ["automation_delivery_text"]
        );

        let snapshot = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 3_201)
            .unwrap();
        let last_result = snapshot.delivery.last_result.as_ref().unwrap();
        assert_eq!(last_result.success_method, Some(DeliveryMethod::Unicode));
        assert_eq!(
            last_result.user_visible_status,
            UserVisibleStatus::Delivered
        );

        let diagnostics = service.diagnostics_snapshot().unwrap();
        assert_eq!(diagnostics.recent_summaries.len(), 1);
        assert_eq!(diagnostics.recent_summaries[0].status_label, "Delivered");
        assert_eq!(diagnostics.recent_summaries[0].processing_path, "unicode");
    }

    #[tokio::test]
    async fn establishes_reusable_sessions_and_acks_the_bridge_probe() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);
        let pairing_id = approve_trusted_device(
            &service,
            "88888888-8888-4888-8888-888888888888",
            "d6767be1-815c-4d6f-8608-0e6191ceca8a",
            "Android-Bridge",
        )
        .await;

        let hello = match parse_message_json(&hello_json(
            "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
            "22222222-2222-4222-8222-222222222222",
            1,
            "d6767be1-815c-4d6f-8608-0e6191ceca8a",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        let hello_response = service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        assert!(!hello_response.close_after_send);
        let hello_ack = parse_message_json(&hello_response.response_json).unwrap();
        let protocol::ProtocolMessage::HelloAck(hello_ack) = hello_ack else {
            panic!("desktop should answer hello with hello_ack");
        };
        assert_eq!(
            hello_ack.session_id.to_string(),
            "22222222-2222-4222-8222-222222222222"
        );
        assert_eq!(hello_ack.payload.seq_start, 1);

        let connecting = service.connection_status_at(BASE_TIME_MS + 2_101).unwrap();
        assert_eq!(connecting.state, super::ConnectionState::Connecting);
        assert_eq!(
            connecting.active_session_id.as_deref(),
            Some("22222222-2222-4222-8222-222222222222")
        );

        let probe_response = service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "66666666-6666-4666-8666-666666666666",
                    "22222222-2222-4222-8222-222222222222",
                    2,
                    "d6767be1-815c-4d6f-8608-0e6191ceca8a",
                    BASE_TIME_MS + 2_200,
                ),
                BASE_TIME_MS + 2_200,
            )
            .unwrap();
        assert!(!probe_response.close_after_send);
        let ack = parse_message_json(&probe_response.response_json).unwrap();
        let protocol::ProtocolMessage::Ack(ack) = ack else {
            panic!("desktop should ack the bridge probe");
        };
        assert_eq!(ack.seq, 3);
        assert_eq!(ack.payload.ack_seq, 2);

        let duplicate = service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "66666666-6666-4666-8666-666666666666",
                    "22222222-2222-4222-8222-222222222222",
                    2,
                    "d6767be1-815c-4d6f-8608-0e6191ceca8a",
                    BASE_TIME_MS + 2_201,
                ),
                BASE_TIME_MS + 2_201,
            )
            .unwrap();
        assert_eq!(duplicate.response_json, probe_response.response_json);

        let connected = service.connection_status_at(BASE_TIME_MS + 2_202).unwrap();
        assert_eq!(connected.state, super::ConnectionState::Connected);
        assert_eq!(connected.last_probe_ack_seq, Some(2));
    }

    #[tokio::test]
    async fn rejects_hello_when_required_server_caps_are_not_supported() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);
        let pairing_id = approve_trusted_device(
            &service,
            "8a8a8a8a-8888-4888-8888-8a8a8a8a8a8a",
            "a55fd36d-b3b0-428e-b4de-5fb81ac16ce7",
            "Android-Future-Caps",
        )
        .await;

        let hello = match parse_message_json(&hello_json_with_required_server_caps(
            "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
            "23232323-2323-4232-8232-232323232323",
            1,
            "a55fd36d-b3b0-428e-b4de-5fb81ac16ce7",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
            &["clipboard_only"],
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };

        let response = service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        assert!(response.close_after_send);

        let error = parse_message_json(&response.response_json).unwrap();
        let protocol::ProtocolMessage::Error(error) = error else {
            panic!("desktop should reject unsupported required capabilities");
        };
        assert_eq!(error.payload.code, ErrorCode::CapabilityNotSupported);
        assert!(error.payload.message.contains("clipboard_only"));
        assert!(error.payload.message.contains("Update the app or desktop"));

        let status = service.connection_status_at(BASE_TIME_MS + 2_101).unwrap();
        assert_eq!(status.state, super::ConnectionState::Failed);
        assert!(status.note.contains("does not support yet"));
        assert_eq!(status.active_session_id, None);
    }

    #[tokio::test]
    async fn accepts_supported_required_server_caps_without_extra_prompts() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);
        let pairing_id = approve_trusted_device(
            &service,
            "9a9a9a9a-9999-4999-8999-9a9a9a9a9a9a",
            "171c7176-d8bb-4f91-a347-78f0fedf230e",
            "Android-Supported-Caps",
        )
        .await;

        let hello = match parse_message_json(&hello_json_with_required_server_caps(
            "cccccccc-cccc-4ccc-8ccc-cccccccccccc",
            "24242424-2424-4242-8242-242424242424",
            1,
            "171c7176-d8bb-4f91-a347-78f0fedf230e",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
            &["insert_text"],
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };

        let response = service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        assert!(!response.close_after_send);

        let hello_ack = parse_message_json(&response.response_json).unwrap();
        let protocol::ProtocolMessage::HelloAck(hello_ack) = hello_ack else {
            panic!("desktop should keep supported reconnects quiet");
        };
        assert_eq!(hello_ack.payload.seq_start, 1);

        let status = service.connection_status_at(BASE_TIME_MS + 2_101).unwrap();
        assert_eq!(status.state, super::ConnectionState::Connecting);
        assert!(status.note.contains("Waiting for the bridge probe"));
    }

    #[tokio::test]
    async fn maps_unsupported_protocol_versions_to_the_stable_protocol_error_code() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let error = parse_message_json(&hello_json_with_version(
            protocol::PROTOCOL_VERSION + 1,
            "dddddddd-dddd-4ddd-8ddd-dddddddddddd",
            "25252525-2525-4252-8252-252525252525",
            1,
            "4fd0a2dc-c628-47b7-86ad-b3b052439c4f",
            "35353535-3535-4353-8353-353535353535",
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap_err();
        let response_json = service
            .core
            .build_transport_protocol_error_message(
                None,
                &error,
                "Desktop pairing rejected the message",
                BASE_TIME_MS + 2_100,
            )
            .unwrap();

        let response = parse_message_json(&response_json).unwrap();
        let protocol::ProtocolMessage::Error(response) = response else {
            panic!("desktop should emit an error response");
        };
        assert_eq!(response.payload.code, ErrorCode::ProtocolVersionUnsupported);
        assert!(response.payload.message.contains("protocol v1"));
        assert!(
            response
                .payload
                .message
                .contains("Update the app or desktop")
        );
    }

    #[tokio::test]
    async fn replaces_old_sessions_and_marks_failures_visible() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);
        let pairing_id = approve_trusted_device(
            &service,
            "99999999-9999-4999-8999-999999999999",
            "7f98f812-a9ec-4478-8d53-7a3fdb2f0977",
            "Android-Reconnect",
        )
        .await;

        let first_hello = match parse_message_json(&hello_json(
            "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa",
            "22222222-2222-4222-8222-222222222222",
            1,
            "7f98f812-a9ec-4478-8d53-7a3fdb2f0977",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        service
            .core
            .establish_session_from_hello_at(first_hello, BASE_TIME_MS + 2_100)
            .unwrap();

        let second_hello = match parse_message_json(&hello_json(
            "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
            "33333333-3333-4333-8333-333333333333",
            1,
            "7f98f812-a9ec-4478-8d53-7a3fdb2f0977",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_200,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        let second_response = service
            .core
            .establish_session_from_hello_at(second_hello, BASE_TIME_MS + 2_200)
            .unwrap();
        assert!(!second_response.close_after_send);

        let stale = service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "77777777-7777-4777-8777-777777777777",
                    "22222222-2222-4222-8222-222222222222",
                    2,
                    "7f98f812-a9ec-4478-8d53-7a3fdb2f0977",
                    BASE_TIME_MS + 2_300,
                ),
                BASE_TIME_MS + 2_300,
            )
            .unwrap();
        assert!(stale.close_after_send);
        let stale_error = parse_message_json(&stale.response_json).unwrap();
        let protocol::ProtocolMessage::Error(stale_error) = stale_error else {
            panic!("stale session should receive a protocol error");
        };
        assert_eq!(
            stale_error.payload.code,
            protocol::ErrorCode::ProtocolSeqMismatch
        );

        service
            .core
            .mark_session_closed_at(
                protocol::CanonicalUuid::parse_str("33333333-3333-4333-8333-333333333333").unwrap(),
                "Trusted session disconnected after the reconnect test.",
                BASE_TIME_MS + 2_400,
            )
            .unwrap();
        let failed = service.connection_status_at(BASE_TIME_MS + 2_401).unwrap();
        assert_eq!(failed.state, super::ConnectionState::Failed);
        assert!(failed.note.contains("reconnect test"));
    }

    #[tokio::test]
    async fn autostart_prompt_gating_only_activates_after_trust_exists() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths, vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let before_pairing = service.settings_snapshot().unwrap();
        assert_eq!(before_pairing.autostart_preference, None);
        assert!(!before_pairing.autostart_prompt_dismissed);
        assert_eq!(before_pairing.trusted_device_count, 0);
        assert!(!before_pairing.should_prompt_for_autostart);

        approve_trusted_device(
            &service,
            "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee",
            "11111111-2222-4333-8444-555555555555",
            "Android-Autostart",
        )
        .await;

        let after_pairing = service.settings_snapshot().unwrap();
        assert_eq!(after_pairing.trusted_device_count, 1);
        assert!(after_pairing.should_prompt_for_autostart);

        let dismissed = service.dismiss_autostart_prompt().unwrap();
        assert!(dismissed.autostart_prompt_dismissed);
        assert!(!dismissed.should_prompt_for_autostart);

        let enabled = service.set_autostart_preference(true).unwrap();
        assert_eq!(enabled.autostart_preference, Some(true));
        assert!(!enabled.should_prompt_for_autostart);
    }

    #[tokio::test]
    async fn routes_non_probe_insert_text_through_delivery_service() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let recorded_texts = Arc::new(Mutex::new(Vec::<String>::new()));
        let service = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_ipv4(Ipv4Addr::new(
                192, 168, 1, 20,
            ))],
            Arc::new(RecordingStrategy {
                recorded_texts: recorded_texts.clone(),
            }),
        );
        let pairing_id = approve_trusted_device(
            &service,
            "aaaaaaaa-1111-4aaa-8aaa-aaaaaaaaaaaa",
            "5bcb5e0d-8726-42d2-9a0f-bf80dc3e2701",
            "Android-Delivery",
        )
        .await;

        let hello = match parse_message_json(&hello_json(
            "bbbbbbbb-1111-4bbb-8bbb-bbbbbbbbbbbb",
            "44444444-4444-4444-8444-444444444444",
            1,
            "5bcb5e0d-8726-42d2-9a0f-bf80dc3e2701",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "cccccccc-1111-4ccc-8ccc-cccccccccccc",
                    "44444444-4444-4444-8444-444444444444",
                    2,
                    "5bcb5e0d-8726-42d2-9a0f-bf80dc3e2701",
                    BASE_TIME_MS + 2_200,
                ),
                BASE_TIME_MS + 2_200,
            )
            .unwrap();

        let delivery_response = service
            .core
            .handle_session_frame_at(
                &insert_text_json(
                    "dddddddd-1111-4ddd-8ddd-dddddddddddd",
                    "44444444-4444-4444-8444-444444444444",
                    4,
                    "5bcb5e0d-8726-42d2-9a0f-bf80dc3e2701",
                    "Ship typed delivery seams first.",
                    BASE_TIME_MS + 2_300,
                ),
                BASE_TIME_MS + 2_300,
            )
            .unwrap();
        let ack = parse_message_json(&delivery_response.response_json).unwrap();
        let protocol::ProtocolMessage::Ack(ack) = ack else {
            panic!("successful delivery should emit ack");
        };
        assert_eq!(ack.payload.ack_seq, 4);

        let snapshot = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 2_301)
            .unwrap();
        assert_eq!(snapshot.delivery.mode, DesktopDeliveryMode::Automatic);
        assert_eq!(
            snapshot
                .delivery
                .last_result
                .as_ref()
                .unwrap()
                .success_method,
            Some(DeliveryMethod::Unicode)
        );
        assert_eq!(
            snapshot
                .delivery
                .last_result
                .as_ref()
                .unwrap()
                .user_visible_status,
            UserVisibleStatus::Delivered
        );
        assert_eq!(
            recorded_texts.lock().unwrap().as_slice(),
            ["Ship typed delivery seams first."]
        );
    }

    #[tokio::test]
    async fn keeps_unicode_failures_structured_when_delivery_is_rejected() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_ipv4(Ipv4Addr::new(
                192, 168, 1, 20,
            ))],
            Arc::new(RejectingStrategy),
        );
        let pairing_id = approve_trusted_device(
            &service,
            "abababab-1111-4aba-8aba-abababababab",
            "31a0e21f-6e75-4c2a-b55e-d63d4ae24c9d",
            "Android-Unicode",
        )
        .await;

        let hello = match parse_message_json(&hello_json(
            "cdcdcdcd-1111-4cdc-8cdc-cdcdcdcdcdcd",
            "45454545-4545-4545-8454-454545454545",
            1,
            "31a0e21f-6e75-4c2a-b55e-d63d4ae24c9d",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "efefefef-1111-4efe-8efe-efefefefefef",
                    "45454545-4545-4545-8454-454545454545",
                    2,
                    "31a0e21f-6e75-4c2a-b55e-d63d4ae24c9d",
                    BASE_TIME_MS + 2_200,
                ),
                BASE_TIME_MS + 2_200,
            )
            .unwrap();

        let delivery_response = service
            .core
            .handle_session_frame_at(
                &insert_text_json(
                    "ababcdcd-1111-4abc-8abc-ababcdcdabcd",
                    "45454545-4545-4545-8454-454545454545",
                    4,
                    "31a0e21f-6e75-4c2a-b55e-d63d4ae24c9d",
                    "Unicode path should stay structured.",
                    BASE_TIME_MS + 2_300,
                ),
                BASE_TIME_MS + 2_300,
            )
            .unwrap();

        let response = parse_message_json(&delivery_response.response_json).unwrap();
        let protocol::ProtocolMessage::Error(error_message) = response else {
            panic!("rejected unicode delivery should emit a protocol error");
        };
        assert_eq!(
            error_message.payload.code,
            protocol::ErrorCode::InputInjectionFailed
        );

        let snapshot = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 2_301)
            .unwrap();
        let last_result = snapshot.delivery.last_result.as_ref().unwrap();
        assert_eq!(
            last_result.fail_reason,
            Some(DeliveryFailureReason::InjectionRejected)
        );
        assert_eq!(last_result.success_method, None);
        assert_eq!(
            last_result.user_visible_status,
            UserVisibleStatus::LimitedTarget
        );
        let summary = snapshot.delivery.recent_summary.as_ref().unwrap();
        assert_eq!(summary.status_label, "Limited target");
        assert!(summary.detail.contains("rejected"));
        assert!(summary.next_action.contains("clipboard-only"));
    }

    #[tokio::test]
    async fn keeps_clipboard_fallback_results_recoverable_across_session_flow() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_ipv4(Ipv4Addr::new(
                192, 168, 1, 20,
            ))],
            Arc::new(ClipboardFallbackStrategy),
        );
        let pairing_id = approve_trusted_device(
            &service,
            "0f0f0f0f-1111-40f0-80f0-0f0f0f0f0f0f",
            "b7263387-4e0f-45dd-b06d-f7eb12492ac6",
            "Android-Clipboard-Fallback",
        )
        .await;

        let hello = match parse_message_json(&hello_json(
            "1f1f1f1f-1111-41f1-81f1-1f1f1f1f1f1f",
            "56565656-5656-4565-8565-565656565656",
            1,
            "b7263387-4e0f-45dd-b06d-f7eb12492ac6",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "2f2f2f2f-1111-42f2-82f2-2f2f2f2f2f2f",
                    "56565656-5656-4565-8565-565656565656",
                    2,
                    "b7263387-4e0f-45dd-b06d-f7eb12492ac6",
                    BASE_TIME_MS + 2_200,
                ),
                BASE_TIME_MS + 2_200,
            )
            .unwrap();

        let delivery_response = service
            .core
            .handle_session_frame_at(
                &insert_text_json(
                    "3f3f3f3f-1111-43f3-83f3-3f3f3f3f3f3f",
                    "56565656-5656-4565-8565-565656565656",
                    4,
                    "b7263387-4e0f-45dd-b06d-f7eb12492ac6",
                    "Clipboard fallback should still ack.",
                    BASE_TIME_MS + 2_300,
                ),
                BASE_TIME_MS + 2_300,
            )
            .unwrap();
        let ack = parse_message_json(&delivery_response.response_json).unwrap();
        let protocol::ProtocolMessage::Ack(ack) = ack else {
            panic!("clipboard fallback should emit ack");
        };
        assert_eq!(ack.payload.ack_seq, 4);

        let snapshot = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 2_301)
            .unwrap();
        let last_result = snapshot.delivery.last_result.as_ref().unwrap();
        assert_eq!(
            last_result.user_visible_status,
            UserVisibleStatus::ClipboardFallback
        );
        assert_eq!(
            last_result.success_method,
            Some(DeliveryMethod::ClipboardPaste)
        );
        assert_eq!(
            last_result.fallback_to,
            Some(DeliveryMethod::ClipboardPaste)
        );
        let summary = snapshot.delivery.recent_summary.as_ref().unwrap();
        assert_eq!(summary.status_label, "Clipboard fallback");
        assert_eq!(summary.method_label, "Clipboard paste");
        assert!(summary.next_action.contains("paste"));
    }

    #[tokio::test]
    async fn keeps_clipboard_only_results_distinct_from_direct_success() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_ipv4(Ipv4Addr::new(
                192, 168, 1, 20,
            ))],
            Arc::new(ClipboardOnlyStrategy),
        );
        let pairing_id = approve_trusted_device(
            &service,
            "4f4f4f4f-1111-44f4-84f4-4f4f4f4f4f4f",
            "c452b55c-0f5b-4cee-9f8e-e17bfd3c816f",
            "Android-Clipboard-Only",
        )
        .await;

        let hello = match parse_message_json(&hello_json(
            "5f5f5f5f-1111-45f5-85f5-5f5f5f5f5f5f",
            "67676767-6767-4676-8676-676767676767",
            1,
            "c452b55c-0f5b-4cee-9f8e-e17bfd3c816f",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "6f6f6f6f-1111-46f6-86f6-6f6f6f6f6f6f",
                    "67676767-6767-4676-8676-676767676767",
                    2,
                    "c452b55c-0f5b-4cee-9f8e-e17bfd3c816f",
                    BASE_TIME_MS + 2_200,
                ),
                BASE_TIME_MS + 2_200,
            )
            .unwrap();

        let delivery_response = service
            .core
            .handle_session_frame_at(
                &insert_text_json(
                    "7f7f7f7f-1111-47f7-87f7-7f7f7f7f7f7f",
                    "67676767-6767-4676-8676-676767676767",
                    4,
                    "c452b55c-0f5b-4cee-9f8e-e17bfd3c816f",
                    "Clipboard-only should remain distinct.",
                    BASE_TIME_MS + 2_300,
                ),
                BASE_TIME_MS + 2_300,
            )
            .unwrap();
        let ack = parse_message_json(&delivery_response.response_json).unwrap();
        let protocol::ProtocolMessage::Ack(ack) = ack else {
            panic!("clipboard-only delivery should emit ack");
        };
        assert_eq!(ack.payload.ack_seq, 4);

        let snapshot = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 2_301)
            .unwrap();
        assert_eq!(snapshot.delivery.mode, DesktopDeliveryMode::Automatic);
        let last_result = snapshot.delivery.last_result.as_ref().unwrap();
        assert_eq!(
            last_result.user_visible_status,
            UserVisibleStatus::ClipboardOnly
        );
        assert_eq!(
            last_result.success_method,
            Some(DeliveryMethod::ClipboardOnly)
        );
        assert_eq!(last_result.fallback_to, None);
        let summary = snapshot.delivery.recent_summary.as_ref().unwrap();
        assert_eq!(summary.status_label, "Clipboard only");
        assert_eq!(summary.method_label, "Clipboard only");
        assert!(summary.next_action.contains("Paste"));
    }

    #[tokio::test]
    async fn does_not_repeat_delivery_for_duplicate_insert_text_frames() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let delivery_count = Arc::new(Mutex::new(0u32));
        let service = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_ipv4(Ipv4Addr::new(
                192, 168, 1, 20,
            ))],
            Arc::new(CountingStrategy {
                delivery_count: delivery_count.clone(),
            }),
        );
        let pairing_id = approve_trusted_device(
            &service,
            "8f8f8f8f-1111-48f8-88f8-8f8f8f8f8f8f",
            "4d20fa28-651d-4b64-9304-62618cdc3f4b",
            "Android-Duplicate-Delivery",
        )
        .await;

        let hello = match parse_message_json(&hello_json(
            "9f9f9f9f-1111-49f9-89f9-9f9f9f9f9f9f",
            "78787878-7878-4787-8787-787878787878",
            1,
            "4d20fa28-651d-4b64-9304-62618cdc3f4b",
            &pairing_id,
            0,
            BASE_TIME_MS + 2_100,
        ))
        .unwrap()
        {
            protocol::ProtocolMessage::Hello(message) => message,
            _ => panic!("expected hello"),
        };
        service
            .core
            .establish_session_from_hello_at(hello, BASE_TIME_MS + 2_100)
            .unwrap();
        service
            .core
            .handle_session_frame_at(
                &probe_insert_text_json(
                    "afafafaf-1111-4afa-8afa-afafafafafaf",
                    "78787878-7878-4787-8787-787878787878",
                    2,
                    "4d20fa28-651d-4b64-9304-62618cdc3f4b",
                    BASE_TIME_MS + 2_200,
                ),
                BASE_TIME_MS + 2_200,
            )
            .unwrap();

        let frame = insert_text_json(
            "bfbfbfbf-1111-4bfb-8bfb-bfbfbfbfbfbf",
            "78787878-7878-4787-8787-787878787878",
            4,
            "4d20fa28-651d-4b64-9304-62618cdc3f4b",
            "Duplicate frames should not insert twice.",
            BASE_TIME_MS + 2_300,
        );
        let first = service
            .core
            .handle_session_frame_at(&frame, BASE_TIME_MS + 2_300)
            .unwrap();
        let duplicate = service
            .core
            .handle_session_frame_at(&frame, BASE_TIME_MS + 2_301)
            .unwrap();

        assert_eq!(first.response_json, duplicate.response_json);
        assert_eq!(*delivery_count.lock().unwrap(), 1);
    }

    #[test]
    fn persists_delivery_mode_into_config_backed_snapshots() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new(paths.clone(), vec![Ipv4Addr::new(192, 168, 1, 20)]);

        let updated = service
            .set_delivery_mode_at(DesktopDeliveryMode::ClipboardOnly, BASE_TIME_MS + 50)
            .unwrap();
        assert_eq!(updated.delivery.mode, DesktopDeliveryMode::ClipboardOnly);

        let reloaded = PairingService::new(paths.clone(), vec![Ipv4Addr::new(192, 168, 1, 20)]);
        let snapshot = reloaded
            .ensure_pairing_entry_at(BASE_TIME_MS + 100)
            .unwrap();
        assert_eq!(snapshot.delivery.mode, DesktopDeliveryMode::ClipboardOnly);

        let raw_config = std::fs::read_to_string(paths.config_path()).unwrap();
        assert!(raw_config.contains("\"delivery_mode\": \"clipboard_only\""));
    }

    #[test]
    fn pairing_snapshot_prefers_physical_lan_and_persists_user_selected_ip() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let service = PairingService::new_with_delivery_strategy(
            paths.clone(),
            vec![
                PairingIpv4Candidate::from_interface(
                    "NodeBabyLink".to_owned(),
                    Ipv4Addr::new(10, 222, 222, 1),
                ),
                PairingIpv4Candidate::from_interface(
                    "以太网".to_owned(),
                    Ipv4Addr::new(192, 168, 6, 100),
                ),
            ],
            Arc::new(NoopDeliveryStrategy::new()),
        );

        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        assert_eq!(ready.recommended_ipv4.as_deref(), Some("192.168.6.100"));
        assert_eq!(ready.selected_ipv4.as_deref(), Some("192.168.6.100"));
        assert_eq!(
            ready.selected_source,
            PairingIpv4SelectionSource::Recommended
        );
        assert_eq!(
            parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap())
                .unwrap()
                .endpoint,
            "wss://192.168.6.100:38473/ws"
        );

        let switched = service
            .set_pairing_ipv4_at("10.222.222.1", BASE_TIME_MS + 1)
            .unwrap();
        assert_eq!(switched.selected_ipv4.as_deref(), Some("10.222.222.1"));
        assert_eq!(
            switched.selected_source,
            PairingIpv4SelectionSource::UserSelected
        );
        assert_eq!(
            parse_qr_payload_json(switched.qr_payload_json.as_deref().unwrap())
                .unwrap()
                .endpoint,
            "wss://10.222.222.1:38473/ws"
        );

        let reloaded = PairingService::new_with_delivery_strategy(
            paths.clone(),
            vec![
                PairingIpv4Candidate::from_interface(
                    "NodeBabyLink".to_owned(),
                    Ipv4Addr::new(10, 222, 222, 1),
                ),
                PairingIpv4Candidate::from_interface(
                    "以太网".to_owned(),
                    Ipv4Addr::new(192, 168, 6, 100),
                ),
            ],
            Arc::new(NoopDeliveryStrategy::new()),
        );
        let persisted = reloaded.ensure_pairing_entry_at(BASE_TIME_MS + 2).unwrap();
        assert_eq!(persisted.selected_ipv4.as_deref(), Some("10.222.222.1"));
        assert_eq!(
            persisted.selected_source,
            PairingIpv4SelectionSource::UserSelected
        );
    }

    #[test]
    fn pairing_snapshot_falls_back_when_preferred_ip_disappears() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let initial = PairingService::new_with_delivery_strategy(
            paths.clone(),
            vec![
                PairingIpv4Candidate::from_interface(
                    "NodeBabyLink".to_owned(),
                    Ipv4Addr::new(10, 222, 222, 1),
                ),
                PairingIpv4Candidate::from_interface(
                    "以太网".to_owned(),
                    Ipv4Addr::new(192, 168, 6, 100),
                ),
            ],
            Arc::new(NoopDeliveryStrategy::new()),
        );
        initial
            .set_pairing_ipv4_at("10.222.222.1", BASE_TIME_MS)
            .unwrap();

        let reloaded = PairingService::new_with_delivery_strategy(
            paths,
            vec![PairingIpv4Candidate::from_interface(
                "以太网".to_owned(),
                Ipv4Addr::new(192, 168, 6, 100),
            )],
            Arc::new(NoopDeliveryStrategy::new()),
        );
        let snapshot = reloaded.ensure_pairing_entry_at(BASE_TIME_MS + 1).unwrap();
        assert_eq!(snapshot.selected_ipv4.as_deref(), Some("192.168.6.100"));
        assert_eq!(
            snapshot.selected_source,
            PairingIpv4SelectionSource::Recommended
        );
        assert!(
            snapshot
                .selection_note
                .as_deref()
                .unwrap_or_default()
                .contains("10.222.222.1")
        );
    }

    struct RecordingStrategy {
        recorded_texts: Arc<Mutex<Vec<String>>>,
    }

    impl DeliveryStrategy for RecordingStrategy {
        fn strategy_name(&self) -> &'static str {
            "recording_strategy"
        }

        fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
            self.recorded_texts
                .lock()
                .unwrap()
                .push(request.text.clone());
            DeliveryResult::delivered(request.request_id, DeliveryMethod::Unicode)
        }
    }

    struct RejectingStrategy;

    impl DeliveryStrategy for RejectingStrategy {
        fn strategy_name(&self) -> &'static str {
            "rejecting_unicode_strategy"
        }

        fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
            DeliveryResult::failure(
                request.request_id,
                DeliveryFailureReason::InjectionRejected,
                UserVisibleStatus::LimitedTarget,
            )
        }
    }

    struct ClipboardFallbackStrategy;

    impl DeliveryStrategy for ClipboardFallbackStrategy {
        fn strategy_name(&self) -> &'static str {
            "clipboard_fallback_strategy"
        }

        fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
            DeliveryResult::clipboard_fallback(
                request.request_id,
                DeliveryMethod::ClipboardPaste,
                DeliveryMethod::ClipboardPaste,
            )
        }
    }

    struct ClipboardOnlyStrategy;

    impl DeliveryStrategy for ClipboardOnlyStrategy {
        fn strategy_name(&self) -> &'static str {
            "clipboard_only_strategy"
        }

        fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
            DeliveryResult::clipboard_only(request.request_id)
        }
    }

    struct CountingStrategy {
        delivery_count: Arc<Mutex<u32>>,
    }

    impl DeliveryStrategy for CountingStrategy {
        fn strategy_name(&self) -> &'static str {
            "counting_strategy"
        }

        fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
            *self.delivery_count.lock().unwrap() += 1;
            DeliveryResult::delivered(request.request_id, DeliveryMethod::Unicode)
        }
    }

    fn pair_request_json(
        pair_token: &str,
        challenge: &str,
        message_id: &str,
        device_id: &str,
        phone_name: &str,
    ) -> String {
        serde_json::json!({
            "v": 1,
            "type": "pair_request",
            "id": message_id,
            "ts": BASE_TIME_MS + 500,
            "device_id": device_id,
            "payload": {
                "pair_token": pair_token,
                "challenge": challenge,
                "phone_pubkey": "dGVzdC1waG9uZS1wdWJrZXk",
                "phone_name": phone_name,
                "app_version": "0.1.0"
            },
            "sig": ""
        })
        .to_string()
    }

    async fn approve_trusted_device(
        service: &PairingService,
        request_id: &str,
        device_id: &str,
        phone_name: &str,
    ) -> String {
        let ready = service.ensure_pairing_entry_at(BASE_TIME_MS).unwrap();
        let qr_payload = parse_qr_payload_json(ready.qr_payload_json.as_deref().unwrap()).unwrap();
        let request_json = pair_request_json(
            &qr_payload.pair_token,
            &qr_payload.challenge,
            request_id,
            device_id,
            phone_name,
        );

        let outcome = service
            .core
            .register_pair_request_at(&request_json, BASE_TIME_MS + 1_000)
            .unwrap();
        let response_rx = match outcome {
            PairRequestOutcome::Pending { response_rx, .. } => response_rx,
            PairRequestOutcome::Immediate(_) => panic!("pair_request should require approval"),
        };

        let pending = service
            .ensure_pairing_entry_at(BASE_TIME_MS + 1_100)
            .unwrap();
        service
            .approve_pending_request_at(
                &pending.pending_requests[0].request_id,
                BASE_TIME_MS + 2_000,
            )
            .unwrap();

        let response_json = response_rx.await.unwrap();
        let response = parse_message_json(&response_json).unwrap();
        let protocol::ProtocolMessage::PairAccept(pair_accept) = response else {
            panic!("approval should emit pair_accept");
        };
        pair_accept.payload.pairing_id.to_string()
    }

    fn hello_json(
        message_id: &str,
        session_id: &str,
        seq: u64,
        device_id: &str,
        pairing_id: &str,
        last_ack_seq: u64,
        timestamp_ms: u64,
    ) -> String {
        hello_json_with_options(
            1,
            message_id,
            session_id,
            seq,
            device_id,
            pairing_id,
            last_ack_seq,
            timestamp_ms,
            &[],
            Some(&["insert_text"]),
        )
    }

    fn hello_json_with_required_server_caps(
        message_id: &str,
        session_id: &str,
        seq: u64,
        device_id: &str,
        pairing_id: &str,
        last_ack_seq: u64,
        timestamp_ms: u64,
        required_server_caps: &[&str],
    ) -> String {
        hello_json_with_options(
            1,
            message_id,
            session_id,
            seq,
            device_id,
            pairing_id,
            last_ack_seq,
            timestamp_ms,
            required_server_caps,
            Some(&["insert_text"]),
        )
    }

    fn hello_json_with_version(
        version: u8,
        message_id: &str,
        session_id: &str,
        seq: u64,
        device_id: &str,
        pairing_id: &str,
        last_ack_seq: u64,
        timestamp_ms: u64,
    ) -> String {
        hello_json_with_options(
            version,
            message_id,
            session_id,
            seq,
            device_id,
            pairing_id,
            last_ack_seq,
            timestamp_ms,
            &[],
            Some(&["insert_text"]),
        )
    }

    fn hello_json_with_options(
        version: u8,
        message_id: &str,
        session_id: &str,
        seq: u64,
        device_id: &str,
        pairing_id: &str,
        last_ack_seq: u64,
        timestamp_ms: u64,
        required_server_caps: &[&str],
        client_caps: Option<&[&str]>,
    ) -> String {
        let mut payload = serde_json::json!({
            "pairing_id": pairing_id,
            "client_caps": client_caps.unwrap_or(&["insert_text"]),
            "last_ack_seq": last_ack_seq,
        });
        if !required_server_caps.is_empty() {
            payload["required_server_caps"] = serde_json::json!(required_server_caps);
        }

        serde_json::json!({
            "v": version,
            "type": "hello",
            "id": message_id,
            "ts": timestamp_ms,
            "session_id": session_id,
            "seq": seq,
            "device_id": device_id,
            "payload": payload,
            "sig": ""
        })
        .to_string()
    }

    fn probe_insert_text_json(
        message_id: &str,
        session_id: &str,
        seq: u64,
        device_id: &str,
        timestamp_ms: u64,
    ) -> String {
        serde_json::json!({
            "v": 1,
            "type": "insert_text",
            "id": message_id,
            "ts": timestamp_ms,
            "session_id": session_id,
            "seq": seq,
            "device_id": device_id,
            "payload": {
                "text": super::BRIDGE_PROBE_TEXT,
                "mode": "commit",
                "target": "focused"
            },
            "sig": ""
        })
        .to_string()
    }

    fn insert_text_json(
        message_id: &str,
        session_id: &str,
        seq: u64,
        device_id: &str,
        text: &str,
        timestamp_ms: u64,
    ) -> String {
        serde_json::json!({
            "v": 1,
            "type": "insert_text",
            "id": message_id,
            "ts": timestamp_ms,
            "session_id": session_id,
            "seq": seq,
            "device_id": device_id,
            "payload": {
                "text": text,
                "mode": "commit",
                "target": "focused"
            },
            "sig": ""
        })
        .to_string()
    }
}
