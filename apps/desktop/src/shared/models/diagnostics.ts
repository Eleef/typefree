import type { UserVisibleStatus } from "./pairing";

export type DiagnosticFamily =
  | "recognition"
  | "connection"
  | "authentication"
  | "delivery"
  | "capability_boundary"
  | "internal_error";

export type DiagnosticsCaptureLevel = "standard" | "enhanced";

export interface DiagnosticsRecord {
  readonly recorded_at: number;
  readonly request_id: string;
  readonly processing_path: string;
  readonly status: UserVisibleStatus;
  readonly status_label: string;
  readonly headline: string;
  readonly detail: string;
  readonly next_action: string;
  readonly method_label: string;
  readonly failure_label: string;
  readonly latency_label: string;
  readonly latency_ms: number;
  readonly diagnostic_family: DiagnosticFamily | null;
  readonly error_code_name: string | null;
}

export interface RetentionSettings {
  readonly max_recent_summaries: number;
  readonly max_log_bytes: number;
  readonly max_log_age_seconds: number;
}

export interface DiagnosticsSnapshot {
  readonly recent_summaries: readonly DiagnosticsRecord[];
  readonly total_records: number;
  readonly retention_settings: RetentionSettings;
  readonly log_directory: string;
  readonly log_file_path: string;
  readonly log_bytes: number;
  readonly last_recorded_at: number | null;
}

export interface EnhancedDiagnosticsStatus {
  readonly enabled: boolean;
  readonly capture_level: DiagnosticsCaptureLevel;
  readonly expires_at: number | null;
  readonly remaining_seconds: number | null;
  readonly default_duration_hours: number;
  readonly max_duration_hours: number;
  readonly status_label: string;
  readonly detail: string;
  readonly next_action: string;
  readonly extra_signal_labels: readonly string[];
}

export interface DiagnosticsExportResult {
  readonly exported_at: number;
  readonly file_name: string;
  readonly artifact_path: string;
  readonly headline: string;
  readonly detail: string;
  readonly next_action: string;
  readonly includes_enhanced_capture: boolean;
}
