import { listCommandBaselines } from "../bridge/commands";
import { listEventBaselines } from "../bridge/events";
import { createDesktopStore } from "../app/desktop-store";
import type { DesktopRoute } from "../app/routes";
import { renderAppShell } from "../shared/ui/app-shell";
import type { DesktopSettingsSnapshot } from "../shared/models/desktop-shell";
import type { DiagnosticsSnapshot, EnhancedDiagnosticsStatus } from "../shared/models/diagnostics";
import type { PairingEntrySnapshot } from "../shared/models/pairing";
import { buildPairingPanelViewModel } from "../features/pairing-page";

const container = document.querySelector<HTMLDivElement>("#app");

if (!container) {
  throw new Error("Prototype screenshot container is missing.");
}

const appContainer = container;
document.body.classList.add("prototype-screenshot-mode");

let currentRoute = parseRoute(new URLSearchParams(window.location.search).get("route"));
let approvalModalOpen = new URLSearchParams(window.location.search).get("modal") === "approval";

void renderPrototype();

async function renderPrototype(): Promise<void> {
  const settings = mockSettingsSnapshot();
  const pairing = await buildPairingPanelViewModel(mockPairingSnapshot(), settings.preferred_locale);
  const store = createDesktopStore({
    currentRoute,
    pairing,
    settings,
    commands: listCommandBaselines(),
    events: listEventBaselines(),
    diagnostics: mockDiagnosticsSnapshot(),
    enhancedDiagnostics: mockEnhancedDiagnosticsStatus(),
    exportResult: null,
    exportError: null,
    enhancedError: null,
  });

  renderAppShell(
    appContainer,
    store,
    {
      open: approvalModalOpen,
      requestId: pairing.pendingRequests[0]?.requestId ?? null,
      busy: false,
      error: null,
    },
    {
      onNavigate: (route) => {
        currentRoute = route;
        void renderPrototype();
      },
      onRefreshPairing: noop,
      onClearRetainedRecoveryText: noop,
      onOpenApprovalModal: () => {
        approvalModalOpen = true;
        void renderPrototype();
      },
      onCloseApprovalModal: () => {
        approvalModalOpen = false;
        void renderPrototype();
      },
      onApproveRequest: noop,
      onRejectRequest: noop,
      onRevokeDevice: noop,
      onSetDeliveryMode: noop,
      onSetPairingIpv4: noop,
      onResetPairingIpv4: noop,
      onSetAutostartEnabled: noop,
      onSetDesktopLocale: noop,
      onDismissAutostartPrompt: noop,
      onExportDiagnostics: noop,
      onEnableEnhancedDiagnostics: noop,
      onDisableEnhancedDiagnostics: noop,
      onExitDesktopShell: noop,
    },
  );
}

function parseRoute(value: string | null): DesktopRoute {
  switch (value) {
    case "pairing-page":
    case "settings-page":
    case "diagnostics-page":
    case "tray-panel":
      return value;
    default:
      return "tray-panel";
  }
}

function mockSettingsSnapshot(): DesktopSettingsSnapshot {
  return {
    delivery_mode: "automatic",
    preferred_locale: "zh-CN",
    autostart_enabled: true,
    autostart_available: true,
    autostart_preference: true,
    autostart_prompt_dismissed: false,
    should_prompt_for_autostart: false,
    trusted_device_count: 1,
  };
}

function mockPairingSnapshot(): PairingEntrySnapshot {
  const now = Date.now();
  return {
    state: "ready",
    refresh_required: false,
    refresh_reason: null,
    pc_id: "pc-f73h2k9",
    pc_name: "DESKTOP-F73H2K9",
    endpoint: "wss://192.168.6.100:38473/ws",
    tls_spki_sha256: "3e68c0b2d79b491a4e8b3329349bc0d1b5dd437c1fd3891a65c4e0716f6b9074",
    expires_at: now + 1000 * 60 * 3,
    expires_in_seconds: 180,
    certificate_status: "existing",
    qr_payload_json: JSON.stringify({
      v: 1,
      pc_id: "pc-f73h2k9",
      pc_name: "DESKTOP-F73H2K9",
      endpoint: "wss://192.168.6.100:38473/ws",
      token: "prototype-token",
      exp: Math.floor((now + 1000 * 60 * 3) / 1000),
      tls_spki_sha256: "3e68c0b2d79b491a4e8b3329349bc0d1b5dd437c1fd3891a65c4e0716f6b9074",
    }),
    certificate_note: "本机证书已就绪。",
    cert_directory: "%APPDATA%\\Typefree\\certs",
    trusted_devices_path: "%APPDATA%\\Typefree\\trusted-devices.json",
    delivery: {
      mode: "automatic",
      strategy_label: "自动选择 Unicode 输入，必要时回退剪贴板。",
      note: "默认尝试直接输入到当前 Windows 焦点窗口。",
      last_result: {
        request_id: "delivery-prototype",
        success_method: "unicode",
        fallback_to: null,
        fail_reason: null,
        latency_ms: 42,
        user_visible_status: "delivered",
      },
      recent_summary: {
        request_id: "delivery-prototype",
        status: "delivered",
        status_label: "已送达",
        headline: "刚刚同步了一段文本",
        detail: "Windows 已收到来自手机的输入内容。",
        next_action: "保持当前连接即可继续输入。",
        method_label: "Unicode 直接输入",
        failure_label: "无",
        latency_label: "42 ms",
      },
      retained_recovery_text: null,
    },
    connection: {
      state: "connected",
      note: "手机已连接，可以直接输入。",
      active_session_id: "session-prototype",
      active_pairing_id: "pairing-vivo-x90",
      active_device_id: "android-10af191l8m000ch",
      active_phone_name: "vivo X90",
      last_probe_ack_seq: 8,
      updated_at: now,
    },
    pending_requests: [
      {
        request_id: "approval-vivo-x90",
        device_id: "android-10af191l8m000ch",
        phone_name: "vivo X90",
        app_version: "0.1.0+1",
        received_at: now - 1000 * 35,
      },
    ],
    trusted_devices: [
      {
        pairing_id: "pairing-vivo-x90",
        device_id: "android-10af191l8m000ch",
        display_name: "vivo X90",
        phone_name: "vivo X90",
        app_version: "0.1.0+1",
        trust_state: "trusted",
        paired_at: now - 1000 * 60 * 12,
        last_seen_at: now - 1000 * 20,
        revoked_at: null,
      },
    ],
    selected_ipv4: "192.168.6.100",
    recommended_ipv4: "192.168.6.100",
    selected_source: "recommended",
    selection_note: "推荐使用当前局域网物理网卡。",
    ip_candidates: [
      {
        ip: "192.168.6.100",
        interface_name: "Wi-Fi",
        interface_alias: "WLAN",
        is_virtual: false,
        is_tunnel_or_vpn: false,
        is_loopback_like: false,
        priority_score: 100,
        priority_label: "推荐",
      },
      {
        ip: "10.222.222.1",
        interface_name: "WireGuard Tunnel",
        interface_alias: "WireGuard",
        is_virtual: false,
        is_tunnel_or_vpn: true,
        is_loopback_like: false,
        priority_score: 28,
        priority_label: "隧道/VPN",
      },
      {
        ip: "172.28.80.1",
        interface_name: "vEthernet (WSL)",
        interface_alias: "WSL",
        is_virtual: true,
        is_tunnel_or_vpn: false,
        is_loopback_like: false,
        priority_score: 18,
        priority_label: "虚拟网卡",
      },
    ],
  };
}

function mockDiagnosticsSnapshot(): DiagnosticsSnapshot {
  const now = Date.now();
  return {
    recent_summaries: [
      {
        recorded_at: now - 1000 * 20,
        request_id: "delivery-prototype",
        processing_path: "unicode",
        status: "delivered",
        status_label: "已送达",
        headline: "Unicode 直接输入成功",
        detail: "Windows 当前焦点窗口已收到文本。",
        next_action: "继续保持手机连接。",
        method_label: "Unicode",
        failure_label: "无",
        latency_label: "42 ms",
        latency_ms: 42,
        diagnostic_family: null,
        error_code_name: null,
      },
      {
        recorded_at: now - 1000 * 60 * 2,
        request_id: "delivery-previous",
        processing_path: "clipboard_only",
        status: "clipboard_only",
        status_label: "剪贴板模式",
        headline: "文本已写入剪贴板",
        detail: "当前设置选择了剪贴板模式。",
        next_action: "如需直接输入，请切回自动模式。",
        method_label: "Clipboard",
        failure_label: "无",
        latency_label: "35 ms",
        latency_ms: 35,
        diagnostic_family: "delivery",
        error_code_name: null,
      },
    ],
    total_records: 2,
    retention_settings: {
      max_recent_summaries: 50,
      max_log_bytes: 10 * 1024 * 1024,
      max_log_age_seconds: 7 * 24 * 60 * 60,
    },
    log_directory: "%APPDATA%\\Typefree\\logs",
    log_file_path: "%APPDATA%\\Typefree\\logs\\diagnostics.jsonl",
    log_bytes: 4096,
    last_recorded_at: now - 1000 * 20,
  };
}

function mockEnhancedDiagnosticsStatus(): EnhancedDiagnosticsStatus {
  return {
    enabled: false,
    capture_level: "standard",
    expires_at: null,
    remaining_seconds: null,
    default_duration_hours: 4,
    max_duration_hours: 24,
    status_label: "标准诊断",
    detail: "当前只保留必要诊断信息。",
    next_action: "只有排查问题时才开启增强诊断。",
    extra_signal_labels: ["会话状态", "投递路径"],
  };
}

function noop(): void {}
