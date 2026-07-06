import QRCode from "qrcode";

import type { DesktopLocale } from "../../shared/models/desktop-shell";
import type {
  PairingEntrySnapshot,
  PairingEndpointSummaryViewModel,
  PairingPanelViewModel,
  PendingPairRequestViewModel,
  TrustedDeviceViewModel,
} from "../../shared/models/pairing";
import {
  toConnectionBadgeLabel,
  toDeliveryModeLabel,
} from "../../shared/models/desktop-shell";
import { escapeHtml, formatTimestamp } from "../../shared/ui/html";
import { t, tf } from "../../app/locale";
import { renderHelpBubble } from "../../shared/ui/components";

export const pairingPageSummary =
  "QR pairing, trusted-device approval, reusable-session status, and delivery baseline state are live in the shell.";

export async function buildPairingPanelViewModel(
  snapshot: PairingEntrySnapshot,
  locale: DesktopLocale = "zh-CN",
): Promise<PairingPanelViewModel> {
  const recentSummary = snapshot.delivery.recent_summary;
  const retainedRecoveryText = snapshot.delivery.retained_recovery_text;
  const qrCodeDataUrl = snapshot.qr_payload_json
    ? await QRCode.toDataURL(snapshot.qr_payload_json, {
        width: 220,
        margin: 1,
        color: {
          dark: "#16403d",
          light: "#ffffff",
        },
      })
    : null;

  return {
    state: snapshot.state,
    badgeLabel:
      snapshot.pending_requests.length > 0
        ? t(locale, "approvalRequired")
        : snapshot.state === "ready"
          ? t(locale, "readyToScan")
          : snapshot.state === "expired"
            ? t(locale, "expired")
            : t(locale, "used"),
    badgeTone:
      snapshot.pending_requests.length > 0
        ? "warning"
        : snapshot.state === "ready"
          ? "ready"
          : "warning",
    title:
      snapshot.pending_requests.length > 0
        ? t(locale, "approvePhoneOnWindows")
        : snapshot.state === "ready"
          ? t(locale, "scanQrFromAndroid")
          : t(locale, "refreshPairingQr"),
    helperCopy:
      snapshot.pending_requests.length > 0
        ? t(locale, "pairingHelperApproval")
        : snapshot.refresh_reason ??
          t(locale, "pairingHelperReady"),
    actionLabel: t(locale, "refreshPairingQr"),
    pcName: snapshot.pc_name,
    pcId: snapshot.pc_id,
    endpoint: snapshot.endpoint,
    expiresLabel:
      snapshot.state === "ready" && snapshot.expires_in_seconds !== null
        ? tf(locale, "secondsRemaining", { seconds: snapshot.expires_in_seconds })
        : t(locale, "refreshRequired"),
    fingerprintLabel: snapshot.tls_spki_sha256
      ? `${snapshot.tls_spki_sha256.slice(0, 18)}...`
      : t(locale, "unavailable"),
    certificateNote:
      snapshot.certificate_status === "generated"
        ? `${snapshot.certificate_note} ${t(locale, "privateKeyStaysLocal")}`
        : snapshot.certificate_note,
    certDirectory: snapshot.cert_directory,
    trustedDevicesPath: snapshot.trusted_devices_path,
    deliveryMode: snapshot.delivery.mode,
    deliveryModeLabel: toDeliveryModeLabel(snapshot.delivery.mode),
    deliveryStrategyLabel: snapshot.delivery.strategy_label,
    deliveryNote: snapshot.delivery.note,
    recentDeliveryHeadline: recentSummary
      ? recentSummary.headline
      : t(locale, "noRecentDeliveryHeadline"),
    recentDeliveryStatusLabel: recentSummary
      ? recentSummary.status_label
      : t(locale, "noRecentDeliveryResult"),
    recentDeliveryStatus: recentSummary ? recentSummary.status : null,
    recentDeliveryMethodLabel: recentSummary
      ? recentSummary.method_label
      : t(locale, "unavailable"),
    recentDeliveryReasonLabel: recentSummary
      ? recentSummary.detail
      : t(locale, "sendTextForResult"),
    recentDeliveryNextActionLabel: recentSummary
      ? recentSummary.next_action
      : t(locale, "keepBridgeConnectedForResult"),
    recentDeliveryLatencyLabel: recentSummary
      ? recentSummary.latency_label
      : t(locale, "unavailable"),
    retainedRecoveryStatusLabel: retainedRecoveryText
      ? retainedRecoveryText.status_label
      : null,
    retainedRecoveryHeadline: retainedRecoveryText
      ? retainedRecoveryText.headline
      : null,
    retainedRecoveryDetail: retainedRecoveryText
      ? retainedRecoveryText.detail
      : null,
    retainedRecoveryNextActionLabel: retainedRecoveryText
      ? retainedRecoveryText.next_action
      : null,
    retainedRecoveryText: retainedRecoveryText ? retainedRecoveryText.text : null,
    connectionState: snapshot.connection.state,
    connectionBadgeLabel: toConnectionBadgeLabel(snapshot.connection.state, locale),
    connectionBadgeTone:
      snapshot.connection.state === "connected" ? "ready" : "warning",
    connectionNote: snapshot.connection.note,
    activeSessionLabel: snapshot.connection.active_session_id
      ? snapshot.connection.active_session_id
      : t(locale, "noActiveSession"),
    activeDeviceLabel:
      snapshot.connection.active_phone_name ?? snapshot.connection.active_device_id ?? t(locale, "noActiveDevice"),
    probeAckLabel:
      snapshot.connection.last_probe_ack_seq !== null
        ? tf(locale, "ackedClientSeq", { seq: snapshot.connection.last_probe_ack_seq })
        : t(locale, "probeNotAcknowledged"),
    qrCodeDataUrl,
    pendingRequests: snapshot.pending_requests.map(toPendingRequestViewModel),
    trustedDevices: snapshot.trusted_devices.map((device) => toTrustedDeviceViewModel(device, locale)),
    endpointSummary: buildEndpointSummary(snapshot, locale),
  };
}

function buildEndpointSummary(
  snapshot: PairingEntrySnapshot,
  locale: DesktopLocale,
): PairingEndpointSummaryViewModel {
  const candidates = snapshot.ip_candidates.map((candidate) => ({
    ip: candidate.ip,
    interfaceName: candidate.interface_name,
    alias: candidate.interface_alias,
    hint: candidate.is_loopback_like
      ? t(locale, "loopbackAdapter")
      : candidate.is_tunnel_or_vpn
        ? t(locale, "tunnelAdapter")
        : candidate.is_virtual
          ? t(locale, "virtualAdapter")
          : t(locale, "physicalAdapter"),
    priorityLabel: candidate.priority_label,
    isSelected: candidate.ip === snapshot.selected_ipv4,
    isRecommended: candidate.ip === snapshot.recommended_ipv4,
  }));
  const currentCandidate = candidates.find((candidate) => candidate.isSelected) ?? null;
  const otherCandidates = candidates.filter((candidate) => !candidate.isSelected);

  return {
    endpoint: snapshot.endpoint,
    selectedIpv4: snapshot.selected_ipv4,
    recommendedIpv4: snapshot.recommended_ipv4,
    selectedSource: snapshot.selected_source,
    selectionNote: snapshot.selection_note,
    currentLabel:
      snapshot.selected_source === "user_selected" ? t(locale, "selectedByYou") : t(locale, "recommended"),
    summaryLabel:
      snapshot.selected_source === "user_selected"
        ? t(locale, "currentManualNetwork")
        : t(locale, "currentRecommendedNetwork"),
    showUseRecommendedAction:
      snapshot.selected_source === "user_selected" &&
      snapshot.recommended_ipv4 !== null &&
      snapshot.recommended_ipv4 !== snapshot.selected_ipv4,
    currentCandidate,
    otherCandidates,
    candidates,
  };
}

export function renderPairingPanel(
  pairing: PairingPanelViewModel,
  locale: DesktopLocale,
): string {
  const metaRows: [string, string][] = [
    [t(locale, "pcName"), escapeHtml(pairing.pcName)],
    [t(locale, "pcId"), `<code>${escapeHtml(pairing.pcId)}</code>`],
    [
      t(locale, "endpoint"),
      pairing.endpoint
        ? `<code>${escapeHtml(pairing.endpoint)}</code>`
        : `<span class="muted">${escapeHtml(
            locale === "zh-CN"
              ? "刷新后才能让手机扫码。"
              : "Refresh required before a phone can scan.",
          )}</span>`,
    ],
    [t(locale, "expires"), escapeHtml(pairing.expiresLabel)],
    [t(locale, "tlsPin"), `<code>${escapeHtml(pairing.fingerprintLabel)}</code>`],
  ];

  return `
    <section class="pairing-hero" aria-label="Pairing hero">
      <div class="pairing-hero-summary">
        <div class="pairing-hero-copy">
          <div class="hero-title-row">
            <h2>${escapeHtml(pairing.title)}</h2>
            ${renderHelpBubble(escapeHtml(t(locale, "pairingHeroNote")))}
          </div>
          <div class="hero-status">
             <span class="badge badge-${pairing.badgeTone}">${escapeHtml(pairing.badgeLabel)}</span>
             ${renderHelpBubble(escapeHtml(pairing.helperCopy))}
          </div>
        </div>
        <button class="primary-action action-sm" data-action="refresh-pairing">${escapeHtml(pairing.actionLabel)}</button>
      </div>

      <div class="pairing-hero-qr">
        ${
          pairing.qrCodeDataUrl
            ? `<img class="pairing-qr-image" src="${pairing.qrCodeDataUrl}" alt="Pairing QR for ${escapeHtml(pairing.pcName)}" />`
            : `<div class="pairing-qr-empty">
                 <strong>${escapeHtml(t(locale, "qrUnavailable"))}</strong>
                 <p>${escapeHtml(t(locale, "generateFreshToken"))}</p>
               </div>`
        }
      </div>
    </section>

    <section class="pairing-info-strip" aria-label="Pairing summary">
      <article class="info-chip info-network">
        <div class="card-header">
          <p class="eyebrow">${escapeHtml(t(locale, "network"))}</p>
          ${renderHelpBubble(escapeHtml(pairing.endpointSummary.summaryLabel))}
        </div>
        <strong class="info-title">${escapeHtml(pairing.endpointSummary.selectedIpv4 ?? t(locale, "unavailable"))}</strong>
        ${
          pairing.endpointSummary.showUseRecommendedAction
            ? `<div class="stack-actions" style="margin-top: 4px;">
                 <button class="primary-action tertiary action-sm" data-action="reset-pairing-ipv4">${escapeHtml(t(locale, "useRecommendedNetwork"))}</button>
               </div>`
            : ""
        }
      </article>
      <article class="info-chip info-approvals">
        <div class="card-header">
          <p class="eyebrow">${escapeHtml(t(locale, "approval"))}</p>
          ${renderHelpBubble(escapeHtml(pairing.pendingRequests.length > 0 ? t(locale, "approvalContinue") : t(locale, "readyForNewDevice")))}
        </div>
        <strong class="info-title">${escapeHtml(
          pairing.pendingRequests.length > 0
            ? locale === "zh-CN"
              ? `${pairing.pendingRequests.length} ${t(locale, "pendingCountSuffix")}`
              : `${pairing.pendingRequests.length} ${t(locale, "pendingCountSuffix")}`
            : locale === "zh-CN"
              ? t(locale, "noDeviceWaiting")
              : t(locale, "noDeviceWaiting"),
        )}</strong>
        ${
          pairing.pendingRequests.length > 0
            ? `<div class="stack-actions" style="margin-top: 4px;">
                 <button class="primary-action tertiary action-sm" data-action="open-approval-modal">
                   ${escapeHtml(locale === "zh-CN" ? "打开审批弹窗" : "Open approval modal")}
                 </button>
               </div>`
            : ""
        }
      </article>
    </section>

    <details class="pairing-advanced-shell minimal-details">
      <summary class="card-header advanced-summary">
        ${escapeHtml(locale === "zh-CN" ? "高级详情" : "Advanced details")}
      </summary>
      <div class="pairing-advanced-body">
        ${renderAdvancedSections(pairing, metaRows, locale)}
      </div>
    </details>
  `;
}

function renderAdvancedSections(
  pairing: PairingPanelViewModel,
  metaRows: readonly [string, string][],
  locale: DesktopLocale,
): string {
  return `
    <div class="summary-grid">
      ${renderAdvancedCard(t(locale, "pairingPayload"), `
        <dl class="meta-list">
          ${metaRows
            .map(
              ([label, value]) => `<div><dt>${escapeHtml(label)}</dt><dd>${value}</dd></div>`,
            )
            .join("")}
        </dl>
      `)}

      ${renderAdvancedCard(t(locale, "trustAndConnection"), `
        <div class="card-header" style="margin-bottom: 8px;">
          <h4>${escapeHtml(t(locale, "certificateStatus"))}</h4>
          ${renderHelpBubble(escapeHtml(pairing.certificateNote + " " + t(locale, "pairingEndpointBoundary")))}
        </div>
        <div class="badge badge-${pairing.connectionBadgeTone}" style="margin-bottom: 8px;">${escapeHtml(pairing.connectionBadgeLabel)}</div>
        <dl class="meta-list">
          <div>
            <dt>${escapeHtml(t(locale, "activeDevice"))}</dt>
            <dd>${escapeHtml(pairing.activeDeviceLabel)}</dd>
          </div>
          <div>
            <dt>${escapeHtml(t(locale, "session"))}</dt>
            <dd><code>${escapeHtml(pairing.activeSessionLabel)}</code></dd>
          </div>
        </dl>
      `)}

      ${renderAdvancedCard(
        locale === "zh-CN" ? "投递基线" : "Delivery baseline",
        `
        <div class="card-header">
           <div class="badge badge-${pairing.deliveryMode === "clipboard_only" ? "warning" : "ready"}">${escapeHtml(pairing.deliveryModeLabel)}</div>
           ${renderHelpBubble(escapeHtml(pairing.recentDeliveryHeadline))}
        </div>
        <dl class="meta-list" style="margin-top: 8px;">
          <div>
            <dt>${escapeHtml(t(locale, "result"))}</dt>
            <dd>${escapeHtml(pairing.recentDeliveryStatusLabel)}</dd>
          </div>
          <div>
            <dt>${escapeHtml(t(locale, "method"))}</dt>
            <dd>${escapeHtml(pairing.recentDeliveryMethodLabel)}</dd>
          </div>
        </dl>
        ${pairing.retainedRecoveryText
          ? `
            <div class="recovery-block" style="margin-top: 12px;">
              <div class="card-header">
                 <h4>${escapeHtml(pairing.retainedRecoveryHeadline ?? t(locale, "retainedTextHeadline"))}</h4>
              </div>
              <pre class="retained-text" style="margin: 4px 0; font-size: 11px;">${escapeHtml(pairing.retainedRecoveryText)}</pre>
              <div class="stack-actions" style="margin-top: 4px;">
                <button class="primary-action tertiary action-sm" data-action="clear-retained-recovery-text">${escapeHtml(t(locale, "clearRetainedText"))}</button>
              </div>
            </div>
          `
          : ""}
        <div class="stack-actions" style="margin-top: 12px;">
          <button class="primary-action action-sm ${pairing.deliveryMode === "automatic" ? "" : "secondary"}" data-action="set-delivery-mode" data-delivery-mode="automatic">${escapeHtml(t(locale, "automaticMode"))}</button>
          <button class="primary-action action-sm ${pairing.deliveryMode === "clipboard_only" ? "" : "tertiary"}" data-action="set-delivery-mode" data-delivery-mode="clipboard_only">${escapeHtml(t(locale, "clipboardOnlyMode"))}</button>
        </div>
      `,
      )}

      ${renderAdvancedCard(t(locale, "trustedDevices"), `
        ${renderTrustedDevices(pairing.trustedDevices, locale)}
      `)}
    </div>
  `;
}

function renderAdvancedCard(summary: string, content: string): string {
  return `
    <details class="pairing-advanced-card">
      <summary>${escapeHtml(summary)}</summary>
      <div class="pairing-advanced-card-body">
        ${content}
      </div>
    </details>
  `;
}

function renderTrustedDevices(
  devices: readonly TrustedDeviceViewModel[],
  locale: DesktopLocale,
): string {
  if (devices.length === 0) {
    return `<p class="muted" style="margin: 0;">${escapeHtml(t(locale, "noTrustedDevicesYet"))}</p>`;
  }

  return `
    <ul class="device-list">
      ${devices
        .map(
          (device) => `
            <li class="device-card">
              <div style="display: flex; justify-content: space-between; align-items: center;">
                <strong>${escapeHtml(device.displayName)}</strong>
                <div class="badge badge-${device.state === "trusted" ? "ready" : "warning"}">${escapeHtml(device.state === "trusted" ? t(locale, "trusted") : t(locale, "revoked"))}</div>
              </div>
              <div style="font-size: 11px; color: var(--c-text-secondary);">
                ${escapeHtml(device.phoneName)} · App ${escapeHtml(device.appVersion)}
              </div>
              <div style="font-size: 11px; color: var(--c-text-secondary);">
                ${escapeHtml(t(locale, "pairedAt"))} ${escapeHtml(device.pairedLabel)}
              </div>
              ${device.state === "trusted"
                ? `<div class="stack-actions" style="margin-top: 4px;"><button class="primary-action tertiary action-sm" data-action="revoke-device" data-pairing-id="${escapeHtml(device.pairingId)}">${escapeHtml(device.revokeLabel)}</button></div>`
                : ""}
            </li>
          `,
        )
        .join("")}
    </ul>
  `;
}

function toPendingRequestViewModel(
  request: PendingPairRequestViewModel | PairingEntrySnapshot["pending_requests"][number],
): PendingPairRequestViewModel {
  if ("requestId" in request) {
    return request;
  }

  return {
    requestId: request.request_id,
    deviceId: request.device_id,
    phoneName: request.phone_name,
    appVersion: request.app_version,
    receivedLabel: formatTimestamp(request.received_at),
  };
}

function toTrustedDeviceViewModel(
  device: PairingEntrySnapshot["trusted_devices"][number],
  locale: DesktopLocale,
): TrustedDeviceViewModel {
  return {
    pairingId: device.pairing_id,
    displayName: device.display_name,
    phoneName: device.phone_name,
    appVersion: device.app_version,
    state: device.trust_state,
    pairedLabel: formatTimestamp(device.paired_at),
    activityLabel: formatTimestamp(device.last_seen_at),
    revokeLabel: locale === "zh-CN" ? "撤销" : "Revoke",
  };
}
