import {
  approvePairingRequest,
  clearRetainedRecoveryText,
  dismissAutostartPrompt,
  disableEnhancedDiagnostics,
  enableEnhancedDiagnostics,
  exitDesktopShell,
  exportDiagnostics,
  getDesktopSettings,
  getDiagnosticsSnapshot,
  getEnhancedDiagnosticsStatus,
  getPairingEntry,
  listCommandBaselines,
  refreshPairingEntry,
  rejectPairingRequest,
  revokeTrustedDevice,
  clearPairingIpv4Preference,
  setPairingIpv4,
  setAutostartEnabled,
  setDesktopLocale,
  setDeliveryMode,
  type TauriCommandError,
  type TauriCommandResult,
} from "../bridge/commands";
import { listEventBaselines } from "../bridge/events";
import { createDesktopStore } from "./desktop-store";
import { normalizeDesktopLocale, t } from "./locale";
import { renderAppShell } from "../shared/ui/app-shell";
import { buildPairingPanelViewModel } from "../features/pairing-page";
import type { DesktopRoute } from "./routes";
import type { DesktopSettingsSnapshot } from "../shared/models/desktop-shell";
import type {
  DiagnosticsExportResult,
  DiagnosticsSnapshot,
  EnhancedDiagnosticsStatus,
} from "../shared/models/diagnostics";
import type { PairingEntrySnapshot, PairingPanelViewModel } from "../shared/models/pairing";

const container = document.querySelector<HTMLDivElement>("#app");

if (!container) {
  throw new Error("Desktop bootstrap container is missing.");
}

let refreshInFlight = false;
let refreshQueued = false;
let currentRoute: DesktopRoute = "tray-panel";
let currentPairing: PairingPanelViewModel | null = null;
let currentSettings: DesktopSettingsSnapshot | null = null;
let currentDiagnostics: DiagnosticsSnapshot | null = null;
let currentEnhancedDiagnostics: EnhancedDiagnosticsStatus | null = null;
let currentExportResult: DiagnosticsExportResult | null = null;
let currentExportError: TauriCommandError | null = null;
let currentEnhancedError: TauriCommandError | null = null;
let approvalModalOpen = false;
let approvalModalRequestId: string | null = null;
let approvalModalBusy = false;
let approvalModalError: string | null = null;

const appContainer = container;

void bootstrapDesktop();

async function bootstrapDesktop(): Promise<void> {
  await renderFromCommands();

  window.setInterval(() => {
    void renderFromCommands({ silentError: true });
  }, 1_000);
}

async function renderFromCommands(options: { silentError?: boolean } = {}): Promise<void> {
  if (refreshInFlight) {
    refreshQueued = true;
    return;
  }

  refreshInFlight = true;
  try {
    const [pairingResult, settingsResult, diagnosticsResult, enhancedResult] = await Promise.all([
      getPairingEntry(),
      getDesktopSettings(),
      getDiagnosticsSnapshot(),
      getEnhancedDiagnosticsStatus(),
    ]);
    currentPairing = await toPairingPanelViewModel(pairingResult);
    currentSettings = toDesktopSettingsSnapshot(settingsResult);
    currentDiagnostics = diagnosticsResult.ok ? diagnosticsResult.data : emptyDiagnosticsSnapshot();
    currentEnhancedDiagnostics = enhancedResult.ok
      ? enhancedResult.data
      : emptyEnhancedDiagnosticsStatus();

    if (!pairingResult.ok && !options.silentError) {
      console.error(pairingResult.error.message);
    }
    if (!settingsResult.ok && !options.silentError) {
      console.error(settingsResult.error.message);
    }
    if (!diagnosticsResult.ok && !options.silentError) {
      console.error(diagnosticsResult.error.message);
    }
    if (!enhancedResult.ok) {
      currentEnhancedError = enhancedResult.error;
      if (!options.silentError) {
        console.error(enhancedResult.error.message);
      }
    } else {
      currentEnhancedError = null;
    }

    renderCurrentState();
  } finally {
    refreshInFlight = false;
    if (refreshQueued) {
      refreshQueued = false;
      await renderFromCommands(options);
    }
  }
}

function renderCurrentState(): void {
  if (!currentPairing || !currentSettings) {
    return;
  }

  const store = createDesktopStore({
    currentRoute,
    pairing: currentPairing,
    settings: currentSettings,
    commands: listCommandBaselines(),
    events: listEventBaselines(),
    diagnostics: currentDiagnostics ?? emptyDiagnosticsSnapshot(),
    enhancedDiagnostics: currentEnhancedDiagnostics ?? emptyEnhancedDiagnosticsStatus(),
    exportResult: currentExportResult,
    exportError: currentExportError,
    enhancedError: currentEnhancedError,
  });

  renderAppShell(appContainer, store, {
    open: approvalModalOpen,
    requestId: approvalModalRequestId,
    busy: approvalModalBusy,
    error: approvalModalError,
  }, {
    onNavigate: (route) => {
      currentRoute = route;
      renderCurrentState();
    },
    onRefreshPairing: () => {
      void mutateDesktopState(() => refreshPairingEntry());
    },
    onClearRetainedRecoveryText: () => {
      void mutateDesktopState(() => clearRetainedRecoveryText());
    },
    onOpenApprovalModal: (requestId) => {
      approvalModalOpen = true;
      approvalModalRequestId = requestId ?? currentPairing?.pendingRequests[0]?.requestId ?? null;
      approvalModalError = null;
      renderCurrentState();
    },
    onCloseApprovalModal: () => {
      approvalModalOpen = false;
      approvalModalRequestId = null;
      approvalModalError = null;
      approvalModalBusy = false;
      renderCurrentState();
    },
    onApproveRequest: (requestId) => {
      void processApprovalAction(async () => approvePairingRequest(requestId));
    },
    onRejectRequest: (requestId) => {
      void processApprovalAction(async () => rejectPairingRequest(requestId));
    },
    onRevokeDevice: (pairingId) => {
      void mutateDesktopState(() => revokeTrustedDevice(pairingId));
    },
    onSetDeliveryMode: (deliveryMode) => {
      void mutateDesktopState(() => setDeliveryMode(deliveryMode));
    },
    onSetPairingIpv4: (ipv4) => {
      void mutateDesktopState(() => setPairingIpv4(ipv4));
    },
    onResetPairingIpv4: () => {
      void mutateDesktopState(() => clearPairingIpv4Preference());
    },
    onSetAutostartEnabled: (enabled) => {
      void mutateDesktopState(() => setAutostartEnabled(enabled));
    },
    onSetDesktopLocale: (locale) => {
      void mutateDesktopState(() => setDesktopLocale(locale));
    },
    onDismissAutostartPrompt: () => {
      void mutateDesktopState(() => dismissAutostartPrompt());
    },
    onExportDiagnostics: () => {
      void exportDiagnosticsBundle();
    },
    onEnableEnhancedDiagnostics: (requestedHours) => {
      void changeEnhancedDiagnostics(() => enableEnhancedDiagnostics(requestedHours));
    },
    onDisableEnhancedDiagnostics: () => {
      void changeEnhancedDiagnostics(() => disableEnhancedDiagnostics());
    },
    onExitDesktopShell: () => {
      void exitDesktopShell();
    },
  });
}

async function processApprovalAction(
  action: () => Promise<TauriCommandResult<PairingEntrySnapshot>>,
): Promise<void> {
  approvalModalBusy = true;
  approvalModalError = null;
  renderCurrentState();

  const result = await action();
  approvalModalBusy = false;
  if (!result.ok) {
    approvalModalError = result.error.message;
    await renderFromCommands({ silentError: true });
    return;
  }

  currentPairing = await buildPairingPanelViewModel(
    result.data,
    normalizeDesktopLocale(currentSettings?.preferred_locale),
  );
  syncTrustedDeviceCountFromPairing(result.data);
  const nextRequest = currentPairing.pendingRequests[0] ?? null;
  approvalModalRequestId = nextRequest?.requestId ?? null;
  approvalModalOpen = nextRequest !== null;
  renderCurrentState();
  await renderFromCommands({ silentError: true });
}

async function mutateDesktopState(
  action: () => Promise<TauriCommandResult<unknown>>,
): Promise<void> {
  const result = await action();
  if (!result.ok) {
    console.error(result.error.message);
    await renderFromCommands({ silentError: true });
    return;
  }

  if (isPairingEntrySnapshot(result.data)) {
    currentPairing = await buildPairingPanelViewModel(result.data, normalizeDesktopLocale(currentSettings?.preferred_locale));
    syncTrustedDeviceCountFromPairing(result.data);
    renderCurrentState();
  } else if (isDesktopSettingsSnapshot(result.data)) {
    currentSettings = result.data;
    renderCurrentState();
  }

  await renderFromCommands({ silentError: true });
}

async function exportDiagnosticsBundle(): Promise<void> {
  const result = await exportDiagnostics();
  if (result.ok) {
    currentExportResult = result.data;
    currentExportError = null;
  } else {
    currentExportResult = null;
    currentExportError = result.error;
    console.error(result.error.message);
  }
  await renderFromCommands({ silentError: true });
}

async function changeEnhancedDiagnostics(
  action: () => Promise<TauriCommandResult<EnhancedDiagnosticsStatus>>,
): Promise<void> {
  const result = await action();
  if (result.ok) {
    currentEnhancedDiagnostics = result.data;
    currentEnhancedError = null;
  } else {
    currentEnhancedError = result.error;
    console.error(result.error.message);
  }
  await renderFromCommands({ silentError: true });
}

async function toPairingPanelViewModel(
  pairingResult: TauriCommandResult<PairingEntrySnapshot>,
): Promise<PairingPanelViewModel> {
  if (pairingResult.ok) {
    return buildPairingPanelViewModel(
      pairingResult.data,
      normalizeDesktopLocale(currentSettings?.preferred_locale),
    );
  }

  const locale = normalizeDesktopLocale(currentSettings?.preferred_locale);

  return {
    state: "expired",
    badgeLabel: t(locale, "unavailable"),
    badgeTone: "warning",
    title: t(locale, "pairingEntryUnavailable"),
    helperCopy: pairingResult.error.message,
    actionLabel: t(locale, "retryPairingSetup"),
    pcName: "Typefree",
    pcId: "unavailable",
    endpoint: null,
    expiresLabel: t(locale, "refreshRequired"),
    fingerprintLabel: t(locale, "unavailable"),
    certificateNote: pairingResult.error.next_action ?? t(locale, "pairingUnavailableNextAction"),
    certDirectory: t(locale, "unavailable"),
    trustedDevicesPath: t(locale, "unavailable"),
    deliveryMode: "automatic",
    deliveryModeLabel: t(locale, "automatic"),
    deliveryStrategyLabel: t(locale, "unavailable"),
    deliveryNote:
      locale === "zh-CN"
        ? "桌面投递契约会在配对状态加载后可用。"
        : "Desktop delivery contract is unavailable until pairing state loads.",
    recentDeliveryHeadline:
      locale === "zh-CN" ? "桌面结果不可用" : "Desktop result unavailable",
    recentDeliveryStatusLabel: t(locale, "noRecentDeliveryResult"),
    recentDeliveryStatus: null,
    recentDeliveryMethodLabel: t(locale, "unavailable"),
    recentDeliveryReasonLabel: pairingResult.error.message,
    recentDeliveryNextActionLabel:
      pairingResult.error.next_action ??
      (locale === "zh-CN"
        ? "桌面状态恢复后，再重试配对初始化。"
        : "Retry pairing setup after the desktop state recovers."),
    recentDeliveryLatencyLabel: t(locale, "unavailable"),
    retainedRecoveryStatusLabel: null,
    retainedRecoveryHeadline: null,
    retainedRecoveryDetail: null,
    retainedRecoveryNextActionLabel: null,
    retainedRecoveryText: null,
    connectionState: "failed",
    connectionBadgeLabel: t(locale, "failed"),
    connectionBadgeTone: "warning",
    connectionNote: pairingResult.error.message,
    activeSessionLabel: t(locale, "unavailable"),
    activeDeviceLabel: t(locale, "unavailable"),
    probeAckLabel: t(locale, "unavailable"),
    qrCodeDataUrl: null,
    pendingRequests: [],
    trustedDevices: [],
    endpointSummary: {
      endpoint: null,
      selectedIpv4: null,
      recommendedIpv4: null,
      selectedSource: "recommended",
      selectionNote: null,
      currentLabel: t(locale, "recommended"),
      summaryLabel: t(locale, "currentRecommendedNetwork"),
      showUseRecommendedAction: false,
      currentCandidate: null,
      otherCandidates: [],
      candidates: [],
    },
  };
}

function toDesktopSettingsSnapshot(
  settingsResult: TauriCommandResult<DesktopSettingsSnapshot>,
): DesktopSettingsSnapshot {
  if (settingsResult.ok) {
    return settingsResult.data;
  }

  return {
    delivery_mode: "automatic",
    preferred_locale: "zh-CN",
    autostart_enabled: false,
    autostart_available: false,
    autostart_preference: null,
    autostart_prompt_dismissed: false,
    should_prompt_for_autostart: false,
    trusted_device_count: 0,
  };
}

function isPairingEntrySnapshot(value: unknown): value is PairingEntrySnapshot {
  return (
    typeof value === "object" &&
    value !== null &&
    "pc_id" in value &&
    "pending_requests" in value &&
    "trusted_devices" in value &&
    "connection" in value
  );
}

function isDesktopSettingsSnapshot(value: unknown): value is DesktopSettingsSnapshot {
  return (
    typeof value === "object" &&
    value !== null &&
    "delivery_mode" in value &&
    "autostart_enabled" in value &&
    "trusted_device_count" in value
  );
}

function syncTrustedDeviceCountFromPairing(pairing: PairingEntrySnapshot): void {
  if (!currentSettings) {
    return;
  }

  const trustedDeviceCount = pairing.trusted_devices.filter(
    (device) => device.trust_state === "trusted",
  ).length;
  const shouldPromptForAutostart =
    trustedDeviceCount > 0 &&
    currentSettings.autostart_preference === null &&
    !currentSettings.autostart_prompt_dismissed;

  currentSettings = {
    ...currentSettings,
    trusted_device_count: trustedDeviceCount,
    should_prompt_for_autostart: shouldPromptForAutostart,
  };
}

function emptyDiagnosticsSnapshot(): DiagnosticsSnapshot {
  return {
    recent_summaries: [],
    total_records: 0,
    retention_settings: {
      max_recent_summaries: 50,
      max_log_bytes: 10 * 1024 * 1024,
      max_log_age_seconds: 7 * 24 * 60 * 60,
    },
    log_directory: "",
    log_file_path: "",
    log_bytes: 0,
    last_recorded_at: null,
  };
}

function emptyEnhancedDiagnosticsStatus(): EnhancedDiagnosticsStatus {
  return {
    enabled: false,
    capture_level: "standard",
    expires_at: null,
    remaining_seconds: null,
    default_duration_hours: 4,
    max_duration_hours: 24,
    status_label: t("zh-CN", "enhancedDiagnosticsOff"),
    detail: t("zh-CN", "enhancedDiagnosticsOffDetail"),
    next_action: t("zh-CN", "enhancedDiagnosticsOffNextAction"),
    extra_signal_labels: [
      t("zh-CN", "enhancedExtraSignalSession"),
      t("zh-CN", "enhancedExtraSignalPayload"),
    ],
  };
}
