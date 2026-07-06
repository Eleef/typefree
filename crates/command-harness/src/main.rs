use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use clap::{Parser, Subcommand, ValueEnum};
use input::{
    DeliveryFailureReason, DeliveryMethod, DeliveryRequest, DeliveryResult, DeliveryStrategy,
    UserVisibleStatus,
};
use protocol::{
    AckMessage, CanonicalUuid, Capability, DeliveryMode, DeliveryTarget, HelloAckMessage,
    HelloMessage, HelloPayload, InsertTextMessage, InsertTextPayload, MessageType,
    PairAcceptMessage, PairRequestMessage, PairRequestPayload, ProtocolMessage, QrPayload,
    parse_message_json, parse_qr_payload_json,
};
use serde::Serialize;
use serde_json::{Value, json};
use uuid::Uuid;
use voiceinput_core::{
    AutomationApprovalResult, AutomationPairRequestOutcome, AutomationSessionResponse,
    PairingEntrySnapshot, PairingService, VoiceInputPaths,
};

#[derive(Parser, Debug)]
#[command(name = "voiceinput-command-harness")]
#[command(about = "Automation-first command harness for VoiceInputBridge local testing")]
struct Cli {
    #[arg(long, default_value = ".codex-run/command-harness")]
    state_root: PathBuf,
    #[arg(long, value_enum, default_value_t = DeliveryKind::Recording)]
    delivery: DeliveryKind,
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand, Debug)]
enum Command {
    Reset,
    Snapshot,
    Pair {
        #[arg(long, default_value = "Android-LAB")]
        phone_name: String,
        #[arg(long, default_value = "0.1.0+lab")]
        app_version: String,
    },
    Session {
        #[arg(long, default_value = "Android-LAB")]
        phone_name: String,
        #[arg(long, default_value = "0.1.0+lab")]
        app_version: String,
    },
    Send {
        #[arg(long)]
        text: String,
        #[arg(long, default_value = "Android-LAB")]
        phone_name: String,
        #[arg(long, default_value = "0.1.0+lab")]
        app_version: String,
    },
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, ValueEnum)]
enum DeliveryKind {
    Recording,
    Rejecting,
    ClipboardFallback,
    ClipboardOnly,
    Noop,
}

#[derive(Debug, Clone)]
struct HarnessIdentity {
    device_id: CanonicalUuid,
    phone_name: String,
    phone_pubkey: String,
    app_version: String,
}

struct HarnessContext {
    service: PairingService,
    recorded_texts: Arc<Mutex<Vec<String>>>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct SnapshotOutput {
    state_root: String,
    delivery: String,
    pairing_entry: PairingEntrySnapshot,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct PairOutput {
    state_root: String,
    delivery: String,
    identity: IdentityOutput,
    pair_request_json: String,
    registration: AutomationPairRequestOutcome,
    approval: AutomationApprovalEnvelope,
    pairing_entry: PairingEntrySnapshot,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct SessionOutput {
    state_root: String,
    delivery: String,
    identity: IdentityOutput,
    pair_request_json: String,
    registration: AutomationPairRequestOutcome,
    approval: AutomationApprovalEnvelope,
    hello_json: String,
    hello_response: AutomationResponseEnvelope,
    probe_json: String,
    probe_response: AutomationResponseEnvelope,
    pairing_entry: PairingEntrySnapshot,
    connection_status: Value,
    diagnostics_snapshot: Value,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct SendOutput {
    state_root: String,
    delivery: String,
    identity: IdentityOutput,
    pair_request_json: String,
    registration: AutomationPairRequestOutcome,
    approval: AutomationApprovalEnvelope,
    hello_json: String,
    hello_response: AutomationResponseEnvelope,
    probe_json: String,
    probe_response: AutomationResponseEnvelope,
    insert_text_json: String,
    insert_text_response: AutomationResponseEnvelope,
    pairing_entry: PairingEntrySnapshot,
    connection_status: Value,
    diagnostics_snapshot: Value,
    delivered_texts: Vec<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct IdentityOutput {
    device_id: String,
    phone_name: String,
    phone_pubkey: String,
    app_version: String,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct AutomationApprovalEnvelope {
    response_json: String,
    response: Value,
    snapshot: PairingEntrySnapshot,
    pair_accept: Value,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "snake_case")]
struct AutomationResponseEnvelope {
    response_json: String,
    response: Value,
    close_after_send: bool,
}

fn main() {
    let cli = Cli::parse();
    if let Err(error) = run(cli) {
        eprintln!("{error}");
        std::process::exit(1);
    }
}

fn run(cli: Cli) -> Result<(), String> {
    match cli.command {
        Command::Reset => {
            reset_state_root(&cli.state_root)?;
            print_pretty_json(&json!({
                "status": "reset",
                "state_root": cli.state_root.display().to_string(),
            }))?;
        }
        Command::Snapshot => {
            let context = build_context(&cli.state_root, cli.delivery)?;
            let pairing_entry = context
                .service
                .ensure_pairing_entry_at(current_time_ms())
                .map_err(to_string)?;
            print_serialized(&SnapshotOutput {
                state_root: cli.state_root.display().to_string(),
                delivery: cli.delivery.as_str().to_owned(),
                pairing_entry,
            })?;
        }
        Command::Pair {
            phone_name,
            app_version,
        } => {
            let context = build_context(&cli.state_root, cli.delivery)?;
            let now_ms = current_time_ms();
            let identity = HarnessIdentity::new(phone_name, app_version)?;
            let pair = run_pair_flow(&context.service, &identity, now_ms)?;
            print_serialized(&PairOutput {
                state_root: cli.state_root.display().to_string(),
                delivery: cli.delivery.as_str().to_owned(),
                identity: identity.into(),
                pair_request_json: pair.pair_request_json,
                registration: pair.registration,
                approval: pair.approval,
                pairing_entry: pair.snapshot,
            })?;
        }
        Command::Session {
            phone_name,
            app_version,
        } => {
            let context = build_context(&cli.state_root, cli.delivery)?;
            let identity = HarnessIdentity::new(phone_name, app_version)?;
            let session = run_session_flow(&context.service, &identity, current_time_ms())?;
            let diagnostics_snapshot =
                serde_json::to_value(context.service.diagnostics_snapshot().map_err(to_string)?)
                    .map_err(to_string)?;
            let connection_status =
                serde_json::to_value(context.service.connection_status().map_err(to_string)?)
                    .map_err(to_string)?;
            print_serialized(&SessionOutput {
                state_root: cli.state_root.display().to_string(),
                delivery: cli.delivery.as_str().to_owned(),
                identity: identity.into(),
                pair_request_json: session.pair.pair_request_json,
                registration: session.pair.registration,
                approval: session.pair.approval,
                hello_json: session.hello_json,
                hello_response: session.hello_response,
                probe_json: session.probe_json,
                probe_response: session.probe_response,
                pairing_entry: session.snapshot,
                connection_status,
                diagnostics_snapshot,
            })?;
        }
        Command::Send {
            text,
            phone_name,
            app_version,
        } => {
            let context = build_context(&cli.state_root, cli.delivery)?;
            let identity = HarnessIdentity::new(phone_name, app_version)?;
            let send = run_send_flow(&context.service, &context.recorded_texts, &identity, &text)?;
            let diagnostics_snapshot =
                serde_json::to_value(context.service.diagnostics_snapshot().map_err(to_string)?)
                    .map_err(to_string)?;
            let connection_status =
                serde_json::to_value(context.service.connection_status().map_err(to_string)?)
                    .map_err(to_string)?;
            print_serialized(&SendOutput {
                state_root: cli.state_root.display().to_string(),
                delivery: cli.delivery.as_str().to_owned(),
                identity: identity.into(),
                pair_request_json: send.session.pair.pair_request_json,
                registration: send.session.pair.registration,
                approval: send.session.pair.approval,
                hello_json: send.session.hello_json,
                hello_response: send.session.hello_response,
                probe_json: send.session.probe_json,
                probe_response: send.session.probe_response,
                insert_text_json: send.insert_text_json,
                insert_text_response: send.insert_text_response,
                pairing_entry: send.snapshot,
                connection_status,
                diagnostics_snapshot,
                delivered_texts: send.delivered_texts,
            })?;
        }
    }

    Ok(())
}

fn build_context(state_root: &Path, delivery: DeliveryKind) -> Result<HarnessContext, String> {
    let appdata_root = state_root.join("appdata-root");
    let localappdata_root = state_root.join("localappdata-root");
    fs::create_dir_all(&appdata_root).map_err(to_string)?;
    fs::create_dir_all(&localappdata_root).map_err(to_string)?;

    let paths = VoiceInputPaths::from_roots(appdata_root, localappdata_root);
    let recorded_texts = Arc::new(Mutex::new(Vec::new()));
    let strategy: Arc<dyn DeliveryStrategy> = match delivery {
        DeliveryKind::Recording => Arc::new(RecordingStrategy {
            recorded_texts: recorded_texts.clone(),
        }),
        DeliveryKind::Rejecting => Arc::new(RejectingStrategy),
        DeliveryKind::ClipboardFallback => Arc::new(ClipboardFallbackStrategy),
        DeliveryKind::ClipboardOnly => Arc::new(ClipboardOnlyStrategy),
        DeliveryKind::Noop => Arc::new(input::NoopDeliveryStrategy::new()),
    };

    let service = PairingService::new_with_delivery_strategy(
        paths,
        vec![std::net::Ipv4Addr::new(192, 168, 1, 20)],
        strategy,
    );

    Ok(HarnessContext {
        service,
        recorded_texts,
    })
}

fn reset_state_root(state_root: &Path) -> Result<(), String> {
    if state_root.exists() {
        fs::remove_dir_all(state_root).map_err(to_string)?;
    }
    Ok(())
}

fn run_pair_flow(
    service: &PairingService,
    identity: &HarnessIdentity,
    base_time_ms: u64,
) -> Result<PairFlowResult, String> {
    let entry = service
        .ensure_pairing_entry_at(base_time_ms)
        .map_err(to_string)?;
    let qr_payload_json = entry
        .qr_payload_json
        .as_deref()
        .ok_or("desktop pairing entry did not produce a qr_payload_json".to_owned())?;
    let qr_payload = parse_qr_payload_json(qr_payload_json).map_err(to_string)?;

    let pair_request_json = build_pair_request_json(&qr_payload, identity, base_time_ms + 100)?;
    let registration = service
        .automation_register_pair_request_at(&pair_request_json, base_time_ms + 100)
        .map_err(to_string)?;

    let pending_request_id = match &registration {
        AutomationPairRequestOutcome::Pending { request_id } => request_id.clone(),
        AutomationPairRequestOutcome::Immediate { response_json } => {
            return Err(format!(
                "pair_request did not enter pending approval state: {response_json}"
            ));
        }
    };

    let approval = service
        .automation_approve_pending_request_with_response_at(
            &pending_request_id,
            base_time_ms + 200,
        )
        .map_err(to_string)?;

    let snapshot = service
        .ensure_pairing_entry_at(base_time_ms + 201)
        .map_err(to_string)?;

    Ok(PairFlowResult {
        registration,
        approval: approval_into_envelope(approval)?,
        snapshot,
        pair_request_json,
    })
}

fn run_session_flow(
    service: &PairingService,
    identity: &HarnessIdentity,
    base_time_ms: u64,
) -> Result<SessionFlowResult, String> {
    let pair = run_pair_flow(service, identity, base_time_ms)?;
    let pair_accept = parse_pair_accept_json(&pair.approval.response_json)?;
    let session_id = canonical_uuid_from_new()?;

    let hello_json = build_hello_json(
        identity,
        session_id,
        pair_accept.payload.pairing_id,
        0,
        base_time_ms + 300,
    )?;
    let hello_response = service
        .automation_establish_session_from_hello_at(&hello_json, base_time_ms + 300)
        .map_err(to_string)?;
    let hello_envelope = response_into_envelope(hello_response)?;
    let hello_ack = parse_hello_ack_json(&hello_envelope.response_json)?;

    let probe_json = build_insert_text_json(
        identity,
        session_id,
        hello_ack.payload.seq_start + 1,
        voiceinput_core::AUTOMATION_BRIDGE_PROBE_TEXT,
        base_time_ms + 400,
    )?;
    let probe_response = service
        .automation_handle_session_frame_at(&probe_json, base_time_ms + 400)
        .map_err(to_string)?;
    let probe_envelope = response_into_envelope(probe_response)?;
    let probe_ack = parse_ack_json(&probe_envelope.response_json)?;

    let snapshot = service
        .ensure_pairing_entry_at(base_time_ms + 401)
        .map_err(to_string)?;

    Ok(SessionFlowResult {
        pair,
        hello_json,
        hello_response: hello_envelope,
        probe_json,
        probe_response: probe_envelope,
        session_id,
        last_ack_seq: probe_ack.payload.ack_seq,
        snapshot,
    })
}

fn run_send_flow(
    service: &PairingService,
    recorded_texts: &Arc<Mutex<Vec<String>>>,
    identity: &HarnessIdentity,
    text: &str,
) -> Result<SendFlowResult, String> {
    let base_time_ms = current_time_ms();
    let session = run_session_flow(service, identity, base_time_ms)?;
    let insert_text_json = build_insert_text_json(
        identity,
        session.session_id,
        session.last_ack_seq + 2,
        text,
        base_time_ms + 500,
    )?;
    let insert_text_response = service
        .automation_handle_session_frame_at(&insert_text_json, base_time_ms + 500)
        .map_err(to_string)?;
    let insert_text_response = response_into_envelope(insert_text_response)?;
    let snapshot = service
        .ensure_pairing_entry_at(base_time_ms + 501)
        .map_err(to_string)?;
    let delivered_texts = recorded_texts.lock().map_err(to_string)?.clone();

    Ok(SendFlowResult {
        session,
        insert_text_json,
        insert_text_response,
        snapshot,
        delivered_texts,
    })
}

fn build_pair_request_json(
    qr_payload: &QrPayload,
    identity: &HarnessIdentity,
    timestamp_ms: u64,
) -> Result<String, String> {
    let message = PairRequestMessage {
        v: protocol::PROTOCOL_VERSION,
        kind: MessageType::PairRequest,
        id: canonical_uuid_from_new()?,
        ts: timestamp_ms,
        device_id: identity.device_id,
        payload: PairRequestPayload {
            pair_token: qr_payload.pair_token.clone(),
            challenge: qr_payload.challenge.clone(),
            phone_pubkey: identity.phone_pubkey.clone(),
            phone_name: identity.phone_name.clone(),
            app_version: identity.app_version.clone(),
        },
        sig: String::new(),
    };
    serde_json::to_string(&message).map_err(to_string)
}

fn build_hello_json(
    identity: &HarnessIdentity,
    session_id: CanonicalUuid,
    pairing_id: CanonicalUuid,
    last_ack_seq: u64,
    timestamp_ms: u64,
) -> Result<String, String> {
    let message = HelloMessage {
        v: protocol::PROTOCOL_VERSION,
        kind: MessageType::Hello,
        id: canonical_uuid_from_new()?,
        ts: timestamp_ms,
        session_id,
        seq: 1,
        device_id: identity.device_id,
        payload: HelloPayload {
            pairing_id,
            client_caps: vec![Capability::InsertText],
            required_server_caps: Vec::new(),
            last_ack_seq,
        },
        sig: String::new(),
    };
    serde_json::to_string(&message).map_err(to_string)
}

fn build_insert_text_json(
    identity: &HarnessIdentity,
    session_id: CanonicalUuid,
    seq: u64,
    text: &str,
    timestamp_ms: u64,
) -> Result<String, String> {
    let message = InsertTextMessage {
        v: protocol::PROTOCOL_VERSION,
        kind: MessageType::InsertText,
        id: canonical_uuid_from_new()?,
        ts: timestamp_ms,
        session_id,
        seq,
        device_id: identity.device_id,
        payload: InsertTextPayload {
            text: text.to_owned(),
            mode: DeliveryMode::Commit,
            target: DeliveryTarget::Focused,
        },
        sig: String::new(),
    };
    serde_json::to_string(&message).map_err(to_string)
}

fn parse_pair_accept_json(raw_json: &str) -> Result<PairAcceptMessage, String> {
    match parse_message_json(raw_json).map_err(to_string)? {
        ProtocolMessage::PairAccept(message) => Ok(message),
        other => Err(format!(
            "expected pair_accept response but got {}",
            other.kind().as_str()
        )),
    }
}

fn parse_hello_ack_json(raw_json: &str) -> Result<HelloAckMessage, String> {
    match parse_message_json(raw_json).map_err(to_string)? {
        ProtocolMessage::HelloAck(message) => Ok(message),
        other => Err(format!(
            "expected hello_ack response but got {}",
            other.kind().as_str()
        )),
    }
}

fn parse_ack_json(raw_json: &str) -> Result<AckMessage, String> {
    match parse_message_json(raw_json).map_err(to_string)? {
        ProtocolMessage::Ack(message) => Ok(message),
        other => Err(format!(
            "expected ack response but got {}",
            other.kind().as_str()
        )),
    }
}

fn approval_into_envelope(
    value: AutomationApprovalResult,
) -> Result<AutomationApprovalEnvelope, String> {
    let response = serde_json::from_str::<Value>(&value.response_json).map_err(to_string)?;
    let pair_accept = match parse_message_json(&value.response_json).map_err(to_string)? {
        ProtocolMessage::PairAccept(message) => serde_json::to_value(message).map_err(to_string)?,
        other => {
            return Err(format!(
                "expected pair_accept response but got {}",
                other.kind().as_str()
            ));
        }
    };
    Ok(AutomationApprovalEnvelope {
        response_json: value.response_json,
        response,
        snapshot: value.snapshot,
        pair_accept,
    })
}

fn response_into_envelope(
    value: AutomationSessionResponse,
) -> Result<AutomationResponseEnvelope, String> {
    let response = serde_json::from_str::<Value>(&value.response_json).map_err(to_string)?;
    Ok(AutomationResponseEnvelope {
        response_json: value.response_json,
        response,
        close_after_send: value.close_after_send,
    })
}

fn canonical_uuid_from_new() -> Result<CanonicalUuid, String> {
    CanonicalUuid::parse_str(&Uuid::new_v4().to_string())
}

fn current_time_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("system clock should be after unix epoch")
        .as_millis()
        .try_into()
        .expect("current time should fit into u64")
}

fn print_serialized(value: &impl Serialize) -> Result<(), String> {
    let json = serde_json::to_value(value).map_err(to_string)?;
    print_pretty_json(&json)
}

fn print_pretty_json(value: &Value) -> Result<(), String> {
    let rendered = serde_json::to_string_pretty(value).map_err(to_string)?;
    println!("{rendered}");
    Ok(())
}

fn to_string(error: impl std::fmt::Display) -> String {
    error.to_string()
}

impl DeliveryKind {
    fn as_str(self) -> &'static str {
        match self {
            Self::Recording => "recording",
            Self::Rejecting => "rejecting",
            Self::ClipboardFallback => "clipboard_fallback",
            Self::ClipboardOnly => "clipboard_only",
            Self::Noop => "noop",
        }
    }
}

impl HarnessIdentity {
    fn new(phone_name: String, app_version: String) -> Result<Self, String> {
        Ok(Self {
            device_id: canonical_uuid_from_new()?,
            phone_name,
            phone_pubkey: "dGVzdC1waG9uZS1wdWJrZXk".to_owned(),
            app_version,
        })
    }
}

impl From<HarnessIdentity> for IdentityOutput {
    fn from(value: HarnessIdentity) -> Self {
        Self {
            device_id: value.device_id.to_string(),
            phone_name: value.phone_name,
            phone_pubkey: value.phone_pubkey,
            app_version: value.app_version,
        }
    }
}

#[derive(Debug)]
struct PairFlowResult {
    registration: AutomationPairRequestOutcome,
    approval: AutomationApprovalEnvelope,
    snapshot: PairingEntrySnapshot,
    pair_request_json: String,
}

#[derive(Debug)]
struct SessionFlowResult {
    pair: PairFlowResult,
    hello_json: String,
    hello_response: AutomationResponseEnvelope,
    probe_json: String,
    probe_response: AutomationResponseEnvelope,
    session_id: CanonicalUuid,
    last_ack_seq: u64,
    snapshot: PairingEntrySnapshot,
}

#[derive(Debug)]
struct SendFlowResult {
    session: SessionFlowResult,
    insert_text_json: String,
    insert_text_response: AutomationResponseEnvelope,
    snapshot: PairingEntrySnapshot,
    delivered_texts: Vec<String>,
}

#[derive(Debug)]
struct RecordingStrategy {
    recorded_texts: Arc<Mutex<Vec<String>>>,
}

impl DeliveryStrategy for RecordingStrategy {
    fn strategy_name(&self) -> &'static str {
        "command_harness_recording"
    }

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
        self.recorded_texts
            .lock()
            .expect("recording strategy lock should not be poisoned")
            .push(request.text.clone());
        DeliveryResult::delivered(request.request_id, DeliveryMethod::Unicode)
    }
}

#[derive(Debug)]
struct RejectingStrategy;

impl DeliveryStrategy for RejectingStrategy {
    fn strategy_name(&self) -> &'static str {
        "command_harness_rejecting"
    }

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
        DeliveryResult::failure(
            request.request_id,
            DeliveryFailureReason::InjectionRejected,
            UserVisibleStatus::LimitedTarget,
        )
    }
}

#[derive(Debug)]
struct ClipboardFallbackStrategy;

impl DeliveryStrategy for ClipboardFallbackStrategy {
    fn strategy_name(&self) -> &'static str {
        "command_harness_clipboard_fallback"
    }

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
        DeliveryResult::clipboard_fallback(
            request.request_id,
            DeliveryMethod::ClipboardPaste,
            DeliveryMethod::ClipboardPaste,
        )
    }
}

#[derive(Debug)]
struct ClipboardOnlyStrategy;

impl DeliveryStrategy for ClipboardOnlyStrategy {
    fn strategy_name(&self) -> &'static str {
        "command_harness_clipboard_only"
    }

    fn deliver(&self, request: &DeliveryRequest) -> DeliveryResult {
        DeliveryResult::clipboard_only(request.request_id)
    }
}
