mod commands {
    pub mod diagnostics;
    pub mod pairing;
    pub mod settings;
}

mod events {
    pub mod emitters;
}

mod wiring {
    pub mod app_state;
    pub mod control_server;
}

use commands::diagnostics::{
    diagnostics_shell_status, disable_enhanced_diagnostics, enable_enhanced_diagnostics,
    export_diagnostics, get_diagnostics_snapshot, get_enhanced_diagnostics_status,
};
use commands::pairing::{
    approve_pairing_request, clear_pairing_ipv4_preference, clear_retained_recovery_text,
    get_connection_status, get_pairing_entry, pairing_shell_status, refresh_pairing_entry,
    reject_pairing_request, revoke_trusted_device, set_pairing_ipv4,
};
use commands::settings::{
    dismiss_autostart_prompt, exit_desktop_shell, get_desktop_settings, set_autostart_enabled,
    set_delivery_mode, set_desktop_locale, settings_shell_status,
};
use events::emitters::bootstrap_event_names;
use serde::Serialize;
use tauri::{
    App, Manager, State, WindowEvent,
    menu::{MenuItem, PredefinedMenuItem},
    tray::TrayIconBuilder,
};
use tauri_plugin_autostart::MacosLauncher;
use wiring::app_state::DesktopAppState;

const TRAY_MENU_OPEN_ID: &str = "open-control-panel";
const TRAY_MENU_QUIT_ID: &str = "quit-voiceinputbridge";

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "snake_case")]
struct BootstrapStatus {
    desktop_shell: &'static str,
    protocol_crate: &'static str,
    pairing_status: &'static str,
    settings_status: &'static str,
    diagnostics_status: &'static str,
    event_names: Vec<&'static str>,
}

#[tauri::command]
fn get_bootstrap_status(app_state: State<'_, DesktopAppState>) -> BootstrapStatus {
    BootstrapStatus {
        desktop_shell: app_state.desktop_shell(),
        protocol_crate: "crates/protocol + crates/core",
        pairing_status: pairing_shell_status(),
        settings_status: settings_shell_status(),
        diagnostics_status: diagnostics_shell_status(),
        event_names: bootstrap_event_names(),
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let app_state = DesktopAppState::bootstrap().expect("desktop pairing core should initialize");

    tauri::Builder::default()
        .manage(app_state)
        .plugin(tauri_plugin_opener::init())
        .setup(|app| {
            app.handle().plugin(tauri_plugin_autostart::init(
                MacosLauncher::LaunchAgent,
                None::<Vec<&str>>,
            ))?;
            configure_tray(app)?;
            Ok(())
        })
        .on_window_event(|window, event| {
            if let WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let _ = window.hide();
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_bootstrap_status,
            get_pairing_entry,
            get_connection_status,
            refresh_pairing_entry,
            clear_retained_recovery_text,
            approve_pairing_request,
            reject_pairing_request,
            revoke_trusted_device,
            set_pairing_ipv4,
            clear_pairing_ipv4_preference,
            set_delivery_mode,
            get_desktop_settings,
            set_desktop_locale,
            set_autostart_enabled,
            dismiss_autostart_prompt,
            exit_desktop_shell,
            get_diagnostics_snapshot,
            export_diagnostics,
            get_enhanced_diagnostics_status,
            enable_enhanced_diagnostics,
            disable_enhanced_diagnostics
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}

fn configure_tray(app: &App) -> tauri::Result<()> {
    let open_item = MenuItem::with_id(
        app,
        TRAY_MENU_OPEN_ID,
        "Open control panel",
        true,
        None::<&str>,
    )?;
    let quit_item = MenuItem::with_id(app, TRAY_MENU_QUIT_ID, "Quit Typefree", true, None::<&str>)?;
    let separator = PredefinedMenuItem::separator(app)?;
    let menu = tauri::menu::Menu::with_items(app, &[&open_item, &separator, &quit_item])?;
    let icon = app
        .default_window_icon()
        .cloned()
        .expect("desktop bundle icon should be present");

    TrayIconBuilder::new()
        .icon(icon)
        .tooltip("Typefree")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_menu_event(|app, event| match event.id.as_ref() {
            TRAY_MENU_OPEN_ID => {
                let _ = show_main_window(app);
            }
            TRAY_MENU_QUIT_ID => {
                app.exit(0);
            }
            _ => {}
        })
        .build(app)?;

    Ok(())
}

fn show_main_window(app_handle: &tauri::AppHandle) -> tauri::Result<()> {
    if let Some(window) = app_handle.get_webview_window("main") {
        window.show()?;
        window.set_focus()?;
    }

    Ok(())
}
