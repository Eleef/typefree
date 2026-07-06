use tauri::State;
use voiceinput_core::{ConnectionStatusSnapshot, PairingEntrySnapshot};

use crate::wiring::app_state::DesktopAppState;

#[tauri::command]
pub fn get_pairing_entry(
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .ensure_pairing_entry()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn refresh_pairing_entry(
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .refresh_pairing_entry()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn clear_retained_recovery_text(
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .clear_retained_recovery_text()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn approve_pairing_request(
    request_id: String,
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .approve_pending_request(&request_id)
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn reject_pairing_request(
    request_id: String,
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .reject_pending_request(&request_id)
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn revoke_trusted_device(
    pairing_id: String,
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .revoke_trusted_device(&pairing_id)
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn set_pairing_ipv4(
    ipv4: String,
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .set_pairing_ipv4(&ipv4)
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn clear_pairing_ipv4_preference(
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .clear_pairing_ipv4_preference()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn get_connection_status(
    app_state: State<'_, DesktopAppState>,
) -> Result<ConnectionStatusSnapshot, String> {
    app_state
        .pairing_service()
        .connection_status()
        .map_err(|error| error.to_string())
}

pub fn pairing_shell_status() -> &'static str {
    "pairing-trust-and-reusable-session-live"
}
