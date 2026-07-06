export type PairingEntryState = "ready" | "expired" | "consumed";

export type CertificateStatus = "generated" | "existing";

export type TrustedDeviceState = "trusted" | "revoked";
export type ConnectionState = "unpaired" | "connecting" | "connected" | "failed";
export type DesktopDeliveryMode = "automatic" | "clipboard_only";
export type DeliveryMethod = "unicode" | "clipboard_paste" | "clipboard_only";
export type DeliveryFailureReason =
  | "capability_limited"
  | "target_unavailable"
  | "clipboard_unavailable"
  | "injection_rejected"
  | "delivery_unavailable"
  | "internal_error";
export type UserVisibleStatus =
  | "delivered"
  | "clipboard_fallback"
  | "clipboard_only"
  | "limited_target"
  | "failed";

export interface DeliveryResultSnapshot {
  readonly request_id: string;
  readonly success_method: DeliveryMethod | null;
  readonly fallback_to: DeliveryMethod | null;
  readonly fail_reason: DeliveryFailureReason | null;
  readonly latency_ms: number;
  readonly user_visible_status: UserVisibleStatus;
}

export interface DeliveryResultSummarySnapshot {
  readonly request_id: string;
  readonly status: UserVisibleStatus;
  readonly status_label: string;
  readonly headline: string;
  readonly detail: string;
  readonly next_action: string;
  readonly method_label: string;
  readonly failure_label: string;
  readonly latency_label: string;
}

export interface RetainedRecoveryTextSnapshot {
  readonly request_id: string;
  readonly status: UserVisibleStatus;
  readonly status_label: string;
  readonly headline: string;
  readonly detail: string;
  readonly next_action: string;
  readonly text: string;
}

export interface DeliveryOverviewSnapshot {
  readonly mode: DesktopDeliveryMode;
  readonly strategy_label: string;
  readonly note: string;
  readonly last_result: DeliveryResultSnapshot | null;
  readonly recent_summary: DeliveryResultSummarySnapshot | null;
  readonly retained_recovery_text: RetainedRecoveryTextSnapshot | null;
}

export interface ConnectionStatusSnapshot {
  readonly state: ConnectionState;
  readonly note: string;
  readonly active_session_id: string | null;
  readonly active_pairing_id: string | null;
  readonly active_device_id: string | null;
  readonly active_phone_name: string | null;
  readonly last_probe_ack_seq: number | null;
  readonly updated_at: number | null;
}

export interface PendingPairRequestSnapshot {
  readonly request_id: string;
  readonly device_id: string;
  readonly phone_name: string;
  readonly app_version: string;
  readonly received_at: number;
}

export interface TrustedDeviceSnapshot {
  readonly pairing_id: string;
  readonly device_id: string;
  readonly display_name: string;
  readonly phone_name: string;
  readonly app_version: string;
  readonly trust_state: TrustedDeviceState;
  readonly paired_at: number;
  readonly last_seen_at: number;
  readonly revoked_at: number | null;
}

export interface PairingEntrySnapshot {
  readonly state: PairingEntryState;
  readonly refresh_required: boolean;
  readonly refresh_reason: string | null;
  readonly pc_id: string;
  readonly pc_name: string;
  readonly endpoint: string | null;
  readonly tls_spki_sha256: string | null;
  readonly expires_at: number | null;
  readonly expires_in_seconds: number | null;
  readonly certificate_status: CertificateStatus;
  readonly qr_payload_json: string | null;
  readonly certificate_note: string;
  readonly cert_directory: string;
  readonly delivery: DeliveryOverviewSnapshot;
  readonly connection: ConnectionStatusSnapshot;
  readonly pending_requests: readonly PendingPairRequestSnapshot[];
  readonly trusted_devices: readonly TrustedDeviceSnapshot[];
  readonly trusted_devices_path: string;
  readonly selected_ipv4: string | null;
  readonly recommended_ipv4: string | null;
  readonly selected_source: PairingEndpointSource;
  readonly selection_note: string | null;
  readonly ip_candidates: readonly PairingIpCandidateSnapshot[];
}

export type PairingEndpointSource = "recommended" | "user_selected";

export interface PairingIpCandidateSnapshot {
  readonly ip: string;
  readonly interface_name: string;
  readonly interface_alias: string;
  readonly is_virtual: boolean;
  readonly is_tunnel_or_vpn: boolean;
  readonly is_loopback_like: boolean;
  readonly priority_score: number;
  readonly priority_label: string;
}

export interface PairingEndpointCandidateViewModel {
  readonly ip: string;
  readonly interfaceName: string;
  readonly alias: string;
  readonly hint: string;
  readonly priorityLabel: string;
  readonly isSelected: boolean;
  readonly isRecommended: boolean;
}

export interface PairingEndpointSummaryViewModel {
  readonly endpoint: string | null;
  readonly selectedIpv4: string | null;
  readonly recommendedIpv4: string | null;
  readonly selectedSource: PairingEndpointSource;
  readonly selectionNote: string | null;
  readonly currentLabel: string;
  readonly summaryLabel: string;
  readonly showUseRecommendedAction: boolean;
  readonly currentCandidate: PairingEndpointCandidateViewModel | null;
  readonly otherCandidates: readonly PairingEndpointCandidateViewModel[];
  readonly candidates: readonly PairingEndpointCandidateViewModel[];
}

export interface PendingPairRequestViewModel {
  readonly requestId: string;
  readonly deviceId: string;
  readonly phoneName: string;
  readonly appVersion: string;
  readonly receivedLabel: string;
}

export interface TrustedDeviceViewModel {
  readonly pairingId: string;
  readonly displayName: string;
  readonly phoneName: string;
  readonly appVersion: string;
  readonly state: TrustedDeviceState;
  readonly pairedLabel: string;
  readonly activityLabel: string;
  readonly revokeLabel: string;
}

export interface PairingPanelViewModel {
  readonly state: PairingEntryState;
  readonly badgeLabel: string;
  readonly badgeTone: "ready" | "warning";
  readonly title: string;
  readonly helperCopy: string;
  readonly actionLabel: string;
  readonly pcName: string;
  readonly pcId: string;
  readonly endpoint: string | null;
  readonly expiresLabel: string;
  readonly fingerprintLabel: string;
  readonly certificateNote: string;
  readonly certDirectory: string;
  readonly trustedDevicesPath: string;
  readonly deliveryMode: DesktopDeliveryMode;
  readonly deliveryModeLabel: string;
  readonly deliveryStrategyLabel: string;
  readonly deliveryNote: string;
  readonly recentDeliveryHeadline: string;
  readonly recentDeliveryStatusLabel: string;
  readonly recentDeliveryStatus: UserVisibleStatus | null;
  readonly recentDeliveryMethodLabel: string;
  readonly recentDeliveryReasonLabel: string;
  readonly recentDeliveryNextActionLabel: string;
  readonly recentDeliveryLatencyLabel: string;
  readonly retainedRecoveryStatusLabel: string | null;
  readonly retainedRecoveryHeadline: string | null;
  readonly retainedRecoveryDetail: string | null;
  readonly retainedRecoveryNextActionLabel: string | null;
  readonly retainedRecoveryText: string | null;
  readonly connectionState: ConnectionState;
  readonly connectionBadgeLabel: string;
  readonly connectionBadgeTone: "ready" | "warning";
  readonly connectionNote: string;
  readonly activeSessionLabel: string;
  readonly activeDeviceLabel: string;
  readonly probeAckLabel: string;
  readonly qrCodeDataUrl: string | null;
  readonly pendingRequests: readonly PendingPairRequestViewModel[];
  readonly trustedDevices: readonly TrustedDeviceViewModel[];
  readonly endpointSummary: PairingEndpointSummaryViewModel;
}
