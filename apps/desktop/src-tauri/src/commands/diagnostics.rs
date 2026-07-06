use tauri::State;
use voiceinput_core::{DiagnosticsExportResult, DiagnosticsSnapshot, EnhancedDiagnosticsStatus};

use crate::wiring::app_state::DesktopAppState;

#[tauri::command]
pub fn get_diagnostics_snapshot(
    app_state: State<'_, DesktopAppState>,
) -> Result<DiagnosticsSnapshot, String> {
    app_state
        .pairing_service()
        .diagnostics_snapshot()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn export_diagnostics(
    app_state: State<'_, DesktopAppState>,
) -> Result<DiagnosticsExportResult, String> {
    app_state
        .pairing_service()
        .export_diagnostics()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn get_enhanced_diagnostics_status(
    app_state: State<'_, DesktopAppState>,
) -> Result<EnhancedDiagnosticsStatus, String> {
    app_state
        .pairing_service()
        .enhanced_diagnostics_status()
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn enable_enhanced_diagnostics(
    requested_hours: Option<u8>,
    app_state: State<'_, DesktopAppState>,
) -> Result<EnhancedDiagnosticsStatus, String> {
    app_state
        .pairing_service()
        .enable_enhanced_diagnostics(requested_hours)
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn disable_enhanced_diagnostics(
    app_state: State<'_, DesktopAppState>,
) -> Result<EnhancedDiagnosticsStatus, String> {
    app_state
        .pairing_service()
        .disable_enhanced_diagnostics()
        .map_err(|error| error.to_string())
}

pub fn diagnostics_shell_status() -> &'static str {
    "diagnostics-export-and-temporary-enhanced-mode-live"
}
