import type { DesktopDeliveryMode } from "../models/pairing";
import type { DesktopRoute } from "../../app/routes";
import type { DesktopLocale, DesktopStore } from "../models/desktop-shell";
import { renderDiagnosticsPage } from "../../features/diagnostics-page";
import { renderPairingPanel } from "../../features/pairing-page";
import { renderSettingsPage } from "../../features/settings-page";
import { renderTrayPanel } from "../../features/tray-panel";
import { routeLabel } from "../../app/locale";
import { escapeHtml } from "./html";

interface RenderAppShellOptions {
  readonly onNavigate: (route: DesktopRoute) => void;
  readonly onRefreshPairing: () => void;
  readonly onClearRetainedRecoveryText: () => void;
  readonly onOpenApprovalModal: (requestId?: string) => void;
  readonly onCloseApprovalModal: () => void;
  readonly onApproveRequest: (requestId: string) => void;
  readonly onRejectRequest: (requestId: string) => void;
  readonly onRevokeDevice: (pairingId: string) => void;
  readonly onSetDeliveryMode: (deliveryMode: DesktopDeliveryMode) => void;
  readonly onSetPairingIpv4: (ipv4: string) => void;
  readonly onResetPairingIpv4: () => void;
  readonly onSetAutostartEnabled: (enabled: boolean) => void;
  readonly onSetDesktopLocale: (locale: DesktopLocale) => void;
  readonly onDismissAutostartPrompt: () => void;
  readonly onExportDiagnostics: () => void;
  readonly onEnableEnhancedDiagnostics: (requestedHours?: number) => void;
  readonly onDisableEnhancedDiagnostics: () => void;
  readonly onExitDesktopShell: () => void;
}

interface ApprovalModalState {
  readonly open: boolean;
  readonly requestId: string | null;
  readonly busy: boolean;
  readonly error: string | null;
}

export function renderAppShell(
  container: HTMLElement,
  store: DesktopStore,
  approvalModal: ApprovalModalState,
  options: RenderAppShellOptions,
): void {
  const activeRequest =
    store.pairing.pendingRequests.find((request) => request.requestId === approvalModal.requestId) ??
    store.pairing.pendingRequests[0] ??
    null;

  container.innerHTML = `
    <main class="app-shell ${approvalModal.open ? "modal-open" : ""}">
      <section class="shell-window" aria-label="Typefree desktop window">
        <header class="shell-titlebar">
          <div class="shell-title-group">
            <span class="platform-mark" aria-hidden="true">⊞</span>
            <h1>${escapeHtml(store.appName)}</h1>
          </div>
          <div class="window-controls" aria-hidden="true">
            <span>−</span>
            <span>×</span>
          </div>
        </header>

        <section class="shell-header">
          <div class="shell-status-copy">
            <span class="status-dot ${store.tray.shellStatusTone === "ready" ? "is-ready" : "is-warning"}" aria-hidden="true"></span>
            <span>${escapeHtml(store.status)}</span>
          </div>
          <div class="badge badge-${store.tray.shellStatusTone}">
            ${escapeHtml(store.tray.connectionBadgeLabel)}
          </div>
        </section>

        <nav class="route-nav" aria-label="Desktop surfaces">
          ${store.routes
            .map(
              (route) => `
                <button
                  class="nav-button ${route === store.currentRoute ? "active" : ""}"
                  data-action="navigate"
                  data-route="${route}"
                  aria-current="${route === store.currentRoute ? "page" : "false"}"
                >
                  ${escapeHtml(routeLabel(store.locale, route))}
                </button>
              `,
            )
            .join("")}
        </nav>

        <section class="route-content" aria-label="Desktop route content">
          ${renderCurrentRoute(store)}
        </section>
      </section>

      ${renderApprovalModal(store, approvalModal, activeRequest)}
    </main>
  `;

  bindActionListeners(container, options);
  bindHelpBubbles(container);
  bindApprovalModalKeyboard(container, options);
}

function bindActionListeners(container: HTMLElement, options: RenderAppShellOptions) {
  container
    .querySelectorAll<HTMLButtonElement>("[data-action='navigate']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const route = button.dataset.route;
        if (
          route === "tray-panel" ||
          route === "pairing-page" ||
          route === "settings-page" ||
          route === "diagnostics-page"
        ) {
          options.onNavigate(route);
        }
      });
    });

  container
    .querySelector<HTMLButtonElement>("[data-action='refresh-pairing']")
    ?.addEventListener("click", options.onRefreshPairing);

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='clear-retained-recovery-text']")
    .forEach((button) => {
      button.addEventListener("click", options.onClearRetainedRecoveryText);
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='open-approval-modal']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const requestId = button.dataset.requestId;
        options.onOpenApprovalModal(requestId);
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='close-approval-modal']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        options.onCloseApprovalModal();
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='approve-request']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const requestId = button.dataset.requestId;
        if (requestId) {
          options.onApproveRequest(requestId);
        }
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='reject-request']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const requestId = button.dataset.requestId;
        if (requestId) {
          options.onRejectRequest(requestId);
        }
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='revoke-device']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const pairingId = button.dataset.pairingId;
        if (pairingId) {
          options.onRevokeDevice(pairingId);
        }
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='set-delivery-mode']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const deliveryMode = button.dataset.deliveryMode;
        if (deliveryMode === "automatic" || deliveryMode === "clipboard_only") {
          options.onSetDeliveryMode(deliveryMode);
        }
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='set-pairing-ipv4']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const ipv4 = button.dataset.ipv4;
        if (ipv4) {
          options.onSetPairingIpv4(ipv4);
        }
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='reset-pairing-ipv4']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        options.onResetPairingIpv4();
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='set-desktop-locale']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const locale = button.dataset.locale;
        if (locale === "zh-CN" || locale === "en") {
          options.onSetDesktopLocale(locale);
        }
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='set-autostart-enabled']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        options.onSetAutostartEnabled(button.dataset.autostartEnabled === "true");
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='dismiss-autostart-prompt']")
    .forEach((button) => {
      button.addEventListener("click", options.onDismissAutostartPrompt);
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='export-diagnostics']")
    .forEach((button) => {
      button.addEventListener("click", options.onExportDiagnostics);
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='enable-enhanced-diagnostics']")
    .forEach((button) => {
      button.addEventListener("click", () => {
        const requestedHours = button.dataset.requestedHours;
        options.onEnableEnhancedDiagnostics(
          requestedHours ? Number.parseInt(requestedHours, 10) : undefined,
        );
      });
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='disable-enhanced-diagnostics']")
    .forEach((button) => {
      button.addEventListener("click", options.onDisableEnhancedDiagnostics);
    });

  container
    .querySelectorAll<HTMLButtonElement>("[data-action='exit-desktop-shell']")
    .forEach((button) => {
      button.addEventListener("click", options.onExitDesktopShell);
    });
}

function renderCurrentRoute(store: DesktopStore): string {
  switch (store.currentRoute) {
    case "tray-panel":
      return renderTrayPanel(store.tray, store.locale);
    case "settings-page":
      return renderSettingsPage(store.settings, store.locale);
    case "diagnostics-page":
      return renderDiagnosticsPage(store.diagnostics, store.locale);
    default:
      return renderPairingPanel(store.pairing, store.locale);
  }
}

function renderApprovalModal(
  store: DesktopStore,
  approvalModal: ApprovalModalState,
  activeRequest: DesktopStore["pairing"]["pendingRequests"][number] | null,
): string {
  if (!approvalModal.open) {
    return "";
  }

  const modalContent = activeRequest
    ? `
      <header class="approval-window-titlebar">
        <h2 id="approval-modal-title">${escapeHtml(store.locale === "zh-CN" ? "设备配对请求" : "Device pairing request")}</h2>
        <button class="window-close-button" data-action="close-approval-modal" aria-label="${escapeHtml(store.locale === "zh-CN" ? "关闭" : "Close")}">×</button>
      </header>
      <div class="approval-window-body">
        <div class="approval-device-row">
          <div class="approval-phone-mark" aria-hidden="true">▯</div>
          <div>
            <p class="eyebrow">${escapeHtml(store.locale === "zh-CN" ? "来自 Android 设备" : "From Android device")}</p>
            <strong>${escapeHtml(activeRequest.phoneName)}</strong>
          </div>
        </div>
        <dl class="approval-meta-list">
          <div>
            <dt>${escapeHtml(store.locale === "zh-CN" ? "请求时间" : "Requested at")}</dt>
            <dd>${escapeHtml(activeRequest.receivedLabel)}</dd>
          </div>
          <div>
            <dt>${escapeHtml(store.locale === "zh-CN" ? "设备 ID" : "Device ID")}</dt>
            <dd><code>${escapeHtml(activeRequest.deviceId)}</code></dd>
          </div>
          <div>
            <dt>${escapeHtml(store.locale === "zh-CN" ? "应用版本" : "App version")}</dt>
            <dd>${escapeHtml(activeRequest.appVersion)}</dd>
          </div>
        </dl>
        <div class="approval-warning-note">
          ${escapeHtml(store.locale === "zh-CN" ? "该设备首次请求配对，批准后将加入可信设备列表。" : "This device is requesting pairing for the first time. Approving it adds it to trusted devices.")}
        </div>
        ${
          approvalModal.error
            ? `<p class="support-note modal-error">${escapeHtml(approvalModal.error)}</p>`
            : ""
        }
        <div class="approval-modal-actions">
          <button
            class="primary-action tertiary action-sm"
            data-action="reject-request"
            data-request-id="${escapeHtml(activeRequest.requestId)}"
            ${approvalModal.busy ? "disabled" : ""}
          >
            ${escapeHtml(store.locale === "zh-CN" ? "拒绝" : "Reject")}
          </button>
          <button
            class="primary-action action-sm"
            data-action="approve-request"
            data-request-id="${escapeHtml(activeRequest.requestId)}"
            ${approvalModal.busy ? "disabled" : ""}
          >
            ${escapeHtml(store.locale === "zh-CN" ? "批准并信任" : "Approve and trust")}
          </button>
        </div>
      </div>
    `
    : `
      <header class="approval-window-titlebar">
        <h2 id="approval-modal-title">${escapeHtml(store.locale === "zh-CN" ? "审批请求" : "Approval request")}</h2>
        <button class="window-close-button" data-action="close-approval-modal" aria-label="${escapeHtml(store.locale === "zh-CN" ? "关闭" : "Close")}">×</button>
      </header>
      <div class="approval-window-body">
        <p class="panel-copy">${escapeHtml(store.locale === "zh-CN" ? "当前没有待审批设备。" : "No pending approval request.")}</p>
      </div>
    `;

  return `
    <div class="approval-modal-overlay" role="presentation" data-action="close-approval-modal">
      <article
        class="approval-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="approval-modal-title"
        onclick="(event) => event.stopPropagation()"
      >
        ${modalContent}
      </article>
    </div>
  `;
}

function bindHelpBubbles(container: HTMLElement) {
  container.addEventListener("click", (event) => {
    const trigger = (event.target as HTMLElement).closest(".help-trigger");
    if (!trigger) {
      // Close any open bubbles if clicking outside
      container.querySelectorAll(".help-bubble-container.is-open").forEach((openContainer) => {
        openContainer.classList.remove("is-open");
        const bubble = openContainer.querySelector<HTMLElement>(".help-bubble");
        const triggerBtn = openContainer.querySelector<HTMLButtonElement>(".help-trigger");
        if (bubble) bubble.hidden = true;
        if (triggerBtn) triggerBtn.setAttribute("aria-expanded", "false");
      });
      return;
    }

    const parent = trigger.closest(".help-bubble-container");
    if (!parent) {
      return;
    }

    // Close others
    container.querySelectorAll(".help-bubble-container.is-open").forEach((openContainer) => {
      if (openContainer !== parent) {
        openContainer.classList.remove("is-open");
        const bubble = openContainer.querySelector<HTMLElement>(".help-bubble");
        const triggerBtn = openContainer.querySelector<HTMLButtonElement>(".help-trigger");
        if (bubble) bubble.hidden = true;
        if (triggerBtn) triggerBtn.setAttribute("aria-expanded", "false");
      }
    });

    const bubble = parent.querySelector<HTMLElement>(".help-bubble");
    const isOpen = parent.classList.toggle("is-open");
    if (bubble) {
      bubble.hidden = !isOpen;
    }
    trigger.setAttribute("aria-expanded", String(isOpen));
  });
}

function bindApprovalModalKeyboard(
  container: HTMLElement,
  options: Pick<RenderAppShellOptions, "onCloseApprovalModal">,
): void {
  const modal = container.querySelector<HTMLElement>(".approval-modal");
  if (!modal) {
    return;
  }

  const focusable = Array.from(
    modal.querySelectorAll<HTMLElement>(
      "button:not([disabled]), [href], [tabindex]:not([tabindex='-1'])",
    ),
  );

  focusable[0]?.focus();

  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key === "Escape") {
      event.preventDefault();
      options.onCloseApprovalModal();
      return;
    }
    if (event.key !== "Tab" || focusable.length === 0) {
      return;
    }

    const first = focusable[0];
    const last = focusable[focusable.length - 1];

    if (event.shiftKey && document.activeElement === first) {
      event.preventDefault();
      last.focus();
    } else if (!event.shiftKey && document.activeElement === last) {
      event.preventDefault();
      first.focus();
    }
  };

  modal.addEventListener("keydown", onKeyDown);
}
