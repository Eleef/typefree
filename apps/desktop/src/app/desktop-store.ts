import { desktopRoutes, type DesktopRoute } from "./routes";
import { normalizeDesktopLocale, t, tf } from "./locale";
import type { TauriCommandError } from "../bridge/commands";
import type {
  DesktopLocale,
  DiagnosticsHistoryItemViewModel,
  DesktopSettingsSnapshot,
  DesktopSettingsViewModel,
  DesktopStore,
  DiagnosticsViewModel,
  TrayPanelViewModel,
} from "../shared/models/desktop-shell";
import {
  toDiagnosticFamilyLabel,
  toConnectionBadgeLabel,
  toDeliveryModeLabel,
} from "../shared/models/desktop-shell";
import type {
  DiagnosticsExportResult,
  DiagnosticsSnapshot,
  EnhancedDiagnosticsStatus,
} from "../shared/models/diagnostics";
import { formatTimestamp } from "../shared/ui/html";
import type { PairingPanelViewModel } from "../shared/models/pairing";
import type { CommandBaseline, EventBaseline } from "../shared/models/status";
import {
  isLimitedFallbackStatus,
  limitedFallbackGuidance,
  supportBoundarySummary,
} from "../shared/content/support-boundaries";

interface DesktopStoreOptions {
  readonly currentRoute: DesktopRoute;
  readonly pairing: PairingPanelViewModel;
  readonly settings: DesktopSettingsSnapshot;
  readonly commands: readonly CommandBaseline[];
  readonly events: readonly EventBaseline[];
  readonly diagnostics: DiagnosticsSnapshot;
  readonly enhancedDiagnostics: EnhancedDiagnosticsStatus;
  readonly exportResult: DiagnosticsExportResult | null;
  readonly exportError: TauriCommandError | null;
  readonly enhancedError: TauriCommandError | null;
}

export function createDesktopStore(options: DesktopStoreOptions): DesktopStore {
  const locale = normalizeDesktopLocale(options.settings.preferred_locale);
  const settings = toSettingsViewModel(options.settings, locale);
  const tray = toTrayPanelViewModel(options.pairing, settings, locale);
  const diagnostics = toDiagnosticsViewModel(
    options.pairing,
    options.commands,
    options.diagnostics,
    options.enhancedDiagnostics,
    options.exportResult,
    options.exportError,
    options.enhancedError,
    locale,
  );

  return {
    appName: t(locale, "appName"),
    status: tray.shellStatusLabel,
    locale,
    currentRoute: options.currentRoute,
    routes: desktopRoutes,
    pairing: options.pairing,
    settings,
    tray,
    diagnostics,
    commands: options.commands,
    events: options.events,
  };
}

function toSettingsViewModel(
  snapshot: DesktopStoreOptions["settings"],
  locale: DesktopLocale,
): DesktopSettingsViewModel {
  const autostartPreferenceLabel =
    snapshot.autostart_preference === true
      ? locale === "zh-CN"
        ? "已启用"
        : "Enabled"
      : snapshot.autostart_preference === false
        ? locale === "zh-CN"
          ? "已禁用"
          : "Disabled"
        : snapshot.autostart_prompt_dismissed
          ? locale === "zh-CN"
            ? "已忽略提示"
            : "Prompt dismissed"
          : locale === "zh-CN"
            ? "尚未决定"
            : "Not decided yet";

  const autostartNote = !snapshot.autostart_available
    ? locale === "zh-CN"
      ? "当前桌面端暂时无法控制开机启动。"
      : "Autostart control is currently unavailable on this desktop shell."
    : snapshot.should_prompt_for_autostart
      ? locale === "zh-CN"
        ? "桌面端已经有可信手机，因此现在可以提示是否开启开机启动。"
        : "The desktop now has a trusted phone, so the autostart prompt is available."
      : snapshot.trusted_device_count === 0
        ? locale === "zh-CN"
          ? "只有在第一台可信设备完成配对后，才会建议开启开机启动。"
          : "Autostart is only suggested after the first trusted device is approved."
        : snapshot.autostart_enabled
          ? locale === "zh-CN"
            ? "Windows 登录后会自动启动声桥输入，让桥接保持就绪。"
            : "Typefree will launch after Windows sign-in so the bridge stays ready."
          : locale === "zh-CN"
            ? "当前未开启开机启动，需要时仍可手动打开桌面端。"
            : "Autostart is currently off. You can still open the tray panel manually when needed.";

  return {
    deliveryMode: snapshot.delivery_mode,
    deliveryModeLabel: toDeliveryModeLabel(snapshot.delivery_mode, locale),
    preferredLocale: locale,
    languageLabel: locale === "zh-CN" ? "界面语言" : "Display language",
    languageChineseLabel: t(locale, "languageChinese"),
    languageEnglishLabel: t(locale, "languageEnglish"),
    autostartEnabled: snapshot.autostart_enabled,
    autostartAvailable: snapshot.autostart_available,
    autostartPreference: snapshot.autostart_preference,
    autostartPreferenceLabel,
    autostartPromptDismissed: snapshot.autostart_prompt_dismissed,
    autostartPromptVisible: snapshot.should_prompt_for_autostart,
    autostartStatusLabel: snapshot.autostart_enabled
      ? locale === "zh-CN"
        ? "已启用开机启动。"
        : "Launch on sign-in is enabled."
      : locale === "zh-CN"
        ? "未启用开机启动。"
        : "Launch on sign-in is disabled.",
    autostartNote,
    trustedDeviceCountLabel:
      snapshot.trusted_device_count === 1
        ? locale === "zh-CN"
          ? "已保存 1 台可信设备。"
          : "1 trusted device is stored."
        : locale === "zh-CN"
          ? `已保存 ${snapshot.trusted_device_count} 台可信设备。`
          : `${snapshot.trusted_device_count} trusted devices are stored.`,
  };
}

function toTrayPanelViewModel(
  pairing: PairingPanelViewModel,
  settings: DesktopSettingsViewModel,
  locale: DesktopLocale,
): TrayPanelViewModel {
  const shellStatusLabel =
    pairing.connectionState === "connected"
      ? locale === "zh-CN"
        ? "桥接已连接"
        : "Bridge connected"
      : pairing.pendingRequests.length > 0
        ? locale === "zh-CN"
          ? "等待审批"
          : "Approval pending"
        : pairing.connectionState === "connecting"
            ? locale === "zh-CN"
              ? "桥接连接中"
              : "Bridge connecting"
            : pairing.connectionState === "failed"
              ? locale === "zh-CN"
                ? "桥接需要处理"
                : "Bridge attention needed"
              : pairing.trustedDevices.some((device) => device.state === "trusted")
                ? locale === "zh-CN"
                  ? "可重新连接"
                  : "Ready for reconnect"
                : locale === "zh-CN"
                  ? "等待可信设备"
                  : "Waiting for trusted device";

  return {
    shellStatusLabel,
    shellStatusTone: pairing.connectionState === "connected" ? "ready" : "warning",
    connectionBadgeLabel: toConnectionBadgeLabel(pairing.connectionState),
    connectionBadgeTone: pairing.connectionState === "connected" ? "ready" : "warning",
    connectionNote: pairing.connectionNote,
    recentHeadline: pairing.recentDeliveryHeadline,
    recentStatusLabel: pairing.recentDeliveryStatusLabel,
    recentMethodLabel: pairing.recentDeliveryMethodLabel,
    recentNextActionLabel: pairing.recentDeliveryNextActionLabel,
    deliveryMode: settings.deliveryMode,
    deliveryModeLabel: settings.deliveryModeLabel,
    pendingApprovalLabel:
      pairing.pendingRequests.length === 1
        ? locale === "zh-CN"
          ? "有 1 台手机等待审批。"
          : "1 phone is waiting for approval."
        : pairing.pendingRequests.length > 1
          ? locale === "zh-CN"
            ? `有 ${pairing.pendingRequests.length} 台手机等待审批。`
            : `${pairing.pendingRequests.length} phones are waiting for approval.`
          : locale === "zh-CN"
            ? "当前没有手机等待桌面审批。"
            : "No phone is waiting for desktop approval.",
    trustedDeviceCountLabel: settings.trustedDeviceCountLabel,
  };
}

function toDiagnosticsViewModel(
  pairing: PairingPanelViewModel,
  commands: readonly CommandBaseline[],
  diagnostics: DiagnosticsSnapshot,
  enhancedDiagnostics: EnhancedDiagnosticsStatus,
  exportResult: DiagnosticsExportResult | null,
  exportError: TauriCommandError | null,
  enhancedError: TauriCommandError | null,
  locale: DesktopLocale,
): DiagnosticsViewModel {
  const exportAvailable = isImplemented(commands, "export_diagnostics");
  const enhancedAvailable =
    isImplemented(commands, "get_enhanced_diagnostics_status") &&
    isImplemented(commands, "enable_enhanced_diagnostics") &&
    isImplemented(commands, "disable_enhanced_diagnostics");
  const shouldEscalateToDiagnostics = hasRepeatedBlockingFailures(diagnostics);
  const latestSummary = diagnostics.recent_summaries[0] ?? null;
  const diagnosticsLimitedFallback = isLimitedFallbackStatus(latestSummary?.status ?? null);

  const summaryHeadline = latestSummary?.headline ?? pairing.recentDeliveryHeadline;
  const summaryStatusLabel = latestSummary?.status_label ?? pairing.recentDeliveryStatusLabel;
  const summaryReason = latestSummary?.detail ?? pairing.recentDeliveryReasonLabel;
  const summaryNextAction = latestSummary?.next_action ?? pairing.recentDeliveryNextActionLabel;
  const summaryMethodLabel = latestSummary?.method_label ?? pairing.recentDeliveryMethodLabel;
  const summaryLatencyLabel = latestSummary?.latency_label ?? pairing.recentDeliveryLatencyLabel;
  const retentionDays = Math.round(diagnostics.retention_settings.max_log_age_seconds / 86_400);
  const historyItems: DiagnosticsHistoryItemViewModel[] = diagnostics.recent_summaries.map(
    (summary) => ({
      requestId: summary.request_id,
      recordedAtLabel: formatTimestamp(summary.recorded_at),
      statusLabel: summary.status_label,
      processingPathLabel: toProcessingPathLabel(summary.processing_path, locale),
      diagnosticFamilyLabel: toDiagnosticFamilyLabel(summary.diagnostic_family, locale),
      diagnosticFamilyTone: summary.diagnostic_family ? "warning" : "ready",
      errorCodeLabel:
        summary.error_code_name ??
        (locale === "zh-CN" ? "无错误码" : "No error code"),
      headline: summary.headline,
      detail: summary.detail,
      nextActionLabel: summary.next_action,
      methodLabel: summary.method_label,
      failureLabel: summary.failure_label,
    }),
  );

  return {
    recentHeadline: summaryHeadline,
    recentStatusLabel: summaryStatusLabel,
    recentReasonLabel: summaryReason,
    recentNextActionLabel: summaryNextAction,
    recentMethodLabel: summaryMethodLabel,
    recentLatencyLabel: summaryLatencyLabel,
    recentCountLabel:
      diagnostics.total_records > 0
        ? locale === "zh-CN"
          ? `已保留 ${diagnostics.total_records} 条最近结果，供支持排查使用。`
          : `${diagnostics.total_records} recent results retained for support review.`
        : locale === "zh-CN"
          ? "当前还没有结构化诊断记录。"
          : "No structured diagnostics have been recorded yet.",
    retentionLabel:
      locale === "zh-CN"
        ? `最多保留 ${diagnostics.retention_settings.max_recent_summaries} 条最近结果，并轮转超过 ${retentionDays} 天或超过 ${formatBytes(diagnostics.retention_settings.max_log_bytes)} 的日志。`
        : `Retention keeps up to ${diagnostics.retention_settings.max_recent_summaries} recent results and rotates logs older than ${retentionDays} days or above ${formatBytes(diagnostics.retention_settings.max_log_bytes)}.`,
    logPathLabel:
      diagnostics.log_file_path ||
      (locale === "zh-CN" ? "诊断日志路径不可用。" : "Diagnostics log path unavailable."),
    logSizeLabel:
      diagnostics.log_bytes > 0
        ? locale === "zh-CN"
          ? `当前桌面 JSONL 日志共保存 ${formatBytes(diagnostics.log_bytes)}。`
          : `${formatBytes(diagnostics.log_bytes)} currently stored across desktop JSONL logs.`
        : locale === "zh-CN"
          ? "当前还没有桌面 JSONL 诊断日志。"
          : "No desktop JSONL diagnostics are stored yet.",
    lastRecordedLabel: diagnostics.last_recorded_at
      ? formatTimestamp(diagnostics.last_recorded_at)
      : locale === "zh-CN"
        ? "尚无诊断记录。"
        : "No diagnostics recorded yet.",
    diagnosticsStatusLabel:
      diagnostics.total_records > 0
        ? locale === "zh-CN"
          ? "无需直接读取原始 JSONL，也可以查看最近结果历史。"
          : "Recent result history is available without reading raw JSONL."
        : locale === "zh-CN"
          ? "诊断边界已启用，但当前还没有最近结果历史。"
          : "The diagnostics boundary is live, but no recent result history is stored yet.",
    connectionBadgeLabel: toConnectionBadgeLabel(pairing.connectionState, locale),
    connectionBadgeTone: pairing.connectionState === "connected" ? "ready" : "warning",
    connectionNote: pairing.connectionNote,
    activeDeviceLabel: pairing.activeDeviceLabel,
    activeSessionLabel: pairing.activeSessionLabel,
    historyItems,
    historyEmptyLabel:
      locale === "zh-CN"
        ? "请再执行一次投递，以生成结构化诊断历史。"
        : "Run another delivery attempt to capture structured diagnostics history.",
    exportAvailable,
    ...toExportFeedbackViewModel(
      exportAvailable,
      exportResult,
      exportError,
      shouldEscalateToDiagnostics,
      locale,
    ),
    enhancedAvailable,
    ...toEnhancedFeedbackViewModel(
      enhancedAvailable,
      enhancedDiagnostics,
      enhancedError,
      locale,
    ),
    supportBoundarySummary: supportBoundarySummary(locale),
    limitedFallbackGuidance: limitedFallbackGuidance(locale),
    isLimitedFallbackResult: diagnosticsLimitedFallback,
  };
}

function toExportFeedbackViewModel(
  exportAvailable: boolean,
  exportResult: DiagnosticsExportResult | null,
  exportError: TauriCommandError | null,
  shouldEscalateToDiagnostics: boolean,
  locale: DesktopLocale,
): Pick<
  DiagnosticsViewModel,
  | "exportTone"
  | "exportStatusLabel"
  | "exportNote"
  | "exportHeadline"
  | "exportDetail"
  | "exportNextAction"
  | "exportSecondaryHint"
> {
  if (exportError) {
    return {
      exportTone: "warning",
      exportStatusLabel: t(locale, "needsAttention"),
      exportNote:
        locale === "zh-CN"
          ? "支持包尚未创建，因此当前桌面日志仍只保留在本机。"
          : "The support bundle was not created, so the current desktop logs remain local only.",
      exportHeadline: t(locale, "supportBundleNotCreated"),
      exportDetail: exportError.message,
      exportNextAction:
        exportError.next_action ??
        (locale === "zh-CN"
          ? "检查诊断状态后再重试导出。"
          : "Review diagnostics status and try export again."),
      exportSecondaryHint: null,
    };
  }

  if (exportResult) {
    return {
      exportTone: "ready",
      exportStatusLabel: t(locale, "bundleReady"),
      exportNote: exportResult.includes_enhanced_capture
        ? locale === "zh-CN"
          ? "此包包含当前临时增强诊断窗口。"
          : "This package includes the current temporary enhanced diagnostics window."
        : locale === "zh-CN"
          ? "此包仅包含标准脱敏诊断集。"
          : "This package includes only the standard redacted diagnostics set.",
      exportHeadline: exportResult.headline,
      exportDetail: exportResult.detail,
      exportNextAction: exportResult.next_action,
      exportSecondaryHint:
        locale === "zh-CN"
          ? `已保存为 ${exportResult.file_name}。完整路径：${exportResult.artifact_path}`
          : `Saved as ${exportResult.file_name}. Full path: ${exportResult.artifact_path}`,
    };
  }

  if (exportAvailable) {
    return {
      exportTone: "ready",
      exportStatusLabel: t(locale, "ready"),
      exportNote:
        locale === "zh-CN"
          ? "导出会把保留摘要、已批准的环境数据和脱敏桌面日志打包成隐私安全的 ZIP。"
          : "Export assembles a privacy-safe ZIP from retained summaries, approved environment data, and redacted desktop logs.",
      exportHeadline: shouldEscalateToDiagnostics
        ? locale === "zh-CN"
          ? "检测到重复恢复失败。"
          : "Repeated recovery failure detected."
        : locale === "zh-CN"
          ? "尚未导出支持包。"
          : "No support bundle exported yet.",
      exportDetail: shouldEscalateToDiagnostics
        ? locale === "zh-CN"
          ? "最近多次桌面尝试都没有得到正常投递结果。完成基础恢复后，下一步应导出支持包。"
          : "Several recent desktop attempts ended without a normal delivery result. The export bundle is the next escalation step after simple recovery."
        : locale === "zh-CN"
          ? "复现出需要反馈给维护者的问题后，再执行导出。"
          : "Use export after reproducing the issue you want to share with maintainers.",
      exportNextAction: shouldEscalateToDiagnostics
        ? locale === "zh-CN"
          ? "如果保留的恢复步骤仍无法解决，请导出诊断供支持查看。"
          : "If the retained recovery steps still do not solve it, export diagnostics for support review."
        : locale === "zh-CN"
          ? "仅在需要提供支持包时再触发导出。"
          : "Trigger export only when you need a bundle for support review.",
      exportSecondaryHint: null,
    };
  }

  return {
    exportTone: "warning",
    exportStatusLabel: t(locale, "unavailable"),
    exportNote:
      locale === "zh-CN"
        ? "最近结果历史仍可查看，但桌面端暂时还不能创建打包后的支持包。"
        : "Recent history is still visible, but the desktop shell cannot create a packaged support bundle yet.",
    exportHeadline: t(locale, "supportBundleUnavailable"),
    exportDetail:
      locale === "zh-CN"
        ? "在导出能力恢复之前，请继续使用最近结果历史。"
        : "Keep using the recent result history until export support is restored.",
    exportNextAction:
      locale === "zh-CN"
        ? "再次尝试导出前，请先检查桌面命令可用性。"
        : "Check desktop command availability before trying export again.",
    exportSecondaryHint: null,
  };
}

function hasRepeatedBlockingFailures(diagnostics: DiagnosticsSnapshot): boolean {
  const recentBlockingFailures = diagnostics.recent_summaries
    .slice(0, 3)
    .filter(
      (summary) =>
        summary.status === "clipboard_fallback" ||
        summary.status === "limited_target" ||
        summary.status === "failed",
    );
  return recentBlockingFailures.length >= 2;
}

function toEnhancedFeedbackViewModel(
  enhancedAvailable: boolean,
  enhancedDiagnostics: EnhancedDiagnosticsStatus,
  enhancedError: TauriCommandError | null,
  locale: DesktopLocale,
): Pick<
  DiagnosticsViewModel,
  | "enhancedEnabled"
  | "enhancedTone"
  | "enhancedBadgeLabel"
  | "enhancedStatusLabel"
  | "enhancedDetail"
  | "enhancedNextAction"
  | "enhancedRemainingLabel"
  | "enhancedExtraSignals"
  | "enhancedActionLabel"
  | "enhancedActionHours"
> {
  const enhancedEnabled = enhancedDiagnostics.enabled;
  const enhancedActionLabel = enhancedEnabled
    ? t(locale, "disableEnhancedCapture")
    : tf(locale, "enableEnhancedCaptureHours", {
        hours: enhancedDiagnostics.default_duration_hours,
      });
  const enhancedActionHours = enhancedEnabled ? null : enhancedDiagnostics.default_duration_hours;
  const enhancedRemainingLabel = toEnhancedRemainingLabel(enhancedDiagnostics, locale);

  if (enhancedError) {
    return {
      enhancedEnabled,
      enhancedTone: "warning",
      enhancedBadgeLabel: enhancedEnabled
        ? t(locale, "temporaryCaptureUnchanged")
        : t(locale, "temporaryCaptureUnavailable"),
      enhancedStatusLabel: t(locale, "enhancedUpdateFailed"),
      enhancedDetail: enhancedError.message,
      enhancedNextAction:
        enhancedError.next_action ??
        (locale === "zh-CN"
          ? "桌面状态恢复后，再重试临时采集变更。"
          : "Retry the temporary capture change after the desktop state recovers."),
      enhancedRemainingLabel,
      enhancedExtraSignals: enhancedDiagnostics.extra_signal_labels,
      enhancedActionLabel,
      enhancedActionHours,
    };
  }

  if (!enhancedAvailable) {
    return {
      enhancedEnabled,
      enhancedTone: "warning",
      enhancedBadgeLabel: t(locale, "temporaryCaptureUnavailable"),
      enhancedStatusLabel: t(locale, "enhancedCommandsUnavailable"),
      enhancedDetail:
        locale === "zh-CN"
          ? "桌面端当前无法修改临时诊断采集。"
          : "The desktop shell cannot currently change temporary diagnostics capture.",
      enhancedNextAction:
        locale === "zh-CN"
          ? "先检查命令可用性，再重试。"
          : "Check command availability, then try again.",
      enhancedRemainingLabel,
      enhancedExtraSignals: enhancedDiagnostics.extra_signal_labels,
      enhancedActionLabel,
      enhancedActionHours,
    };
  }

  return {
    enhancedEnabled,
    enhancedTone: enhancedEnabled ? "ready" : "warning",
    enhancedBadgeLabel: enhancedEnabled
      ? t(locale, "temporaryCaptureOn")
      : t(locale, "standardCaptureOnly"),
    enhancedStatusLabel: enhancedDiagnostics.status_label,
    enhancedDetail: enhancedDiagnostics.detail,
    enhancedNextAction: enhancedDiagnostics.next_action,
    enhancedRemainingLabel,
    enhancedExtraSignals: enhancedDiagnostics.extra_signal_labels,
    enhancedActionLabel,
    enhancedActionHours,
  };
}

function isImplemented(commands: readonly CommandBaseline[], name: string): boolean {
  return commands.find((command) => command.name === name)?.status === "implemented";
}

function toEnhancedRemainingLabel(
  status: EnhancedDiagnosticsStatus,
  locale: DesktopLocale,
): string {
  if (!status.enabled) {
    return t(locale, "noTempCaptureWindow");
  }

  if (typeof status.remaining_seconds === "number") {
    return tf(locale, "remainingBeforeDisable", {
      time: formatRemainingSeconds(status.remaining_seconds),
    });
  }

  if (typeof status.expires_at === "number") {
    return tf(locale, "autoDisableAt", {
      time: formatTimestamp(status.expires_at),
    });
  }

  return t(locale, "expiryUnavailable");
}

function formatRemainingSeconds(totalSeconds: number): string {
  const clamped = Math.max(0, totalSeconds);
  const hours = Math.floor(clamped / 3_600);
  const minutes = Math.floor((clamped % 3_600) / 60);

  if (hours > 0 && minutes > 0) {
    return `${hours}h ${minutes}m`;
  }
  if (hours > 0) {
    return `${hours}h`;
  }
  if (minutes > 0) {
    return `${minutes}m`;
  }
  return `${clamped}s`;
}

function toProcessingPathLabel(path: string, locale: DesktopLocale): string {
  switch (path) {
    case "unicode":
      return t(locale, "unicodePath");
    case "clipboard_fallback":
      return t(locale, "clipboardFallback");
    case "clipboard_only":
      return t(locale, "clipboardOnly");
    case "limited_target":
      return t(locale, "limitedTarget");
    case "failed":
      return t(locale, "failedBeforeRecovery");
    default:
      return path;
  }
}

function formatBytes(bytes: number): string {
  if (bytes >= 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }
  if (bytes >= 1024) {
    return `${Math.round(bytes / 1024)} KB`;
  }
  return `${bytes} B`;
}
