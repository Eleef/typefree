import type { DesktopLocale, DiagnosticsViewModel } from "../../shared/models/desktop-shell";
import { t } from "../../app/locale";
import { escapeHtml } from "../../shared/ui/html";
import { renderHelpBubble } from "../../shared/ui/components";

export function renderDiagnosticsPage(
  viewModel: DiagnosticsViewModel,
  locale: DesktopLocale,
): string {
  return `
    <section class="panel compact-panel diagnostics-window-surface">
      <div class="panel-heading">
        <h2 class="card-header">
          ${escapeHtml(t(locale, "diagnosticsTitle"))}
          ${renderHelpBubble(escapeHtml(t(locale, "diagnosticsIntro")))}
        </h2>
      </div>

      <div class="diagnostics-split-grid">
        <article class="summary-card diagnostics-recent-card">
          <div class="card-header">
            <h3>${escapeHtml(locale === "zh-CN" ? "最近结果" : "Recent results")}</h3>
            ${renderHelpBubble(escapeHtml(viewModel.recentHeadline + " · " + viewModel.recentNextActionLabel))}
          </div>
          <div class="diagnostics-result-row">
            <span class="result-dot is-ok" aria-hidden="true"></span>
            <div>
              <strong>${escapeHtml(viewModel.recentHeadline)}</strong>
              <span>${escapeHtml(viewModel.recentStatusLabel)} · ${escapeHtml(viewModel.recentMethodLabel)}</span>
            </div>
          </div>
          ${
            viewModel.historyItems.length > 0
              ? viewModel.historyItems
                  .slice(0, 3)
                  .map(
                    (item) => `
                      <div class="diagnostics-result-row">
                        <span class="result-dot ${item.diagnosticFamilyTone === "ready" ? "is-ok" : "is-warning"}" aria-hidden="true"></span>
                        <div>
                          <strong>${escapeHtml(item.headline)}</strong>
                          <span>${escapeHtml(item.recordedAtLabel)} · ${escapeHtml(item.statusLabel)}</span>
                        </div>
                      </div>
                    `,
                  )
                  .join("")
              : `<p class="muted" style="font-size: 12px;">${escapeHtml(viewModel.historyEmptyLabel)}</p>`
          }
        </article>

        <div class="diagnostics-side-stack">
          <article class="summary-card diagnostics-status-card">
            <div class="card-header">
              <h3>${escapeHtml(t(locale, "connectionTrace"))}</h3>
              <div class="badge badge-${viewModel.connectionBadgeTone}">
                ${escapeHtml(viewModel.connectionBadgeLabel)}
              </div>
            </div>
            <dl class="meta-list">
              <div>
                <dt>${escapeHtml(t(locale, "activeDevice"))}</dt>
                <dd>${escapeHtml(viewModel.activeDeviceLabel)}</dd>
              </div>
              <div>
                <dt>${escapeHtml(t(locale, "session"))}</dt>
                <dd><code>${escapeHtml(viewModel.activeSessionLabel)}</code></dd>
              </div>
            </dl>
          </article>

          <article class="summary-card diagnostics-status-card">
            <div class="card-header">
              <h3>${escapeHtml(t(locale, "enhancedDiagnostics"))}</h3>
              <div class="badge badge-${viewModel.enhancedTone}">
                ${escapeHtml(viewModel.enhancedBadgeLabel)}
              </div>
            </div>
            <p class="panel-copy">${escapeHtml(viewModel.enhancedStatusLabel)}</p>
            <div class="stack-actions">
              ${
                viewModel.enhancedEnabled
                  ? `
                    <button
                      class="primary-action tertiary action-sm"
                      data-action="disable-enhanced-diagnostics"
                      ${viewModel.enhancedAvailable ? "" : "disabled"}
                    >
                      ${escapeHtml(viewModel.enhancedActionLabel)}
                    </button>
                  `
                  : `
                    <button
                      class="primary-action tertiary action-sm"
                      data-action="enable-enhanced-diagnostics"
                      data-requested-hours="${viewModel.enhancedActionHours ?? ""}"
                      ${viewModel.enhancedAvailable ? "" : "disabled"}
                    >
                      ${escapeHtml(viewModel.enhancedActionLabel)}
                    </button>
                  `
              }
            </div>
          </article>

          <article class="summary-card diagnostics-status-card">
            <div class="card-header">
              <h3>${escapeHtml(t(locale, "exportSupportBundle"))}</h3>
              <div class="badge badge-${viewModel.exportTone}">
                ${escapeHtml(viewModel.exportStatusLabel)}
              </div>
            </div>
            <p class="panel-copy">${escapeHtml(viewModel.exportHeadline)}</p>
            <div class="stack-actions">
              <button
                class="primary-action tertiary action-sm"
                data-action="export-diagnostics"
                ${viewModel.exportAvailable ? "" : "disabled"}
              >
                ${escapeHtml(t(locale, "exportDiagnostics"))}
              </button>
            </div>
          </article>
        </div>
      </div>

      <details class="summary-card minimal-details">
        <summary class="card-header advanced-summary">
          ${escapeHtml(t(locale, "diagnosticsRetention"))}
        </summary>
        <div style="margin-top: 8px; display: grid; gap: 8px;">
          <div class="card-header">
            <h4 style="margin: 0;">${escapeHtml(viewModel.diagnosticsStatusLabel)}</h4>
          </div>
          <dl class="meta-list">
            <div>
              <dt>${escapeHtml(t(locale, "logPath"))}</dt>
              <dd><code>${escapeHtml(viewModel.logPathLabel)}</code></dd>
            </div>
            <div>
              <dt>${escapeHtml(t(locale, "lastRecorded"))}</dt>
              <dd>${escapeHtml(viewModel.lastRecordedLabel)}</dd>
            </div>
          </dl>
        </div>
      </details>

      <details class="summary-card minimal-details">
        <summary class="card-header advanced-summary">
          ${escapeHtml(t(locale, "recentResults"))}
        </summary>
        <div style="margin-top: 8px;">
        ${
          viewModel.historyItems.length > 0
            ? `
              <div class="history-list">
                ${viewModel.historyItems
                  .map(
                    (item) => `
                      <article class="history-card">
                        <div class="card-header" style="margin-bottom: 4px;">
                          <h4 style="margin: 0; color: var(--c-text-primary); font-weight: 600;">${escapeHtml(item.headline)}</h4>
                          <div class="badge badge-${item.diagnosticFamilyTone}">
                            ${escapeHtml(item.diagnosticFamilyLabel)}
                          </div>
                        </div>
                        <div style="font-size: 11px; color: var(--c-text-secondary); margin-bottom: 6px;">
                          ${escapeHtml(item.recordedAtLabel)}
                        </div>
                        <dl class="meta-list">
                          <div>
                            <dt>${escapeHtml(t(locale, "result"))}</dt>
                            <dd>${escapeHtml(item.statusLabel)}</dd>
                          </div>
                          <div>
                            <dt>${escapeHtml(t(locale, "detail"))}</dt>
                            <dd>${escapeHtml(item.detail)}</dd>
                          </div>
                        </dl>
                      </article>
                    `,
                  )
                  .join("")}
              </div>
            `
            : `<p class="muted" style="margin: 0; font-size: 12px;">${escapeHtml(viewModel.historyEmptyLabel)}</p>`
        }
        </div>
      </details>
    </section>
  `;
}
