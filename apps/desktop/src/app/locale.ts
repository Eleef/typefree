import type { DesktopLocale } from "../shared/models/desktop-shell";
import type { DesktopRoute } from "./routes";
import type { ConnectionState, DesktopDeliveryMode } from "../shared/models/pairing";
import type { DiagnosticFamily } from "../shared/models/diagnostics";

const messages = {
  "zh-CN": {
    appName: "输入桥接",
    routeTray: "托盘",
    routePairing: "配对",
    routeSettings: "设置",
    routeDiagnostics: "诊断",
    desktop: "桌面端",
    bridge: "桥接",
    desktopStatus: "桌面状态",
    latestResult: "最近结果",
    addDevice: "添加设备",
    exit: "退出",
    automatic: "自动",
    clipboardOnly: "仅剪贴板",
    connected: "已连接",
    connecting: "连接中",
    failed: "失败",
    unpaired: "未配对",
    recommended: "推荐",
    selectedByYou: "由你选择",
    unavailable: "不可用",
    refreshRequired: "需要刷新",
    secondsRemaining: "剩余 {seconds} 秒",
    retry: "重试",
    refresh: "刷新",
    approvalRequired: "需要审批",
    readyToScan: "可扫码",
    expired: "已过期",
    used: "已使用",
    approvePhoneOnWindows: "请在 Windows 上批准手机",
    scanQrFromAndroid: "请用 Android 扫描此二维码",
    refreshPairingQr: "刷新配对二维码",
    pairingHeroNote: "请从 Android 扫码。如果手机已经到达桌面端，审批会显示在下方。",
    pairingHelperApproval: "手机已经到达安全桌面端点。请先在这里批准或拒绝，然后再继续新的配对。",
    pairingHelperReady: "二维码内含短时配对令牌、桌面端点和 TLS pin。",
    qrUnavailable: "二维码不可用",
    generateFreshToken: "请先生成新的配对令牌，再从手机扫码。",
    network: "网络",
    approval: "审批",
    recommendedAddress: "推荐地址：",
    useRecommendedNetwork: "使用推荐网络",
    pendingCountSuffix: "台待处理",
    noDeviceWaiting: "当前无待处理设备",
    approvalContinue: "请批准或拒绝后继续配对。",
    readyForNewDevice: "可以开始添加新设备。",
    showDeviceDetails: "查看设备详情",
    noPhoneWaitingApproval: "当前没有手机等待桌面审批。",
    deviceId: "设备 ID",
    appVersion: "App 版本",
    received: "收到时间",
    approveDevice: "批准设备",
    rejectRequest: "拒绝请求",
    pairingPayload: "配对载荷",
    pcName: "电脑名称",
    pcId: "电脑 ID",
    endpoint: "端点",
    expires: "过期时间",
    tlsPin: "TLS pin",
    trustAndConnection: "信任与连接",
    certificateStatus: "证书状态",
    certDirectory: "证书目录",
    trustedDevicesFile: "可信设备文件",
    pairingEndpointBoundary:
      "MVP 配对模式下只会广播私有 IPv4 的 <wss://...:38473/ws> 端点。",
    activeDevice: "当前设备",
    session: "会话",
    probe: "探测",
    deliveryBaseline: "投递基线",
    fallbackLaneWarning:
      "最近一次投递结果连续落到 fallback 路径。若反复发生，请按上方支持说明操作并导出诊断。",
    privateKeyStaysLocal: "私钥材料始终只保留在本机。",
    result: "结果",
    method: "方式",
    reason: "原因",
    nextStep: "下一步",
    strategy: "策略",
    latency: "延迟",
    retainedTextHeadline: "最近确认文本仍保留在本地",
    retainedTextDetail: "最近确认过的文本仍保留在桌面端，可用于手动恢复。",
    retainedTextNext: "如需手动恢复，可使用这段保留文本。",
    clearRetainedText: "清除保留文本",
    openDiagnostics: "打开诊断",
    automaticMode: "自动模式",
    clipboardOnlyMode: "仅剪贴板模式",
    trustedDevices: "可信设备",
    noTrustedDevicesYet: "批准后的手机会显示在这里。",
    trusted: "可信",
    revoked: "已撤销",
    phoneName: "手机名称",
    pairedAt: "配对时间",
    recentActivity: "最近活动",
    revokeDevice: "撤销设备",
    physicalAdapter: "物理网卡",
    virtualAdapter: "虚拟网卡",
    tunnelAdapter: "隧道 / VPN 网卡",
    loopbackAdapter: "近似环回网卡",
    currentManualNetwork: "二维码当前使用你手动选择的网络。",
    currentRecommendedNetwork: "二维码当前使用推荐的局域网网络。",
    pairingEntryUnavailable: "配对信息暂不可用",
    retryPairingSetup: "重试配对初始化",
    pairingUnavailableNextAction: "检查桌面配对前置条件后再重试。",
    noRecentDeliveryHeadline: "尚无桌面投递记录",
    noRecentDeliveryResult: "暂无最近投递结果",
    sendTextForResult: "请先从 Android 发送文本，桌面端才会生成最近结果。",
    keepBridgeConnectedForResult: "保持桥接连接后再发送请求，以填充最近结果。",
    noActiveSession: "当前没有可复用会话",
    noActiveDevice: "当前没有活动设备",
    probeNotAcknowledged: "尚未收到探测确认",
    ackedClientSeq: "已确认客户端序号 {seq}",
    diagnosticsTitle: "最近桥接证据",
    diagnosticsIntro: "诊断基于保留摘要、脱敏 JSONL 日志和有明确边界的临时增强采集窗口。",
    windowsFirstSupport: "Windows 优先支持",
    reviewSupportBoundaries: "查看支持边界",
    latestDelivery: "最近投递",
    connectionTrace: "连接轨迹",
    enhancedDiagnostics: "增强诊断",
    enhancedDiagnosticsIntro: "临时增强采集会增加有限标识和脱敏载荷元数据，并会自动关闭。",
    window: "窗口",
    extraSignal: "额外信号",
    exportSupportBundle: "导出支持包",
    exportSupportBundleIntro: "导出会打包当前诊断证据，无需在界面里直接查看原始文件。",
    packageNote: "包说明",
    secondaryHint: "补充提示",
    exportDiagnostics: "导出诊断",
    viewSupportBoundaries: "查看支持边界",
    diagnosticsRetention: "诊断保留",
    policy: "策略",
    logPath: "日志路径",
    currentSize: "当前大小",
    lastRecorded: "最近记录",
    recentResults: "最近结果",
    request: "请求",
    path: "路径",
    failure: "失败",
    errorCode: "错误码",
    detail: "详情",
    needsAttention: "需要处理",
    supportBundleNotCreated: "支持包尚未创建。",
    bundleReady: "支持包已就绪",
    ready: "就绪",
    supportBundleUnavailable: "支持包命令不可用。",
    temporaryCaptureUnchanged: "临时采集未变更",
    temporaryCaptureUnavailable: "临时采集不可用",
    enhancedUpdateFailed: "增强诊断更新失败。",
    enhancedCommandsUnavailable: "增强诊断命令不可用。",
    standardCaptureOnly: "仅标准采集",
    temporaryCaptureOn: "临时采集中",
    disableEnhancedCapture: "关闭增强采集",
    enableEnhancedCaptureHours: "开启 {hours} 小时增强采集",
    noTempCaptureWindow: "当前没有临时采集窗口。",
    autoDisableAt: "将于 {time} 自动关闭。",
    remainingBeforeDisable: "还剩 {time} 后自动关闭。",
    expiryUnavailable: "临时采集已开启，但过期时间不可用。",
    unicodePath: "Unicode 路径",
    clipboardFallback: "剪贴板 fallback",
    limitedTarget: "受限目标",
    failedBeforeRecovery: "恢复前失败",
    enhancedDiagnosticsOff: "增强诊断已关闭。",
    enhancedDiagnosticsOffDetail: "当前仅保留标准脱敏诊断集。",
    enhancedDiagnosticsOffNextAction: "只有在维护者需要更深层轨迹时，才临时开启增强采集。",
    enhancedExtraSignalSession: "会话、配对和设备标识",
    enhancedExtraSignalPayload: "脱敏后的请求载荷元数据",
    recognition: "识别",
    connection: "连接",
    authentication: "鉴权",
    delivery: "投递",
    capabilityBoundary: "能力边界",
    internal: "内部错误",
    none: "无分类失败",
    languageChinese: "简体中文",
    languageEnglish: "English",
  },
  en: {
    appName: "Input Bridge",
    routeTray: "Tray",
    routePairing: "Pairing",
    routeSettings: "Settings",
    routeDiagnostics: "Diagnostics",
    desktop: "Desktop",
    bridge: "Bridge",
    desktopStatus: "Desktop status",
    latestResult: "Latest result",
    addDevice: "Add device",
    exit: "Exit",
    automatic: "Automatic",
    clipboardOnly: "Clipboard only",
    connected: "Connected",
    connecting: "Connecting",
    failed: "Failed",
    unpaired: "Unpaired",
    recommended: "Recommended",
    selectedByYou: "Selected by you",
    unavailable: "Unavailable",
    refreshRequired: "Refresh required",
    secondsRemaining: "{seconds}s remaining",
    retry: "Retry",
    refresh: "Refresh",
    approvalRequired: "Approval required",
    readyToScan: "Ready to scan",
    expired: "Expired",
    used: "Used",
    approvePhoneOnWindows: "Approve the phone on Windows",
    scanQrFromAndroid: "Scan this QR from Android",
    refreshPairingQr: "Refresh pairing QR",
    pairingHeroNote: "Scan from Android. If a phone reaches this desktop, approval appears below.",
    pairingHelperApproval:
      "A phone has already reached the secure desktop endpoint. Approve or reject it here before another device can pair.",
    pairingHelperReady:
      "The QR contains a short-lived pairing token, the desktop endpoint, and the TLS pin.",
    qrUnavailable: "QR unavailable",
    generateFreshToken: "Generate a fresh token before scanning from your phone.",
    network: "Network",
    approval: "Approval",
    recommendedAddress: "Recommended: ",
    useRecommendedNetwork: "Use recommended network",
    pendingCountSuffix: "waiting",
    noDeviceWaiting: "No device waiting",
    approvalContinue: "Approve or reject to continue pairing.",
    readyForNewDevice: "Ready for a new device.",
    showDeviceDetails: "Show device details",
    noPhoneWaitingApproval: "No phone is currently waiting for desktop approval.",
    deviceId: "Device id",
    appVersion: "App version",
    received: "Received",
    approveDevice: "Approve device",
    rejectRequest: "Reject request",
    pairingPayload: "Pairing payload",
    pcName: "PC name",
    pcId: "PC id",
    endpoint: "Endpoint",
    expires: "Expires",
    tlsPin: "TLS pin",
    trustAndConnection: "Trust & connection",
    certificateStatus: "Certificate status",
    certDirectory: "Cert directory",
    trustedDevicesFile: "Trusted devices file",
    pairingEndpointBoundary:
      "Only private IPv4 <wss://...:38473/ws> endpoints are advertised in MVP pairing mode.",
    activeDevice: "Active device",
    session: "Session",
    probe: "Probe",
    deliveryBaseline: "Delivery baseline",
    fallbackLaneWarning:
      "The latest delivery result repeatedly hit a fallback lane. Follow the support guidance above and export diagnostics if it keeps happening.",
    privateKeyStaysLocal: "Private key material stays local.",
    result: "Result",
    method: "Method",
    reason: "Reason",
    nextStep: "Next step",
    strategy: "Strategy",
    latency: "Latency",
    retainedTextHeadline: "Last confirmed text retained locally",
    retainedTextDetail: "The latest confirmed text remains available in the desktop shell for recovery.",
    retainedTextNext: "Use the retained text if you need manual recovery.",
    clearRetainedText: "Clear retained text",
    openDiagnostics: "Open diagnostics",
    automaticMode: "Automatic mode",
    clipboardOnlyMode: "Clipboard-only mode",
    trustedDevices: "Trusted devices",
    noTrustedDevicesYet: "Approved phones will appear here after you accept a pairing request.",
    trusted: "Trusted",
    revoked: "Revoked",
    phoneName: "Phone name",
    pairedAt: "Paired",
    recentActivity: "Recent activity",
    revokeDevice: "Revoke device",
    physicalAdapter: "Physical adapter",
    virtualAdapter: "Virtual adapter",
    tunnelAdapter: "Tunnel / VPN adapter",
    loopbackAdapter: "Loopback-like adapter",
    currentManualNetwork: "QR is currently using your manually selected network.",
    currentRecommendedNetwork: "QR is currently using the recommended private network.",
    pairingEntryUnavailable: "Pairing entry unavailable",
    retryPairingSetup: "Retry pairing setup",
    pairingUnavailableNextAction:
      "Check the desktop pairing prerequisites and try again.",
    noRecentDeliveryHeadline: "No desktop attempt recorded yet",
    noRecentDeliveryResult: "No recent delivery result",
    sendTextForResult: "Send text from Android to capture a translated desktop result.",
    keepBridgeConnectedForResult:
      "Keep the bridge connected, then send a request to populate the latest result.",
    noActiveSession: "No active reusable session",
    noActiveDevice: "No active device",
    probeNotAcknowledged: "Probe not acknowledged yet",
    ackedClientSeq: "Acked client seq {seq}",
    diagnosticsTitle: "Recent bridge evidence",
    diagnosticsIntro:
      "Diagnostics stay anchored to retained summaries, redacted JSONL logs, and a temporary enhanced-capture window with explicit boundaries.",
    windowsFirstSupport: "Windows-first support",
    reviewSupportBoundaries: "Review support boundaries",
    latestDelivery: "Latest delivery",
    connectionTrace: "Connection trace",
    enhancedDiagnostics: "Enhanced diagnostics",
    enhancedDiagnosticsIntro:
      "Temporary capture adds bounded identifiers and redacted payload metadata, then auto-disables.",
    window: "Window",
    extraSignal: "Extra signal",
    exportSupportBundle: "Export support bundle",
    exportSupportBundleIntro:
      "Export packages the current diagnostics evidence without forcing the UI to inspect raw files.",
    packageNote: "Package note",
    secondaryHint: "Secondary hint",
    exportDiagnostics: "Export diagnostics",
    viewSupportBoundaries: "View support boundaries",
    diagnosticsRetention: "Diagnostics retention",
    policy: "Policy",
    logPath: "Log path",
    currentSize: "Current size",
    lastRecorded: "Last recorded",
    recentResults: "Recent results",
    request: "Request",
    path: "Path",
    failure: "Failure",
    errorCode: "Error code",
    detail: "Detail",
    needsAttention: "Needs attention",
    supportBundleNotCreated: "Support bundle not created.",
    bundleReady: "Bundle ready",
    ready: "Ready",
    supportBundleUnavailable: "Support bundle command unavailable.",
    temporaryCaptureUnchanged: "Temporary capture unchanged",
    temporaryCaptureUnavailable: "Temporary capture unavailable",
    enhancedUpdateFailed: "Enhanced diagnostics update failed.",
    enhancedCommandsUnavailable: "Enhanced diagnostics commands are unavailable.",
    standardCaptureOnly: "Standard capture only",
    temporaryCaptureOn: "Temporary capture on",
    disableEnhancedCapture: "Disable enhanced capture",
    enableEnhancedCaptureHours: "Enable {hours}h enhanced capture",
    noTempCaptureWindow: "No temporary capture window is active.",
    autoDisableAt: "Auto-disables at {time}.",
    remainingBeforeDisable: "{time} remaining before auto-disable.",
    expiryUnavailable: "Temporary capture is enabled, but the expiry window is unavailable.",
    unicodePath: "Unicode path",
    clipboardFallback: "Clipboard fallback",
    limitedTarget: "Limited target",
    failedBeforeRecovery: "Failed before recovery",
    enhancedDiagnosticsOff: "Enhanced diagnostics is off.",
    enhancedDiagnosticsOffDetail:
      "Only the standard redacted diagnostics set is being retained.",
    enhancedDiagnosticsOffNextAction:
      "Enable temporary capture only when a maintainer needs deeper trace context.",
    enhancedExtraSignalSession: "Session, pairing, and device identifiers",
    enhancedExtraSignalPayload: "Redacted request payload metadata",
    recognition: "Recognition",
    connection: "Connection",
    authentication: "Authentication",
    delivery: "Delivery",
    capabilityBoundary: "Capability boundary",
    internal: "Internal",
    none: "No classified failure",
    languageChinese: "简体中文",
    languageEnglish: "English",
  },
} as const;

type MessageKey = keyof (typeof messages)["zh-CN"];

export function normalizeDesktopLocale(locale: string | null | undefined): DesktopLocale {
  return locale === "en" ? "en" : "zh-CN";
}

export function t(locale: DesktopLocale, key: MessageKey): string {
  return messages[locale][key];
}

export function tf(
  locale: DesktopLocale,
  key: MessageKey,
  values: Record<string, string | number>,
): string {
  let value = t(locale, key);
  for (const [name, replacement] of Object.entries(values)) {
    value = value.split(`{${name}}`).join(String(replacement));
  }
  return value;
}

export function routeLabel(locale: DesktopLocale, route: DesktopRoute): string {
  switch (route) {
    case "tray-panel":
      return t(locale, "routeTray");
    case "settings-page":
      return t(locale, "routeSettings");
    case "diagnostics-page":
      return t(locale, "routeDiagnostics");
    default:
      return t(locale, "routePairing");
  }
}

export function deliveryModeLabel(locale: DesktopLocale, mode: DesktopDeliveryMode): string {
  return mode === "clipboard_only" ? t(locale, "clipboardOnly") : t(locale, "automatic");
}

export function connectionBadgeLabel(locale: DesktopLocale, state: ConnectionState): string {
  switch (state) {
    case "connected":
      return t(locale, "connected");
    case "connecting":
      return t(locale, "connecting");
    case "failed":
      return t(locale, "failed");
    default:
      return t(locale, "unpaired");
  }
}

export function diagnosticFamilyLabel(
  locale: DesktopLocale,
  family: DiagnosticFamily | null,
): string {
  switch (family) {
    case "recognition":
      return t(locale, "recognition");
    case "connection":
      return t(locale, "connection");
    case "authentication":
      return t(locale, "authentication");
    case "delivery":
      return t(locale, "delivery");
    case "capability_boundary":
      return t(locale, "capabilityBoundary");
    case "internal_error":
      return t(locale, "internal");
    default:
      return t(locale, "none");
  }
}
