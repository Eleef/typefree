import { invoke } from "@tauri-apps/api/core";

import type {
  ConnectionStatusSnapshot,
  DesktopDeliveryMode,
  PairingEntrySnapshot,
} from "../shared/models/pairing";
import type { DesktopSettingsSnapshot } from "../shared/models/desktop-shell";
import type {
  DiagnosticsExportResult,
  DiagnosticsSnapshot,
  EnhancedDiagnosticsStatus,
} from "../shared/models/diagnostics";
import type { CommandBaseline } from "../shared/models/status";

export interface TauriCommandError {
  code: string;
  message: string;
  next_action?: string;
}

export type TauriCommandResult<T> =
  | { ok: true; data: T }
  | { ok: false; error: TauriCommandError };

const bootstrapCommands = [
  "get_pairing_entry",
  "refresh_pairing_entry",
  "clear_retained_recovery_text",
  "approve_pairing_request",
  "reject_pairing_request",
  "revoke_trusted_device",
  "set_pairing_ipv4",
  "clear_pairing_ipv4_preference",
  "get_connection_status",
  "set_delivery_mode",
  "get_desktop_settings",
  "set_desktop_locale",
  "set_autostart_enabled",
  "dismiss_autostart_prompt",
  "exit_desktop_shell",
  "get_diagnostics_snapshot",
  "export_diagnostics",
  "get_enhanced_diagnostics_status",
  "enable_enhanced_diagnostics",
  "disable_enhanced_diagnostics",
] as const satisfies readonly string[];

export function listCommandBaselines(): readonly CommandBaseline[] {
  const implemented = new Set([
    "get_pairing_entry",
    "get_connection_status",
    "refresh_pairing_entry",
    "clear_retained_recovery_text",
    "approve_pairing_request",
    "reject_pairing_request",
    "revoke_trusted_device",
    "set_pairing_ipv4",
    "clear_pairing_ipv4_preference",
    "get_diagnostics_snapshot",
    "export_diagnostics",
    "get_enhanced_diagnostics_status",
    "enable_enhanced_diagnostics",
    "disable_enhanced_diagnostics",
    "set_delivery_mode",
    "get_desktop_settings",
    "set_desktop_locale",
    "set_autostart_enabled",
    "dismiss_autostart_prompt",
    "exit_desktop_shell",
  ]);
  return bootstrapCommands.map((name) => ({
    name,
    status: implemented.has(name) ? "implemented" : "placeholder",
  }));
}

export async function getPairingEntry(): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("get_pairing_entry");
}

export async function refreshPairingEntry(): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("refresh_pairing_entry");
}

export async function clearRetainedRecoveryText(): Promise<
  TauriCommandResult<PairingEntrySnapshot>
> {
  return invokeCommand<PairingEntrySnapshot>("clear_retained_recovery_text");
}

export async function getConnectionStatus(): Promise<
  TauriCommandResult<ConnectionStatusSnapshot>
> {
  return invokeCommand<ConnectionStatusSnapshot>("get_connection_status");
}

export async function approvePairingRequest(
  requestId: string,
): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("approve_pairing_request", {
    request_id: requestId,
  });
}

export async function rejectPairingRequest(
  requestId: string,
): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("reject_pairing_request", {
    request_id: requestId,
  });
}

export async function revokeTrustedDevice(
  pairingId: string,
): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("revoke_trusted_device", {
    pairing_id: pairingId,
  });
}

export async function setDeliveryMode(
  deliveryMode: DesktopDeliveryMode,
): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("set_delivery_mode", {
    delivery_mode: deliveryMode,
  });
}

export async function setPairingIpv4(
  ipv4: string,
): Promise<TauriCommandResult<PairingEntrySnapshot>> {
  return invokeCommand<PairingEntrySnapshot>("set_pairing_ipv4", {
    ipv4,
  });
}

export async function clearPairingIpv4Preference(): Promise<
  TauriCommandResult<PairingEntrySnapshot>
> {
  return invokeCommand<PairingEntrySnapshot>("clear_pairing_ipv4_preference");
}

export async function getDesktopSettings(): Promise<TauriCommandResult<DesktopSettingsSnapshot>> {
  return invokeCommand<DesktopSettingsSnapshot>("get_desktop_settings");
}

export async function setAutostartEnabled(
  enabled: boolean,
): Promise<TauriCommandResult<DesktopSettingsSnapshot>> {
  return invokeCommand<DesktopSettingsSnapshot>("set_autostart_enabled", {
    enabled,
  });
}

export async function dismissAutostartPrompt(): Promise<
  TauriCommandResult<DesktopSettingsSnapshot>
> {
  return invokeCommand<DesktopSettingsSnapshot>("dismiss_autostart_prompt");
}

export async function setDesktopLocale(
  preferredLocale: "zh-CN" | "en",
): Promise<TauriCommandResult<DesktopSettingsSnapshot>> {
  return invokeCommand<DesktopSettingsSnapshot>("set_desktop_locale", {
    preferred_locale: preferredLocale,
  });
}

export async function getDiagnosticsSnapshot(): Promise<TauriCommandResult<DiagnosticsSnapshot>> {
  return invokeCommand<DiagnosticsSnapshot>("get_diagnostics_snapshot");
}

export async function getEnhancedDiagnosticsStatus(): Promise<
  TauriCommandResult<EnhancedDiagnosticsStatus>
> {
  return invokeCommand<EnhancedDiagnosticsStatus>("get_enhanced_diagnostics_status");
}

export async function exportDiagnostics(): Promise<TauriCommandResult<DiagnosticsExportResult>> {
  return invokeCommand<DiagnosticsExportResult>("export_diagnostics");
}

export async function enableEnhancedDiagnostics(
  requestedHours?: number,
): Promise<TauriCommandResult<EnhancedDiagnosticsStatus>> {
  return invokeCommand<EnhancedDiagnosticsStatus>("enable_enhanced_diagnostics", {
    requested_hours: requestedHours,
  });
}

export async function disableEnhancedDiagnostics(): Promise<
  TauriCommandResult<EnhancedDiagnosticsStatus>
> {
  return invokeCommand<EnhancedDiagnosticsStatus>("disable_enhanced_diagnostics");
}

export async function exitDesktopShell(): Promise<TauriCommandResult<void>> {
  return invokeCommand<void>("exit_desktop_shell");
}

async function invokeCommand<T>(
  command: string,
  payload?: Record<string, unknown>,
): Promise<TauriCommandResult<T>> {
  try {
    const data = await invoke<T>(command, payload);
    return { ok: true, data };
  } catch (error) {
    return {
      ok: false,
      error: {
        code: "command_failed",
        message: error instanceof Error ? error.message : String(error),
        next_action: "检查桌面端 pairing 状态后重试。",
      },
    };
  }
}
