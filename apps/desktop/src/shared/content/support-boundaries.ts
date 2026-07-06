import type { DesktopLocale } from "../models/desktop-shell";
import type { UserVisibleStatus } from "../models/pairing";

export interface SupportBoundarySection {
  readonly title: string;
  readonly items: readonly string[];
}

const limitedFallbackStatuses: readonly UserVisibleStatus[] = [
  "clipboard_fallback",
  "clipboard_only",
  "limited_target",
];

export function isLimitedFallbackStatus(status: UserVisibleStatus | null | undefined): boolean {
  return status !== null && status !== undefined && limitedFallbackStatuses.includes(status);
}

export function deliveryBoundaryNote(locale: DesktopLocale): string {
  return locale === "zh-CN"
    ? "自动模式最适合普通 Windows 文本框。管理员窗口、游戏、反作弊覆盖层和部分自绘控件可能拒绝直接输入，或只能退回剪贴板。"
    : "Automatic works best in ordinary Windows text fields. Elevated windows, games, anti-cheat overlays, and some custom controls may reject direct input or require clipboard fallback.";
}

export function supportBoundarySummary(locale: DesktopLocale): string {
  return locale === "zh-CN"
    ? "声桥输入当前是 Windows-first MVP。已配对 Windows 桌面的普通文本输入框是主要支持承诺，其它目标主要依赖回退或手动恢复。"
    : "Typefree is a Windows-first MVP. Ordinary Windows text fields on the paired Windows desktop are the main support promise, while fallback or manual recovery covers targets outside that lane.";
}

export function limitedFallbackGuidance(locale: DesktopLocale): string {
  return locale === "zh-CN"
    ? "出现受限或剪贴板回退结果，表示请求落在主 Windows 路径之外。请先查看设置 > 支持边界；只有同样的降级路径持续重复时再导出诊断。"
    : "Limited or clipboard-fallback results mean the request landed outside the primary Windows lane. Review Settings > Support boundaries, then export diagnostics only if the same degraded path keeps repeating.";
}

export function supportBoundarySections(locale: DesktopLocale): readonly SupportBoundarySection[] {
  if (locale === "zh-CN") {
    return [
      {
        title: "MVP 已支持",
        items: [
          "Windows 11 的普通文本输入目标是主要支持路径。",
          "Windows 10 属于验证范围，但不是主要承诺线。",
          "配对、模式切换、诊断和最近结果反馈，面向同一私有局域网下的 Android + Windows 设计。",
        ],
      },
      {
        title: "回退行为",
        items: [
          "如果 Unicode 注入被拒绝，桌面端会在可行时退回剪贴板粘贴。",
          "仅剪贴板模式仍然保留给明确偏好手动粘贴控制的用户。",
          "最近结果摘要会说明发生了什么以及下一步该做什么，方便理解何时进入回退。",
        ],
      },
      {
        title: "当前不承诺",
        items: [
          "管理员窗口、反作弊环境和很多游戏界面都不是稳定投递目标。",
          "部分自绘控件可能只支持剪贴板回退或手动粘贴。",
          "桌面端开机启动只是本地便利功能，不保证所有环境都允许后台启动。",
          "iOS、macOS、Linux、WebRTC、离线 ASR 和自动更新不属于当前 MVP 承诺范围。",
        ],
      },
    ];
  }

  return [
    {
      title: "Supported in MVP",
      items: [
        "Windows 11 ordinary text targets are the main supported path.",
        "Windows 10 is validation scope, not the primary promise line.",
        "Pairing, mode switching, diagnostics, and recent-result feedback are designed for Android + Windows on the same private LAN.",
      ],
    },
    {
      title: "Fallback behavior",
      items: [
        "If Unicode injection is rejected, the desktop falls back to clipboard paste when possible.",
        "Clipboard-only mode stays available for users who prefer explicit paste control.",
        "Recent result summaries always describe what happened and what to do next, so you understand when the fallback happened.",
      ],
    },
    {
      title: "Not promised",
      items: [
        "Administrator windows, anti-cheat environments, and many game surfaces are not stable delivery targets.",
        "Some custom-rendered controls may only support clipboard fallback or manual paste.",
        "Desktop autostart is local-only convenience, not a guarantee that every environment permits background launch.",
        "iOS, macOS, Linux, WebRTC, offline ASR, and auto-update flows are not part of the current MVP promise line.",
      ],
    },
  ];
}
