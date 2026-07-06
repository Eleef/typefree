import type {
  DesktopLocale,
  DesktopSettingsViewModel,
} from "../../shared/models/desktop-shell";
import { t } from "../../app/locale";
import { escapeHtml } from "../../shared/ui/html";
import { renderHelpBubble } from "../../shared/ui/components";

export function renderSettingsPage(
  viewModel: DesktopSettingsViewModel,
  locale: DesktopLocale,
): string {
  return `
    <section class="panel settings-window-surface">
      <div class="panel-heading">
        <h2 class="card-header">
          ${escapeHtml(locale === "zh-CN" ? "设置" : "Settings")}
          ${renderHelpBubble(
            escapeHtml(
              locale === "zh-CN"
                ? "只保留日常需要调整的选项，复杂说明收进气泡和折叠区。"
                : "Only daily options are shown by default. Details stay in bubbles and disclosure areas.",
            ),
          )}
        </h2>
      </div>

      <div class="settings-form-card">
        <div class="settings-form-row">
          <div>
            <h3>${escapeHtml(viewModel.languageLabel)}</h3>
          </div>
          <div class="segmented-row compact-segmented" role="group" aria-label="Display language">
            <button
              class="segment-button ${viewModel.preferredLocale === "zh-CN" ? "active" : ""}"
              data-action="set-desktop-locale"
              data-locale="zh-CN"
            >
              ${escapeHtml(viewModel.languageChineseLabel)}
            </button>
            <button
              class="segment-button ${viewModel.preferredLocale === "en" ? "active" : ""}"
              data-action="set-desktop-locale"
              data-locale="en"
            >
              ${escapeHtml(viewModel.languageEnglishLabel)}
            </button>
          </div>
        </div>

        <div class="settings-form-row">
          <div class="settings-label-with-help">
            <h3>${escapeHtml(locale === "zh-CN" ? "投递模式" : "Delivery mode")}</h3>
            ${renderHelpBubble(
              escapeHtml(
                locale === "zh-CN"
                  ? `${viewModel.deliveryModeLabel} 是当前 Windows 输入策略。`
                : `${viewModel.deliveryModeLabel} is the current Windows delivery strategy.`,
              ),
            )}
          </div>
          <div class="segmented-row compact-segmented" role="group" aria-label="Delivery mode">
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
        </div>

        <div class="settings-form-row">
          <div class="settings-label-with-help">
            <h3>${escapeHtml(locale === "zh-CN" ? "开机启动" : "Launch with Windows")}</h3>
            ${renderHelpBubble(escapeHtml(viewModel.autostartNote))}
          </div>
          <div class="setting-row">
            <button
              class="toggle-button ${viewModel.autostartEnabled ? "active" : ""}"
              data-action="set-autostart-enabled"
              data-autostart-enabled="${viewModel.autostartEnabled ? "false" : "true"}"
              ${viewModel.autostartAvailable ? "" : "disabled"}
              aria-pressed="${viewModel.autostartEnabled ? "true" : "false"}"
            >
              <span></span>
            </button>
          </div>
        </div>

        <div class="settings-form-row">
          <div>
            <h3>${escapeHtml(locale === "zh-CN" ? "可信设备" : "Trusted devices")}</h3>
          </div>
          <span class="settings-value">${escapeHtml(viewModel.trustedDeviceCountLabel)}</span>
        </div>
      </div>

      <details class="summary-card boundary-card minimal-details">
        <summary class="card-header advanced-summary">
          ${escapeHtml(locale === "zh-CN" ? "高级说明" : "Advanced notes")}
        </summary>
        <p class="support-note" style="margin-top: 8px;">
          ${escapeHtml(
            locale === "zh-CN"
              ? "输入降级、诊断导出和支持边界仍然可用，但不占据默认设置页。"
              : "Fallback, diagnostics export, and support boundaries remain available without dominating the default page.",
          )}
        </p>
      </details>
    </section>
  `;
}
