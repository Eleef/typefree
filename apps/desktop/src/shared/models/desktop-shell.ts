import type { CommandBaseline, EventBaseline } from "./status";
import type { ConnectionState, DesktopDeliveryMode, PairingPanelViewModel } from "./pairing";
import type { DesktopRoute } from "../../app/routes";
import type {
  DiagnosticFamily,
} from "./diagnostics";
import {
  connectionBadgeLabel,
  deliveryModeLabel,
  diagnosticFamilyLabel,
  normalizeDesktopLocale,
} from "../../app/locale";

export interface DesktopSettingsSnapshot {
  readonly delivery_mode: DesktopDeliveryMode;
  readonly preferred_locale: DesktopLocale;
  readonly autostart_enabled: boolean;
  readonly autostart_available: boolean;
  readonly autostart_preference: boolean | null;
  readonly autostart_prompt_dismissed: boolean;
  readonly should_prompt_for_autostart: boolean;
  readonly trusted_device_count: number;
}

export interface DesktopSettingsViewModel {
  readonly deliveryMode: DesktopDeliveryMode;
  readonly deliveryModeLabel: string;
  readonly preferredLocale: DesktopLocale;
  readonly languageLabel: string;
  readonly languageChineseLabel: string;
  readonly languageEnglishLabel: string;
  readonly autostartEnabled: boolean;
  readonly autostartAvailable: boolean;
  readonly autostartPreference: boolean | null;
  readonly autostartPreferenceLabel: string;
  readonly autostartPromptDismissed: boolean;
  readonly autostartPromptVisible: boolean;
  readonly autostartStatusLabel: string;
  readonly autostartNote: string;
  readonly trustedDeviceCountLabel: string;
}

export interface TrayPanelViewModel {
  readonly shellStatusLabel: string;
  readonly shellStatusTone: "ready" | "warning";
  readonly connectionBadgeLabel: string;
  readonly connectionBadgeTone: "ready" | "warning";
  readonly connectionNote: string;
  readonly recentHeadline: string;
  readonly recentStatusLabel: string;
  readonly recentMethodLabel: string;
  readonly recentNextActionLabel: string;
  readonly deliveryMode: DesktopDeliveryMode;
  readonly deliveryModeLabel: string;
  readonly pendingApprovalLabel: string;
  readonly trustedDeviceCountLabel: string;
}

export interface DiagnosticsViewModel {
  readonly recentHeadline: string;
  readonly recentStatusLabel: string;
  readonly recentReasonLabel: string;
  readonly recentNextActionLabel: string;
  readonly recentMethodLabel: string;
  readonly recentLatencyLabel: string;
  readonly recentCountLabel: string;
  readonly retentionLabel: string;
  readonly logPathLabel: string;
  readonly logSizeLabel: string;
  readonly lastRecordedLabel: string;
  readonly diagnosticsStatusLabel: string;
  readonly connectionBadgeLabel: string;
  readonly connectionBadgeTone: "ready" | "warning";
  readonly connectionNote: string;
  readonly activeDeviceLabel: string;
  readonly activeSessionLabel: string;
  readonly historyItems: readonly DiagnosticsHistoryItemViewModel[];
  readonly historyEmptyLabel: string;
  readonly exportAvailable: boolean;
  readonly exportTone: "ready" | "warning";
  readonly exportStatusLabel: string;
  readonly exportNote: string;
  readonly exportHeadline: string;
  readonly exportDetail: string;
  readonly exportNextAction: string;
  readonly exportSecondaryHint: string | null;
  readonly enhancedAvailable: boolean;
  readonly enhancedEnabled: boolean;
  readonly enhancedTone: "ready" | "warning";
  readonly enhancedBadgeLabel: string;
  readonly enhancedStatusLabel: string;
  readonly enhancedDetail: string;
  readonly enhancedNextAction: string;
  readonly enhancedRemainingLabel: string;
  readonly enhancedExtraSignals: readonly string[];
  readonly enhancedActionLabel: string;
  readonly enhancedActionHours: number | null;
  readonly supportBoundarySummary: string;
  readonly limitedFallbackGuidance: string;
  readonly isLimitedFallbackResult: boolean;
}

export interface DiagnosticsHistoryItemViewModel {
  readonly requestId: string;
  readonly recordedAtLabel: string;
  readonly statusLabel: string;
  readonly processingPathLabel: string;
  readonly diagnosticFamilyLabel: string;
  readonly diagnosticFamilyTone: "ready" | "warning";
  readonly errorCodeLabel: string;
  readonly headline: string;
  readonly detail: string;
  readonly nextActionLabel: string;
  readonly methodLabel: string;
  readonly failureLabel: string;
}

export interface DesktopStore {
  readonly appName: string;
  readonly status: string;
  readonly locale: DesktopLocale;
  readonly currentRoute: DesktopRoute;
  readonly routes: readonly DesktopRoute[];
  readonly pairing: PairingPanelViewModel;
  readonly settings: DesktopSettingsViewModel;
  readonly tray: TrayPanelViewModel;
  readonly diagnostics: DiagnosticsViewModel;
  readonly commands: readonly CommandBaseline[];
  readonly events: readonly EventBaseline[];
}

export type DesktopLocale = "zh-CN" | "en";

export function toDeliveryModeLabel(mode: DesktopDeliveryMode, locale: DesktopLocale = "zh-CN"): string {
  return deliveryModeLabel(normalizeDesktopLocale(locale), mode);
}

export function toConnectionBadgeLabel(
  state: ConnectionState,
  locale: DesktopLocale = "zh-CN",
): string {
  return connectionBadgeLabel(normalizeDesktopLocale(locale), state);
}

export function toDiagnosticFamilyLabel(
  family: DiagnosticFamily | null,
  locale: DesktopLocale = "zh-CN",
): string {
  return diagnosticFamilyLabel(normalizeDesktopLocale(locale), family);
}
