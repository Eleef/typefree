use serde::Serialize;
use tauri::{AppHandle, State};
use tauri_plugin_autostart::ManagerExt;
use voiceinput_core::{DesktopDeliveryMode, DesktopSettingsSnapshot, PairingEntrySnapshot};

use crate::wiring::app_state::DesktopAppState;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct DesktopControlsSnapshot {
    delivery_mode: DesktopDeliveryMode,
    preferred_locale: String,
    autostart_enabled: bool,
    autostart_available: bool,
    autostart_preference: Option<bool>,
    autostart_prompt_dismissed: bool,
    should_prompt_for_autostart: bool,
    trusted_device_count: usize,
}

#[tauri::command]
pub fn set_delivery_mode(
    delivery_mode: DesktopDeliveryMode,
    app_state: State<'_, DesktopAppState>,
) -> Result<PairingEntrySnapshot, String> {
    app_state
        .pairing_service()
        .set_delivery_mode(delivery_mode)
        .map_err(|error| error.to_string())
}

#[tauri::command]
pub fn get_desktop_settings(
    app_state: State<'_, DesktopAppState>,
    app_handle: AppHandle,
) -> Result<DesktopControlsSnapshot, String> {
    let settings = app_state
        .pairing_service()
        .settings_snapshot()
        .map_err(|error| error.to_string())?;
    Ok(compose_desktop_controls_snapshot(settings, &app_handle))
}

#[tauri::command]
pub fn set_autostart_enabled(
    enabled: bool,
    app_state: State<'_, DesktopAppState>,
    app_handle: AppHandle,
) -> Result<DesktopControlsSnapshot, String> {
    set_autostart_state(&app_handle, enabled)?;
    let settings = app_state
        .pairing_service()
        .set_autostart_preference(enabled)
        .map_err(|error| error.to_string())?;
    Ok(compose_desktop_controls_snapshot(settings, &app_handle))
}

#[tauri::command]
pub fn dismiss_autostart_prompt(
    app_state: State<'_, DesktopAppState>,
    app_handle: AppHandle,
) -> Result<DesktopControlsSnapshot, String> {
    let settings = app_state
        .pairing_service()
        .dismiss_autostart_prompt()
        .map_err(|error| error.to_string())?;
    Ok(compose_desktop_controls_snapshot(settings, &app_handle))
}

#[tauri::command]
pub fn set_desktop_locale(
    preferred_locale: String,
    app_state: State<'_, DesktopAppState>,
    app_handle: AppHandle,
) -> Result<DesktopControlsSnapshot, String> {
    let settings = app_state
        .pairing_service()
        .set_preferred_locale(&preferred_locale)
        .map_err(|error| error.to_string())?;
    Ok(compose_desktop_controls_snapshot(settings, &app_handle))
}

#[tauri::command]
pub fn exit_desktop_shell(app_handle: AppHandle) {
    app_handle.exit(0);
}

pub fn settings_shell_status() -> &'static str {
    "settings-delivery-mode-autostart-live"
}

fn compose_desktop_controls_snapshot(
    settings: DesktopSettingsSnapshot,
    app_handle: &AppHandle,
) -> DesktopControlsSnapshot {
    let autostart_state = app_handle.autolaunch().is_enabled();
    let (autostart_enabled, autostart_available) = match autostart_state {
        Ok(enabled) => (enabled, true),
        Err(_) => (false, false),
    };

    DesktopControlsSnapshot {
        delivery_mode: settings.delivery_mode,
        preferred_locale: settings.preferred_locale,
        autostart_enabled,
        autostart_available,
        autostart_preference: settings.autostart_preference,
        autostart_prompt_dismissed: settings.autostart_prompt_dismissed,
        should_prompt_for_autostart: settings.should_prompt_for_autostart,
        trusted_device_count: settings.trusted_device_count,
    }
}

fn set_autostart_state(app_handle: &AppHandle, enabled: bool) -> Result<(), String> {
    let manager = app_handle.autolaunch();
    if enabled {
        manager.enable().map_err(|error| error.to_string())
    } else {
        manager.disable().map_err(|error| error.to_string())
    }
}
