import { t } from "../../app/locale";
import type { DesktopLocale, TrayPanelViewModel } from "../../shared/models/desktop-shell";
import { escapeHtml } from "../../shared/ui/html";
import { renderHelpBubble } from "../../shared/ui/components";

export function renderTrayPanel(
  viewModel: TrayPanelViewModel,
  locale: DesktopLocale,
): string {
  const latestDetail = viewModel.recentMethodLabel === viewModel.recentStatusLabel
    ? viewModel.recentNextActionLabel
    : `${viewModel.recentMethodLabel} · ${viewModel.recentNextActionLabel}`;

  return `
    <section class="panel desktop-home-surface">
      <article class="summary-card connection-card">
        <div class="connection-row">
          <div class="status-dot ${viewModel.connectionBadgeTone === "ready" ? "is-ready" : "is-warning"}" aria-hidden="true"></div>
          <div class="connection-copy">
            <strong>${escapeHtml(viewModel.connectionBadgeLabel)}</strong>
            <span>${escapeHtml(viewModel.connectionNote)}</span>
          </div>
          <span class="wifi-mark" aria-hidden="true">⌁</span>
        </div>
      </article>

      <article class="summary-card latest-card">
        <div class="card-header">
          <h3>${escapeHtml(t(locale, "latestResult"))}</h3>
          <span class="result-state">${escapeHtml(viewModel.recentStatusLabel)}</span>
        </div>
        <p class="result-headline truncate-text" title="${escapeHtml(viewModel.recentHeadline)}">
          ${escapeHtml(viewModel.recentHeadline)}
        </p>
        ${renderHelpBubble(escapeHtml(latestDetail))}
      </article>

      <article class="summary-card mode-card">
        <div class="card-header">
          <h3>${escapeHtml(locale === "zh-CN" ? "投递模式" : "Delivery mode")}</h3>
          <span class="select-pill">${escapeHtml(viewModel.deliveryModeLabel)}</span>
        </div>
        <div class="segmented-row" role="group" aria-label="Delivery mode">
          <button
            class="segment-button ${viewModel.deliveryMode === "automatic" ? "active" : ""}"
            data-action="set-delivery-mode"
            data-delivery-mode="automatic"
          >
            ${escapeHtml(t(locale, "automatic"))}
          </button>
          <button
            class="segment-button ${viewModel.deliveryMode === "clipboard_only" ? "active" : ""}"
            data-action="set-delivery-mode"
            data-delivery-mode="clipboard_only"
          >
            ${escapeHtml(t(locale, "clipboardOnly"))}
          </button>
        </div>
      </article>

      <div class="tray-shortcuts-grid">
        <button class="icon-action" data-action="navigate" data-route="pairing-page">
          <span aria-hidden="true">＋</span>
          ${escapeHtml(t(locale, "addDevice"))}
        </button>
        <button class="icon-action" data-action="navigate" data-route="settings-page">
          <span aria-hidden="true">⚙</span>
          ${escapeHtml(t(locale, "routeSettings"))}
        </button>
        <button class="icon-action" data-action="navigate" data-route="diagnostics-page">
          <span aria-hidden="true">⌕</span>
          ${escapeHtml(t(locale, "routeDiagnostics"))}
        </button>
        <button class="icon-action" data-action="exit-desktop-shell">
          <span aria-hidden="true">×</span>
          ${escapeHtml(t(locale, "exit"))}
        </button>
      </div>

      <p class="desktop-footnote">${escapeHtml(viewModel.pendingApprovalLabel)} ${escapeHtml(viewModel.trustedDeviceCountLabel)}</p>
    </section>
  `;
}
