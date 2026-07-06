import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

class AppLocalizations {
  AppLocalizations(this.locale);

  final Locale locale;

  static const supportedLocales = [Locale('zh', 'CN'), Locale('en')];

  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = [
    AppLocalizationsDelegate(),
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations)!;

  static AppLocalizations lookup(Locale locale) => AppLocalizations(locale);

  static const Map<String, Map<String, String>> _localizedValues = {
    'zh': {
      'appTitle': '输入桥接',
      'openSettings': '打开设置',
      'bridgeStatusConnected': '桌面已连接',
      'bridgeStatusConnecting': '正在连接桌面',
      'bridgeStatusFailed': '桌面连接失败',
      'bridgeStatusUnpaired': '尚未配对桌面',
      'connectionHeadlineReady': '已准备好同步到桌面',
      'connectionHeadlineReconnecting': '正在重新连接桌面',
      'connectionHeadlineAttention': '桌面同步需要处理',
      'connectionHeadlineUnpaired': '请先在设置中完成桌面配对',
      'connectionDetailReady': '在此说话或使用下方文本框，稳定文本会自动同步。',
      'connectionDetailReconnecting': '应用正在恢复上一次信任的桌面会话。',
      'connectionDetailUnpaired': '只需配对一次，之后应用会自动重新连接。',
      'voiceInputTitle': '语音输入',
      'voiceInputHelperListening': '说完后再点一次即可。',
      'voiceInputHelperFinalizing': '正在完成最终识别结果。',
      'voiceInputHelperDefault': '在此说话，或使用下方文本框输入/调用输入法语音。',
      'modeOnDevice': '本地识别器',
      'modeNetwork': '系统识别器',
      'modeNotSelected': '未选择识别模式',
      'actionStartVoice': '开始语音输入',
      'actionStopVoice': '停止聆听',
      'actionChecking': '检查中…',
      'actionStarting': '启动中…',
      'actionFinalizing': '整理中…',
      'actionGrantPermission': '授权麦克风',
      'actionOpenSettings': '打开系统设置',
      'actionRetrySetup': '重试语音设置',
      'actionRetryCapture': '重新开始录入',
      'actionReturnToApp': '返回应用',
      'actionReviewReady': '准备确认',
      'textTitle': '文本',
      'textHelperReviewMode': '审阅模式开启后，稳定文本会保留在这里，直到你确认。',
      'textHelperAutoSync': '语音结果、输入法语音和手动输入都写入这个自动同步字段。',
      'textHint': '说话、点击输入法语音或在此输入。',
      'retrySync': '重试同步',
      'statusLastSync': '上次同步',
      'statusConnection': '连接',
      'statusRecovery': '恢复',
      'reviewReadyTitle': '准备同步',
      'reviewDiscardTitle': '是否丢弃文本？',
      'reviewEditTitle': '编辑文本',
      'reviewDefaultTitle': '审阅文本',
      'reviewConfirm': '确认文本',
      'reviewEdit': '编辑',
      'reviewCancelEdit': '取消编辑',
      'reviewSyncNow': '立即同步',
      'reviewRetry': '重试同步',
      'reviewDiscard': '丢弃',
      'reviewDiscardText': '丢弃文本',
      'reviewKeepText': '保留文本',
      'settingsTitle': '设置',
      'dailyBehaviorTitle': '日常行为',
      'reviewBeforeSendTitle': '发送前审阅',
      'reviewBeforeSendSubtitle': '关闭时稳定文本自动同步，开启后需要确认、编辑或丢弃。',
      'trustedDesktopTitle': '已信任桌面',
      'noTrustedDesktop': '尚未保存信任桌面',
      'languageSectionTitle': '语言',
      'languageChinese': '简体中文',
      'languageEnglish': 'English',
      'openPairing': '打开配对',
      'advancedHelpTitle': '高级与帮助',
      'advancedHelpBody': '诊断、boundary 说明和工程控制面依旧可用，但不会占据默认首页路径。',
      'pairingSecureTag': '同局域网安全配对',
      'pairingHeaderTitle': '与桌面配对',
      'pairingHeaderBody': '扫 Windows 托盘上的二维码，手机会校验载荷、验证 TLS pin，验证通过后再发送配对请求。',
      'pairingChipAndroid': '仅 Android',
      'pairingChipTls': '必须 TLS pin',
      'pairingChipNoFallback': '无不安全回退',
      'scannerTitle': '扫描桌面二维码',
      'scannerBody': '使用 Windows 托盘当前显示的二维码，过期或格式异常的载荷会立即拒绝。',
      'pairingSameLanHint': '确保手机与电脑在同一局域网，建议连接同一 Wi-Fi 网络。',
      'pairingManualIpLink': '手动输入 IP 地址配对',
      'pairingStageScanning': '扫描桌面二维码',
      'pairingStageValidating': '正在校验配对载荷',
      'pairingStageConnecting': '正在验证桌面连接',
      'pairingStageWaitingApproval': '等待桌面批准',
      'pairingStagePaired': '桌面配对完成',
      'pairingStageFailure': '配对未完成',
      'pairingStatusScanningBody': '保持手机与电脑在同一局域网，然后对准 Windows 托盘应用显示的二维码。',
      'pairingStatusValidatingBody': '正在按照冻结的 v1 协议校验扫描到的载荷。',
      'pairingStatusConnectingBody': '正在建立安全 WSS 连接，并在发送任何请求前校验桌面 TLS pin。',
      'pairingStatusWaitingApprovalBody': '请求已经发到桌面端，请在桌面上确认设备以完成信任建立。',
      'pairingStatusPairedBody': '桌面已经接受这台手机，应用接下来会建立或复用可信桥接会话。',
      'pairingDesktopFallback': '尚未选择桌面',
      'pairingEndpointFallback': '尚未连接',
      'pairingActionRetryQr': '尝试其他二维码',
      'pairingActionPairAnother': '配对另一台桌面',
      'pairingActionScanAnother': '扫描另一台桌面',
      'pairingActionBack': '返回配对',
      'bridgeStatusTitle': '桥接状态',
      'bridgeConnected': '已连接',
      'bridgeConnecting': '连接中',
      'bridgeFailed': '失败',
      'bridgeUnpaired': '未配对',
      'labelDesktop': '桌面',
      'labelEndpoint': '端点',
      'labelRequestedAt': '请求时间',
      'labelPairingId': '配对 ID',
      'labelDesktopPolicy': '桌面策略',
      'labelSession': '会话',
      'labelProbe': '探测',
      'labelRecovery': '恢复',
      'probeNotAcked': '尚未收到桥接探测确认',
      'noActiveSession': '当前没有可复用会话',
      'desktopPolicyMaxText': '最大文本 {chars} 字符',
      'ackedClientSeq': '已确认客户端序号 {seq}',
      'pairingWaitingApprovalNote': '请保持桌面审批页打开。手机会在等待状态停留，直到桌面接受或拒绝。',
      'pairingPairedNote':
          'Windows 返回了安全配对结果，下方桥接卡会反映 connecting、connected 或 failed 状态。',
      'trustBoundaryTitle': '信任边界',
      'trustBulletSameLanTitle': '仅限同一局域网',
      'trustBulletSameLanBody': '该流程要求手机与电脑在同一局域网，桌面在本地 WSS 端点监听。',
      'trustBulletIdentityTitle': '桌面身份必须匹配二维码',
      'trustBulletIdentityBody': '若证书 pin 与二维码不一致，应用会在任何配对数据发送前阻止请求。',
      'trustBulletApprovalTitle': '桌面批准完成信任建立',
      'trustBulletApprovalBody': '提交请求后只是开始配对，Windows 端仍需批准该设备。',
      'pairingFailureQrExpiredTitle': '二维码已过期',
      'pairingFailureQrMalformedTitle': '二维码无法识别',
      'pairingFailureQrInvalidTitle': '这不是声桥输入的有效二维码',
      'pairingRecoveryScanNewQr': '请扫描新的桌面二维码。',
      'pairingGuidanceRefreshQr': '请在桌面端刷新二维码后重新扫描。',
      'pairingGuidanceScanDesktopQr': '请确认扫描的是桌面配对页生成的二维码。',
      'pairingGuidanceFreshPrivateQr': '请在 Windows 上重新打开配对页，并从同一局域网扫描新的二维码。',
      'pairingFailureReachDesktopTitle': '无法连接桌面端',
      'pairingFailureReachDesktopMessage': '无法安全建立配对连接。{detail}',
      'pairingFailureReachDesktopRecovery': '请确认桌面应用仍在同一网络上显示新的二维码后再试。',
      'pairingFailureIdentityTitle': '桌面身份校验失败',
      'pairingFailureIdentityMessage': '{detail} 应用已在发送配对请求前阻止这次连接。',
      'pairingFailureIdentityRecovery': '请确认扫描的是当前电脑显示的二维码，而不是另一台电脑。',
      'pairingFailureRejectedTitle': '桌面拒绝了这次配对请求',
      'pairingFailureRejectedMessage': '{detail} 可能是令牌已过期，或请求已在桌面端被拒绝。',
      'pairingFailureRejectedRecovery': '请在桌面端生成新的二维码，并从 Windows 侧批准该设备。',
      'pairingFailureFlowClosedTitle': '桌面未保持配对流程',
      'pairingFailureFlowClosedMessage': '{detail} 安全通道在建立信任前就关闭了。',
      'pairingFailureFlowClosedRecovery': '请重新打开桌面配对页，保持审批窗口可见后再扫描。',
      'pairingFailureConnectionTitle': '无法连接桌面端',
      'pairingFailureConnectionMessage': '{detail} 应用不会回退到不安全传输。',
      'pairingFailureConnectionRecovery': '请确认手机和电脑在同一局域网，且 Windows 应用仍在监听。',
      'speechStatusReadyPairedTitle': '准备同步文本',
      'speechStatusReadyPairedMessage': '语音结果和键盘输入的稳定文本都会通过同一个可信桌面自动同步。',
      'speechStatusReadyUnpairedTitle': '先配对桌面再开始',
      'speechStatusReadyUnpairedMessage': '只要完成一次配对，这个输入框之后就会自动通过可信桌面同步。',
      'speechCheckingAvailabilityTitle': '正在检查语音可用性',
      'speechCheckingAvailabilityMessage': '声桥输入正在校验麦克风权限与识别器支持。',
      'speechBridgeUnavailableTitle': '语音桥接当前不可用',
      'speechBridgeUnavailableMessage': '{detail} 应用暂时无法确认 Android 语音前置条件。',
      'speechForegroundRequiredTitle': '请先回到应用再说话',
      'speechForegroundRequiredMessage': '只有在应用位于前台可见时，声桥输入才会启动语音识别。',
      'speechCheckingMicTitle': '正在检查麦克风权限',
      'speechCheckingMicMessage': '开始语音输入前，应用会先确认权限和识别器是否可用。',
      'speechStartingTitle': '正在启动语音输入',
      'speechStartingMessage': '语音桥接正在前台打开{mode}。',
      'speechListeningTitle': '正在听你说话',
      'speechCouldNotStartTitle': '语音输入无法启动',
      'speechFinalizingMessage': '声桥输入正在整理语音桥接返回的最终文本。',
      'speechNeedsRetryTitle': '这次语音需要再试一次',
      'speechEditFinalTitle': '编辑最终文本',
      'speechEditCompatibilityMessage': '你可以先修改下面的兼容模式文本，再确认是否发送到桌面端。',
      'speechEditCandidateMessage': '你可以先修改下面的本地文本，再确认是否发送到桌面端。',
      'speechCompatibilityReviewStaged': '兼容模式文本已保留在本地。你可以先审阅或编辑，再决定是否发送到电脑。',
      'speechCompatibilityRestored': '兼容模式草稿已恢复为当前本地文本。',
      'speechRecognizerRestored': '识别器返回的最终文本已恢复为当前本地文本。',
      'speechDiscardTitle': '要丢弃这段最终文本吗？',
      'speechDiscardAfterSendCompatibility': '丢弃后只会清除手机上的兼容模式文本，无法撤销已经发到电脑的请求。',
      'speechDiscardAfterSendSpeech': '丢弃后只会清除手机上的本地文本，无法撤销已经发到电脑的请求。',
      'speechDiscardBeforeSendCompatibility':
          '丢弃后会清除兼容模式文本和本地暂存内容，不会向电脑发送任何内容。',
      'speechDiscardBeforeSendSpeech': '丢弃后会同时清除识别器最终结果和可编辑文本，不会向电脑发送任何内容。',
      'speechDiscardPrimaryAction': '请在下方确认是否丢弃',
      'speechCompatibilityKept': '兼容模式草稿仍保留在本地，你可以继续审阅。',
      'speechFinalKept': '最终文本仍保留在本地，你可以继续审阅。',
      'speechCompatibilityDiscarded': '兼容模式文本已在本地丢弃。你可以重新输入新的文本。',
      'speechReadyAfterDiscardTitle': '准备重新开始语音输入',
      'speechReadyAfterDiscardMessage': '上一条最终文本已在本地丢弃，没有发送到电脑。',
      'speechAutomationStagedTitle': '自动化已暂存最终文本',
      'speechAutomationStagedMessage': '这条文本由自动化链路写入，用于验证确认与发送流程，并未采集真实语音。',
      'speechReadyToSendCompatibilityTitle': '兼容模式文本已可发送',
      'speechReadyToSendSpeechTitle': '确认后的文本已可发送',
      'speechReadyToSendConnectedCompatibility': '兼容模式文本已暂存在本地，现在可以发送到可信桌面。',
      'speechReadyToSendConnectedSpeech': '确认后的文本已暂存在本地，现在可以发送到可信桌面。',
      'speechReadyToSendReconnectCompatibility':
          '兼容模式文本已暂存在本地。请先重新连接可信桌面，再继续发送。',
      'speechReadyToSendReconnectSpeech': '确认后的文本已暂存在本地。请先重新连接可信桌面，再继续发送。',
      'speechUseSendActions': '请使用下方发送操作',
      'speechAcknowledgeTitle': '桌面已确认收到请求',
      'speechAcknowledgeMessage': '{detail} 如果你需要精确投递路径或手动粘贴指引，请查看桌面端。',
      'speechTypeAnotherText': '输入另一段文本',
      'speechCaptureAnotherTranscript': '继续录入下一段',
      'speechStillOnPhoneTitle': '确认文本仍保留在手机上',
      'speechStillOnPhoneMessage':
          '{detail} 确认文本仍保留在本地。请重新连接可信桌面，或直接从此卡片重试。{extra}',
      'speechUnknownDeliveryTitle': '桌面投递状态仍不明确',
      'speechUnknownDeliveryMessage':
          '{detail} 声桥输入会继续把确认文本保留在本地，但超时后不会自动重发，因为桌面可能已经收到。{extra}',
      'speechReviewRecoverySteps': '查看下方恢复步骤',
      'speechRejectedTitle': '桌面拒绝了这次文本请求',
      'speechRejectedMessage': '{detail} 确认文本仍保留在手机本地，你可以继续恢复，而不必重新输入。{extra}',
      'speechReviewTypedFallbackTitle': '审阅兼容模式文本',
      'speechReviewTypedFallbackMessage': '{note} 这段文本来自兼容模式，在你确认发送前都会只保留在本地。',
      'speechReviewFinalMessage':
          '{note} 请先编辑、确认或丢弃下方最终文本。在你确认前，声桥输入不会向电脑发送任何内容。',
      'speechReviewTextBelow': '先审阅下方文本',
      'speechFailurePermissionDeniedSuffix': '{detail} 未授予麦克风权限前，声桥输入不会开始语音识别。',
      'speechFailurePermanentlyDeniedSuffix':
          '{detail} 请打开 Android 系统设置，重新授予声桥输入的麦克风权限。',
      'speechFailureRecognizerUnavailableSuffix': '{detail} 当前设备没有可兼容的识别器路径。',
      'speechFailureForegroundRequiredSuffix':
          '{detail} 后台或隐藏状态下的语音采集超出当前 MVP 边界。',
      'speechFailureSettingsUnavailableSuffix':
          '{detail} 如果系统拒绝直接跳转，请手动打开 Android 设置。',
      'speechFailureRetryCaptureSuffix': '{detail} 请等待识别器稳定后，再开始下一次录入。',
      'speechMicBlockedTitle': 'Android 设置已阻止麦克风访问',
      'speechMicRequiredTitle': '需要麦克风权限',
      'speechMicBlockedMessage': '{note} 请先在 Android 设置中重新授予麦克风权限，再开始语音输入。',
      'speechMicRequiredMessage': '{note} 授予麦克风权限后，才能开始 Android 语音输入。',
      'speechSettingsOpenedTitle': '已打开 Android 设置',
      'speechSettingsOpenedMessage': '声桥输入已经打开应用设置页，你可以在那里手动恢复麦克风权限。',
      'speechSettingsReturnAction': '从设置返回后重新检查',
      'speechSettingsOpenFailedTitle': '无法打开 Android 设置',
      'speechNoTrustedDesktopMessage': '当前语音控制器没有连接任何可信桌面客户端。',
    },
    'en': {
      'appTitle': 'Input Bridge',
      'openSettings': 'Open settings',
      'bridgeStatusConnected': 'Desktop connected',
      'bridgeStatusConnecting': 'Connecting to desktop',
      'bridgeStatusFailed': 'Desktop connection failed',
      'bridgeStatusUnpaired': 'No trusted desktop',
      'connectionHeadlineReady': 'Ready to sync with your desktop',
      'connectionHeadlineReconnecting': 'Reconnecting to your desktop',
      'connectionHeadlineAttention': 'Desktop sync needs attention',
      'connectionHeadlineUnpaired': 'Pair your first desktop from Settings',
      'connectionDetailReady':
          'Speak here or use the text field below. Stable text syncs automatically.',
      'connectionDetailReconnecting':
          'The app is restoring the last trusted desktop session.',
      'connectionDetailUnpaired':
          'Pair once from Settings. After that, the app reconnects automatically.',
      'voiceInputTitle': 'Voice input',
      'voiceInputHelperListening': 'Tap again when you finish speaking.',
      'voiceInputHelperFinalizing': 'Finishing the final transcript now.',
      'voiceInputHelperDefault':
          'Speak here, or use the text field below if you prefer typing or IME voice input.',
      'modeOnDevice': 'On-device recognizer',
      'modeNetwork': 'System recognizer',
      'modeNotSelected': 'Mode not selected yet',
      'actionStartVoice': 'Start voice input',
      'actionStopVoice': 'Stop listening',
      'actionChecking': 'Checking…',
      'actionStarting': 'Starting…',
      'actionFinalizing': 'Finalizing…',
      'actionGrantPermission': 'Grant microphone access',
      'actionOpenSettings': 'Open Android settings',
      'actionRetrySetup': 'Retry speech setup',
      'actionRetryCapture': 'Start another capture',
      'actionReturnToApp': 'Return to the app',
      'actionReviewReady': 'Ready to confirm',
      'textTitle': 'Text',
      'textHelperReviewMode':
          'Review mode is on. Stable text stays here until you confirm it.',
      'textHelperAutoSync':
          'Speech results, IME voice input, and typed text all use this same auto-sync field.',
      'textHint': 'Speak, tap IME voice, or type here.',
      'retrySync': 'Retry sync',
      'statusLastSync': 'Last sync',
      'statusConnection': 'Connection',
      'statusRecovery': 'Recovery',
      'reviewReadyTitle': 'Ready to sync',
      'reviewDiscardTitle': 'Discard this text?',
      'reviewEditTitle': 'Edit text',
      'reviewDefaultTitle': 'Review text',
      'reviewConfirm': 'Confirm text',
      'reviewEdit': 'Edit',
      'reviewCancelEdit': 'Cancel edit',
      'reviewSyncNow': 'Sync now',
      'reviewRetry': 'Retry sync',
      'reviewDiscard': 'Discard',
      'reviewDiscardText': 'Discard text',
      'reviewKeepText': 'Keep text',
      'settingsTitle': 'Settings',
      'dailyBehaviorTitle': 'Daily behavior',
      'reviewBeforeSendTitle': 'Review before send',
      'reviewBeforeSendSubtitle':
          'When off, stable text syncs automatically. When on, confirm, edit, and discard stay in the loop.',
      'trustedDesktopTitle': 'Trusted desktop',
      'noTrustedDesktop': 'No trusted desktop',
      'languageSectionTitle': 'Language',
      'languageChinese': '简体中文',
      'languageEnglish': 'English',
      'openPairing': 'Open pairing',
      'advancedHelpTitle': 'Advanced and help',
      'advancedHelpBody':
          'Diagnostics, support boundaries, and engineering control surfaces remain available, but they are not part of the default home path.',
      'pairingSecureTag': 'Same-LAN secure pairing',
      'pairingHeaderTitle': 'Pair with your desktop',
      'pairingHeaderBody':
          'Scan the QR code from the Windows tray app. The phone validates the payload, verifies the desktop TLS pin, and only then sends the pair request.',
      'pairingChipAndroid': 'Android only',
      'pairingChipTls': 'TLS pin required',
      'pairingChipNoFallback': 'No insecure fallback',
      'scannerTitle': 'Scan the live desktop code',
      'scannerBody':
          'Use the QR code currently shown by the Windows tray app. Expired or malformed payloads are rejected immediately.',
      'pairingSameLanHint':
          'Keep your phone and PC on the same local network. Using the same Wi-Fi is recommended.',
      'pairingManualIpLink': 'Pair by entering IP address manually',
      'pairingStageScanning': 'Scan the desktop QR code',
      'pairingStageValidating': 'Checking the pairing payload',
      'pairingStageConnecting': 'Verifying the desktop connection',
      'pairingStageWaitingApproval': 'Waiting for desktop approval',
      'pairingStagePaired': 'Desktop pairing complete',
      'pairingStageFailure': 'Pairing could not continue',
      'pairingStatusScanningBody':
          'Keep your phone on the same private network, then line up the QR code shown by the Windows tray app.',
      'pairingStatusValidatingBody':
          'The scanned payload is being validated against the frozen v1 contract.',
      'pairingStatusConnectingBody':
          'The app is opening a secure WSS connection and checking the desktop TLS pin before sending anything.',
      'pairingStatusWaitingApprovalBody':
          'Your request is on the desktop. Confirm the device there to finish trust setup.',
      'pairingStatusPairedBody':
          'The desktop accepted this phone. The app will now open or reuse the trusted bridge session.',
      'pairingDesktopFallback': 'Desktop not selected',
      'pairingEndpointFallback': 'Not connected yet',
      'pairingActionRetryQr': 'Try another QR code',
      'pairingActionPairAnother': 'Pair another desktop',
      'pairingActionScanAnother': 'Scan another desktop',
      'pairingActionBack': 'Back to pairing',
      'bridgeStatusTitle': 'Bridge status',
      'bridgeConnected': 'Connected',
      'bridgeConnecting': 'Connecting',
      'bridgeFailed': 'Failed',
      'bridgeUnpaired': 'Unpaired',
      'labelDesktop': 'Desktop',
      'labelEndpoint': 'Endpoint',
      'labelRequestedAt': 'Requested at',
      'labelPairingId': 'Pairing id',
      'labelDesktopPolicy': 'Desktop policy',
      'labelSession': 'Session',
      'labelProbe': 'Probe',
      'labelRecovery': 'Recovery',
      'probeNotAcked': 'No bridge probe ack yet',
      'noActiveSession': 'No active reusable session',
      'desktopPolicyMaxText': 'Max text {chars} chars',
      'ackedClientSeq': 'Acked client seq {seq}',
      'pairingWaitingApprovalNote':
          'Keep the Windows approval sheet open. The phone stays on this waiting state until the desktop accepts or rejects the request.',
      'pairingPairedNote':
          'The secure pairing response arrived from Windows. The bridge card below now reflects whether hello/probe verification reached connecting, connected, or failed.',
      'trustBoundaryTitle': 'Trust boundary',
      'trustBulletSameLanTitle': 'Same private network only',
      'trustBulletSameLanBody':
          'This flow expects the phone and PC to be on the same LAN while the Windows app listens on its local WSS endpoint.',
      'trustBulletIdentityTitle': 'Desktop identity must match the QR code',
      'trustBulletIdentityBody':
          'If the presented certificate pin differs from the QR payload, the app blocks the request before any pairing data is sent.',
      'trustBulletApprovalTitle': 'Desktop approval finishes the trust setup',
      'trustBulletApprovalBody':
          'Submitting the request only starts pairing. The Windows side must still approve the device.',
      'pairingFailureQrExpiredTitle': 'QR code expired',
      'pairingFailureQrMalformedTitle': 'QR code could not be read',
      'pairingFailureQrInvalidTitle': 'QR code is not valid for Typefree',
      'pairingRecoveryScanNewQr': 'Scan a new desktop QR code.',
      'pairingGuidanceRefreshQr':
          'Refresh the QR code on the desktop and scan it again.',
      'pairingGuidanceScanDesktopQr':
          'Make sure you are scanning the QR code generated by the desktop pairing page.',
      'pairingGuidanceFreshPrivateQr':
          'Open the pairing page again on Windows and scan a fresh QR code from the same private network.',
      'pairingFailureReachDesktopTitle': 'Could not reach the desktop',
      'pairingFailureReachDesktopMessage':
          'The pairing socket could not be opened securely. {detail}',
      'pairingFailureReachDesktopRecovery':
          'Check that the desktop app is still showing a fresh QR code on the same network, then scan again.',
      'pairingFailureIdentityTitle': 'Desktop identity check failed',
      'pairingFailureIdentityMessage':
          '{detail} The app blocked the connection before sending the pair request.',
      'pairingFailureIdentityRecovery':
          'Make sure you scanned the current desktop QR code and did not switch to a different computer.',
      'pairingFailureRejectedTitle': 'Desktop rejected this pairing request',
      'pairingFailureRejectedMessage':
          '{detail} The desktop may have expired the token or the request was rejected there.',
      'pairingFailureRejectedRecovery':
          'Generate a new QR code on the desktop and approve the device from the Windows side.',
      'pairingFailureFlowClosedTitle':
          'Desktop did not keep the pairing flow open',
      'pairingFailureFlowClosedMessage':
          '{detail} The secure channel closed before trust could be established.',
      'pairingFailureFlowClosedRecovery':
          'Re-open pairing on the desktop, keep the approval window visible, and scan again.',
      'pairingFailureConnectionTitle': 'Could not reach the desktop',
      'pairingFailureConnectionMessage':
          '{detail} The app never falls back to an insecure transport.',
      'pairingFailureConnectionRecovery':
          'Check that phone and PC are on the same private network and that the Windows app is still listening.',
      'speechStatusReadyPairedTitle': 'Ready to send text',
      'speechStatusReadyPairedMessage':
          'Stable text from speech or keyboard input syncs through the same trusted desktop bridge.',
      'speechStatusReadyUnpairedTitle': 'Pair a desktop to sync text',
      'speechStatusReadyUnpairedMessage':
          'Finish pairing once, then this field will sync through the trusted desktop bridge automatically.',
      'speechCheckingAvailabilityTitle': 'Checking speech availability',
      'speechCheckingAvailabilityMessage':
          'Typefree is verifying microphone permission and recognizer support.',
      'speechBridgeUnavailableTitle': 'Speech bridge unavailable',
      'speechBridgeUnavailableMessage':
          '{detail} The app could not verify Android speech prerequisites.',
      'speechForegroundRequiredTitle': 'Open the app before speaking',
      'speechForegroundRequiredMessage':
          'Typefree only starts speech recognition while the app is visible in the foreground.',
      'speechCheckingMicTitle': 'Checking microphone access',
      'speechCheckingMicMessage':
          'The app is verifying permission and recognizer availability before starting speech input.',
      'speechStartingTitle': 'Starting speech input',
      'speechStartingMessage':
          'The speech bridge is opening {mode} in the foreground.',
      'speechListeningTitle': 'Listening for speech',
      'speechCouldNotStartTitle': 'Speech input could not start',
      'speechFinalizingMessage':
          'Typefree is wrapping up the final transcript from the speech bridge.',
      'speechNeedsRetryTitle': 'Speech session needs another try',
      'speechEditFinalTitle': 'Edit the final candidate',
      'speechEditCompatibilityMessage':
          'Adjust the typed fallback text below, then confirm it again before sending anything to the desktop.',
      'speechEditCandidateMessage':
          'Adjust the local candidate below, then confirm it again before sending anything to the desktop.',
      'speechCompatibilityReviewStaged':
          'Typefree staged the typed compatibility text locally. Review or edit it before anything is sent to the PC.',
      'speechCompatibilityRestored':
          'Typefree restored the typed compatibility draft as the local candidate.',
      'speechRecognizerRestored':
          'Typefree restored the recognizer final transcript as the local candidate.',
      'speechDiscardTitle': 'Discard this final transcript?',
      'speechDiscardAfterSendCompatibility':
          'Discarding clears only the retained typed text on this phone. It cannot cancel or undo any request already sent to the PC.',
      'speechDiscardAfterSendSpeech':
          'Discarding clears only the retained local candidate on this phone. It cannot cancel or undo any request already sent to the PC.',
      'speechDiscardBeforeSendCompatibility':
          'Discarding clears the typed compatibility text and any locally staged candidate. Nothing will be sent to the PC.',
      'speechDiscardBeforeSendSpeech':
          'Discarding clears both the recognizer final result and the editable local candidate. Nothing will be sent to the PC.',
      'speechDiscardPrimaryAction': 'Confirm or cancel discard below',
      'speechCompatibilityKept':
          'Typefree kept the typed compatibility draft locally so you can keep reviewing it.',
      'speechFinalKept':
          'Typefree kept the final transcript locally so you can keep reviewing it.',
      'speechCompatibilityDiscarded':
          'The typed compatibility text was discarded locally. You can enter a new text below.',
      'speechReadyAfterDiscardTitle': 'Ready for voice input',
      'speechReadyAfterDiscardMessage':
          'The previous final transcript was discarded locally. Nothing was sent to the PC.',
      'speechAutomationStagedTitle': 'Automation staged a final transcript',
      'speechAutomationStagedMessage':
          'This transcript was staged by the automation harness for confirm/send testing. No recognizer audio was captured.',
      'speechReadyToSendCompatibilityTitle': 'Ready to send the typed text',
      'speechReadyToSendSpeechTitle': 'Ready to send the confirmed text',
      'speechReadyToSendConnectedCompatibility':
          'The typed compatibility text is staged locally and can now be sent to the trusted desktop.',
      'speechReadyToSendConnectedSpeech':
          'The confirmed text is staged locally and can now be sent to the trusted desktop.',
      'speechReadyToSendReconnectCompatibility':
          'The typed compatibility text is staged locally. Reconnect the trusted desktop before sending it.',
      'speechReadyToSendReconnectSpeech':
          'The confirmed text is staged locally. Reconnect the trusted desktop before sending it.',
      'speechUseSendActions': 'Use the send actions below',
      'speechAcknowledgeTitle': 'Desktop acknowledged the request',
      'speechAcknowledgeMessage':
          '{detail} Check the desktop shell if you need the exact delivery path or manual paste guidance.',
      'speechTypeAnotherText': 'Type another text',
      'speechCaptureAnotherTranscript': 'Capture another transcript',
      'speechStillOnPhoneTitle': 'Confirmed text is still on this phone',
      'speechStillOnPhoneMessage':
          '{detail} The confirmed text remains staged locally. Reconnect the trusted desktop or retry from this card.{extra}',
      'speechUnknownDeliveryTitle': 'Delivery status is still unknown',
      'speechUnknownDeliveryMessage':
          '{detail} Typefree keeps the confirmed text staged locally, but it will not auto-resend after a timeout because the desktop may already have received it.{extra}',
      'speechReviewRecoverySteps': 'Review recovery steps below',
      'speechRejectedTitle': 'Desktop rejected this text request',
      'speechRejectedMessage':
          '{detail} The confirmed text remains staged locally on this phone so you can recover it without repeating the draft.{extra}',
      'speechReviewTypedFallbackTitle': 'Review the typed fallback text',
      'speechReviewTypedFallbackMessage':
          '{note} This text came from the compatibility fallback path and is still local until you confirm and send it.',
      'speechReviewFinalMessage':
          '{note} Edit, confirm, or discard the final transcript below. Typefree has not sent anything to the PC.',
      'speechReviewTextBelow': 'Review text below',
      'speechFailurePermissionDeniedSuffix':
          '{detail} Typefree will not start speech until microphone permission is granted.',
      'speechFailurePermanentlyDeniedSuffix':
          '{detail} Open Android settings to restore microphone access for Typefree.',
      'speechFailureRecognizerUnavailableSuffix':
          '{detail} This device does not currently expose a compatible recognizer path.',
      'speechFailureForegroundRequiredSuffix':
          '{detail} Background or hidden capture is outside the MVP support boundary.',
      'speechFailureSettingsUnavailableSuffix':
          '{detail} Open Android settings manually if the system refuses the direct jump.',
      'speechFailureRetryCaptureSuffix':
          '{detail} Start another capture after the recognizer settles.',
      'speechMicBlockedTitle':
          'Microphone access is blocked in Android settings',
      'speechMicRequiredTitle': 'Microphone access is required',
      'speechMicBlockedMessage':
          '{note} Open Android settings and re-enable microphone access before starting speech input.',
      'speechMicRequiredMessage':
          '{note} Grant microphone access to start Android speech input.',
      'speechSettingsOpenedTitle': 'Open Android settings',
      'speechSettingsOpenedMessage':
          'Typefree opened the app settings so you can restore microphone access manually.',
      'speechSettingsReturnAction': 'Return from settings and re-check',
      'speechSettingsOpenFailedTitle': 'Android settings could not be opened',
      'speechNoTrustedDesktopMessage':
          'No trusted desktop client is attached to this speech controller.',
    },
  };

  String _t(String key) {
    final languageCode = locale.languageCode;
    final values = _localizedValues[languageCode] ?? _localizedValues['en']!;
    return values[key] ?? _localizedValues['en']![key] ?? key;
  }

  String interpolate(String key, Map<String, Object> values) {
    var result = _t(key);
    for (final entry in values.entries) {
      result = result.replaceAll('{${entry.key}}', '${entry.value}');
    }
    return result;
  }

  String get appTitle => _t('appTitle');
  String get openSettings => _t('openSettings');
  String get bridgeStatusConnected => _t('bridgeStatusConnected');
  String get bridgeStatusConnecting => _t('bridgeStatusConnecting');
  String get bridgeStatusFailed => _t('bridgeStatusFailed');
  String get bridgeStatusUnpaired => _t('bridgeStatusUnpaired');
  String get connectionHeadlineReady => _t('connectionHeadlineReady');
  String get connectionHeadlineReconnecting =>
      _t('connectionHeadlineReconnecting');
  String get connectionHeadlineAttention => _t('connectionHeadlineAttention');
  String get connectionHeadlineUnpaired => _t('connectionHeadlineUnpaired');
  String get connectionDetailReady => _t('connectionDetailReady');
  String get connectionDetailReconnecting => _t('connectionDetailReconnecting');
  String get connectionDetailUnpaired => _t('connectionDetailUnpaired');
  String get voiceInputTitle => _t('voiceInputTitle');
  String get voiceInputHelperListening => _t('voiceInputHelperListening');
  String get voiceInputHelperFinalizing => _t('voiceInputHelperFinalizing');
  String get voiceInputHelperDefault => _t('voiceInputHelperDefault');
  String get modeOnDevice => _t('modeOnDevice');
  String get modeNetwork => _t('modeNetwork');
  String get modeNotSelected => _t('modeNotSelected');
  String get actionStartVoice => _t('actionStartVoice');
  String get actionStopVoice => _t('actionStopVoice');
  String get actionChecking => _t('actionChecking');
  String get actionStarting => _t('actionStarting');
  String get actionFinalizing => _t('actionFinalizing');
  String get actionGrantPermission => _t('actionGrantPermission');
  String get actionOpenSettings => _t('actionOpenSettings');
  String get actionRetrySetup => _t('actionRetrySetup');
  String get actionRetryCapture => _t('actionRetryCapture');
  String get actionReturnToApp => _t('actionReturnToApp');
  String get actionReviewReady => _t('actionReviewReady');
  String get textTitle => _t('textTitle');
  String get textHelperReviewMode => _t('textHelperReviewMode');
  String get textHelperAutoSync => _t('textHelperAutoSync');
  String get textHint => _t('textHint');
  String get retrySync => _t('retrySync');
  String get statusLastSync => _t('statusLastSync');
  String get statusConnection => _t('statusConnection');
  String get statusRecovery => _t('statusRecovery');
  String get reviewReadyTitle => _t('reviewReadyTitle');
  String get reviewDiscardTitle => _t('reviewDiscardTitle');
  String get reviewEditTitle => _t('reviewEditTitle');
  String get reviewDefaultTitle => _t('reviewDefaultTitle');
  String get reviewConfirm => _t('reviewConfirm');
  String get reviewEdit => _t('reviewEdit');
  String get reviewCancelEdit => _t('reviewCancelEdit');
  String get reviewSyncNow => _t('reviewSyncNow');
  String get reviewRetry => _t('reviewRetry');
  String get reviewDiscard => _t('reviewDiscard');
  String get reviewDiscardText => _t('reviewDiscardText');
  String get reviewKeepText => _t('reviewKeepText');
  String get settingsTitle => _t('settingsTitle');
  String get dailyBehaviorTitle => _t('dailyBehaviorTitle');
  String get reviewBeforeSendTitle => _t('reviewBeforeSendTitle');
  String get reviewBeforeSendSubtitle => _t('reviewBeforeSendSubtitle');
  String get trustedDesktopTitle => _t('trustedDesktopTitle');
  String get noTrustedDesktop => _t('noTrustedDesktop');
  String get languageSectionTitle => _t('languageSectionTitle');
  String get languageChinese => _t('languageChinese');
  String get languageEnglish => _t('languageEnglish');
  String get openPairing => _t('openPairing');
  String get advancedHelpTitle => _t('advancedHelpTitle');
  String get advancedHelpBody => _t('advancedHelpBody');
  String get pairingSecureTag => _t('pairingSecureTag');
  String get pairingHeaderTitle => _t('pairingHeaderTitle');
  String get pairingHeaderBody => _t('pairingHeaderBody');
  String get pairingChipAndroid => _t('pairingChipAndroid');
  String get pairingChipTls => _t('pairingChipTls');
  String get pairingChipNoFallback => _t('pairingChipNoFallback');
  String get scannerTitle => _t('scannerTitle');
  String get scannerBody => _t('scannerBody');
  String get pairingStageScanning => _t('pairingStageScanning');
  String get pairingStageValidating => _t('pairingStageValidating');
  String get pairingStageConnecting => _t('pairingStageConnecting');
  String get pairingStageWaitingApproval => _t('pairingStageWaitingApproval');
  String get pairingStagePaired => _t('pairingStagePaired');
  String get pairingStageFailure => _t('pairingStageFailure');
  String get pairingStatusScanningBody => _t('pairingStatusScanningBody');
  String get pairingStatusValidatingBody => _t('pairingStatusValidatingBody');
  String get pairingStatusConnectingBody => _t('pairingStatusConnectingBody');
  String get pairingStatusWaitingApprovalBody =>
      _t('pairingStatusWaitingApprovalBody');
  String get pairingStatusPairedBody => _t('pairingStatusPairedBody');
  String get pairingDesktopFallback => _t('pairingDesktopFallback');
  String get pairingEndpointFallback => _t('pairingEndpointFallback');
  String get pairingActionRetryQr => _t('pairingActionRetryQr');
  String get pairingActionPairAnother => _t('pairingActionPairAnother');
  String get pairingActionScanAnother => _t('pairingActionScanAnother');
  String get pairingActionBack => _t('pairingActionBack');
  String get bridgeStatusTitle => _t('bridgeStatusTitle');
  String get bridgeConnected => _t('bridgeConnected');
  String get bridgeConnecting => _t('bridgeConnecting');
  String get bridgeFailed => _t('bridgeFailed');
  String get bridgeUnpaired => _t('bridgeUnpaired');
  String get labelDesktop => _t('labelDesktop');
  String get labelEndpoint => _t('labelEndpoint');
  String get labelRequestedAt => _t('labelRequestedAt');
  String get labelPairingId => _t('labelPairingId');
  String get labelDesktopPolicy => _t('labelDesktopPolicy');
  String get labelSession => _t('labelSession');
  String get labelProbe => _t('labelProbe');
  String get labelRecovery => _t('labelRecovery');
  String get probeNotAcked => _t('probeNotAcked');
  String get noActiveSession => _t('noActiveSession');
  String desktopPolicyMaxText(int chars) =>
      interpolate('desktopPolicyMaxText', {'chars': chars});
  String ackedClientSeq(int seq) => interpolate('ackedClientSeq', {'seq': seq});
  String get pairingWaitingApprovalNote => _t('pairingWaitingApprovalNote');
  String get pairingPairedNote => _t('pairingPairedNote');
  String get trustBoundaryTitle => _t('trustBoundaryTitle');
  String get trustBulletSameLanTitle => _t('trustBulletSameLanTitle');
  String get trustBulletSameLanBody => _t('trustBulletSameLanBody');
  String get trustBulletIdentityTitle => _t('trustBulletIdentityTitle');
  String get trustBulletIdentityBody => _t('trustBulletIdentityBody');
  String get trustBulletApprovalTitle => _t('trustBulletApprovalTitle');
  String get trustBulletApprovalBody => _t('trustBulletApprovalBody');

  String languageName(Locale selectedLocale) {
    if (selectedLocale.languageCode == 'zh') {
      return languageChinese;
    }
    return languageEnglish;
  }

  String text(String key) => _t(key);
}

class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return AppLocalizations.supportedLocales.any(
      (supported) => supported.languageCode == locale.languageCode,
    );
  }

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppLocalizations> old) =>
      false;
}
