use std::env;
use std::sync::{Arc, mpsc};
use std::thread;
use std::time::Duration;

use serde::Serialize;
use tiny_http::{Header, Method, Request, Response, Server, StatusCode};
use voiceinput_core::{DesktopDeliveryMode, PairingEntrySnapshot, PairingService};

const CONTROL_PORT_ENV: &str = "VOICEINPUTBRIDGE_CONTROL_PORT";
const CONTROL_BIND_ADDR: &str = "127.0.0.1";

pub struct DesktopControlServer {
    shutdown_tx: Option<mpsc::Sender<()>>,
    join_handle: Option<thread::JoinHandle<()>>,
}

impl DesktopControlServer {
    pub fn maybe_start(pairing_service: Arc<PairingService>) -> Result<Option<Self>, String> {
        let Some(port) = control_port_from_environment()? else {
            return Ok(None);
        };

        let bind_addr = format!("{CONTROL_BIND_ADDR}:{port}");
        let server = Server::http(&bind_addr).map_err(|error| error.to_string())?;
        let (shutdown_tx, shutdown_rx) = mpsc::channel::<()>();

        let join_handle = thread::Builder::new()
            .name("voiceinput-desktop-control".to_owned())
            .spawn(move || {
                loop {
                    if shutdown_rx.try_recv().is_ok() {
                        break;
                    }

                    match server.recv_timeout(Duration::from_millis(200)) {
                        Ok(Some(request)) => {
                            handle_request(request, pairing_service.clone());
                        }
                        Ok(None) => {}
                        Err(_) => break,
                    }
                }
            })
            .map_err(|error| error.to_string())?;

        Ok(Some(Self {
            shutdown_tx: Some(shutdown_tx),
            join_handle: Some(join_handle),
        }))
    }
}

impl Drop for DesktopControlServer {
    fn drop(&mut self) {
        if let Some(shutdown_tx) = self.shutdown_tx.take() {
            let _ = shutdown_tx.send(());
        }
        if let Some(join_handle) = self.join_handle.take() {
            let _ = join_handle.join();
        }
    }
}

fn control_port_from_environment() -> Result<Option<u16>, String> {
    let Ok(raw) = env::var(CONTROL_PORT_ENV) else {
        return Ok(None);
    };
    if raw.trim().is_empty() {
        return Ok(None);
    }
    let port = raw
        .trim()
        .parse::<u16>()
        .map_err(|_| format!("{CONTROL_PORT_ENV} must be a valid TCP port"))?;
    if port == 0 {
        return Err(format!("{CONTROL_PORT_ENV} must be greater than zero"));
    }
    Ok(Some(port))
}

fn handle_request(mut request: Request, pairing_service: Arc<PairingService>) {
    let method = request.method().clone();
    let url = request.url().to_owned();

    let response = match (method, url.as_str()) {
        (Method::Get, "/health") => json_ok(&serde_json::json!({
            "surface": "desktop-control",
        })),
        (Method::Get, "/pairing-entry") => respond_result(
            pairing_service
                .ensure_pairing_entry()
                .map_err(|error| error.to_string()),
        ),
        (Method::Post, "/pairing-entry/refresh") => respond_result(
            pairing_service
                .refresh_pairing_entry()
                .map_err(|error| error.to_string()),
        ),
        (Method::Post, "/pairing-ipv4/reset") => respond_result(
            pairing_service
                .clear_pairing_ipv4_preference()
                .map_err(|error| error.to_string()),
        ),
        (Method::Post, path) if path.starts_with("/pairing-ipv4/") => {
            let ipv4 = path.trim_start_matches("/pairing-ipv4/");
            respond_result(
                pairing_service
                    .set_pairing_ipv4(ipv4)
                    .map_err(|error| error.to_string()),
            )
        }
        (Method::Post, "/pairing-entry/approve-first") => {
            respond_result(approve_first_pending_request(&pairing_service))
        }
        (Method::Post, "/trusted-devices/revoke-first") => {
            respond_result(revoke_first_trusted_device(&pairing_service))
        }
        (Method::Get, "/connection-status") => respond_result(
            pairing_service
                .connection_status()
                .map_err(|error| error.to_string()),
        ),
        (Method::Get, "/diagnostics/snapshot") => respond_result(
            pairing_service
                .diagnostics_snapshot()
                .map_err(|error| error.to_string()),
        ),
        (Method::Get, "/diagnostics/enhanced-status") => respond_result(
            pairing_service
                .enhanced_diagnostics_status()
                .map_err(|error| error.to_string()),
        ),
        (Method::Post, "/diagnostics/export") => respond_result(
            pairing_service
                .export_diagnostics()
                .map_err(|error| error.to_string()),
        ),
        (Method::Post, path) if path.starts_with("/settings/delivery-mode/") => {
            let mode = path.trim_start_matches("/settings/delivery-mode/");
            respond_result(set_delivery_mode(&pairing_service, mode))
        }
        (Method::Post, "/echo") => {
            let mut body = String::new();
            if let Err(error) = request.as_reader().read_to_string(&mut body) {
                request
                    .respond(json_error(StatusCode(400), &error.to_string(), None))
                    .ok();
                return;
            }
            json_ok(&serde_json::json!({ "body": body }))
        }
        _ => json_error(StatusCode(404), "desktop control route not found", None),
    };

    let _ = request.respond(response);
}

fn approve_first_pending_request(
    pairing_service: &PairingService,
) -> Result<PairingEntrySnapshot, String> {
    let entry = pairing_service
        .ensure_pairing_entry()
        .map_err(|error| error.to_string())?;
    let Some(first_pending) = entry.pending_requests.first() else {
        return Err("no pending pairing request is waiting for approval".to_owned());
    };
    pairing_service
        .approve_pending_request(&first_pending.request_id)
        .map_err(|error| error.to_string())
}

fn revoke_first_trusted_device(
    pairing_service: &PairingService,
) -> Result<PairingEntrySnapshot, String> {
    let entry = pairing_service
        .ensure_pairing_entry()
        .map_err(|error| error.to_string())?;
    let Some(first_device) = entry.trusted_devices.first() else {
        return Err("no trusted desktop binding is stored yet".to_owned());
    };
    pairing_service
        .revoke_trusted_device(&first_device.pairing_id)
        .map_err(|error| error.to_string())
}

fn set_delivery_mode(
    pairing_service: &PairingService,
    raw_mode: &str,
) -> Result<PairingEntrySnapshot, String> {
    let mode = match raw_mode {
        "automatic" => DesktopDeliveryMode::Automatic,
        "clipboard_only" => DesktopDeliveryMode::ClipboardOnly,
        _ => {
            return Err(
                "unsupported delivery mode; expected automatic or clipboard_only".to_owned(),
            );
        }
    };

    pairing_service
        .set_delivery_mode(mode)
        .map_err(|error| error.to_string())
}

fn respond_result<T>(result: Result<T, String>) -> Response<std::io::Cursor<Vec<u8>>>
where
    T: Serialize,
{
    match result {
        Ok(value) => json_ok(&value),
        Err(error) => json_error(StatusCode(400), &error, None),
    }
}

fn json_ok<T>(value: &T) -> Response<std::io::Cursor<Vec<u8>>>
where
    T: Serialize,
{
    json_response(
        StatusCode(200),
        &OkEnvelope {
            status: "ok",
            data: value,
        },
    )
}

fn json_error(
    status: StatusCode,
    error: &str,
    step: Option<&str>,
) -> Response<std::io::Cursor<Vec<u8>>> {
    json_response(
        status,
        &ErrorEnvelope {
            status: "error",
            error: error.to_owned(),
            step: step.map(|value| value.to_owned()),
        },
    )
}

fn json_response<T>(status: StatusCode, value: &T) -> Response<std::io::Cursor<Vec<u8>>>
where
    T: Serialize,
{
    let body = serde_json::to_vec_pretty(value).unwrap_or_else(|_| b"{}".to_vec());
    let content_type =
        Header::from_bytes("Content-Type", "application/json; charset=utf-8").unwrap();
    Response::from_data(body)
        .with_status_code(status)
        .with_header(content_type)
}

#[derive(Debug, Serialize)]
struct OkEnvelope<'a, T>
where
    T: Serialize,
{
    status: &'static str,
    data: &'a T,
}

#[derive(Debug, Serialize)]
struct ErrorEnvelope {
    status: &'static str,
    error: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    step: Option<String>,
}
