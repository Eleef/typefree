# Bridge Command System

## Purpose

这套命令系统不是替代产品功能，而是给 **本地测试和 debug** 提供一条稳定、可脚本化、低人工介入的控制面。

它服务的是当前工程和验收链路，不代表默认产品体验。产品默认路径仍然是：

- 首次用真实二维码配对
- 之后手机 App 自动恢复上次可信桌面连接
- 在手机首页说话或输入文本后自动同步到桌面
- 配对、诊断和高级恢复入口留在设置或次级页面

目标是把原本依赖：

- 桌面端手动切页面
- 手机端扫码
- 同网 IP 选择
- 语音输入
- 人工点 approve

的流程，先压缩成一组机器可发的命令。

## Surfaces

### Desktop control surface

桌面端在设置环境变量后会额外开启一个只绑定 `127.0.0.1` 的 HTTP 控制面：

```text
VOICEINPUTBRIDGE_CONTROL_PORT=38900
```

当前支持：

- `GET /health`
- `GET /pairing-entry`
- `POST /pairing-entry/refresh`
- `POST /pairing-ipv4/{ipv4}`
- `POST /pairing-ipv4/reset`
- `POST /pairing-entry/approve-first`
- `GET /connection-status`
- `POST /settings/delivery-mode/{automatic|clipboard_only}`
- `GET /diagnostics/snapshot`
- `GET /diagnostics/enhanced-status`
- `POST /diagnostics/export`

这个控制面只用于本机自动化，不是产品对外 API。

### Mobile control surface

手机端在带编译 define 启动时，会打开一个只绑定设备本地回环的 HTTP 控制面：

```text
--dart-define=VOICEINPUTBRIDGE_AUTOMATION_SERVER=true
--dart-define=VOICEINPUTBRIDGE_AUTOMATION_PORT=38901
```

当前支持：

- `GET /health`
- `GET /speech/state`
- `POST /pairing/submit-qr`
- `POST /pairing/restore`
- `POST /pairing/clear`
- `POST /bridge/send-text`
- `POST /speech/simulate-final`
- `POST /speech/confirm-send`

关键点：

- 它不依赖扫码 UI
- `submit-qr` 直接吃 QR payload JSON 字符串
- `send-text` 直接走现有 `PcLinkClient.sendConfirmedText`

## Wiring

推荐通过根脚本来走，不要手写 `adb forward` / `adb reverse`：

- `tools/bridge_automation.ps1`
- 或根级 `pnpm bridge:*` 命令

脚本会负责：

1. 检查 `adb` 与真机是否在线
2. 建 `adb forward tcp:38901 -> device tcp:38901`
3. 建 `adb reverse tcp:38473 -> host tcp:38473`
4. 取 desktop pairing entry
5. 把 QR payload 里的 endpoint 改成 `wss://127.0.0.1:38473/ws`
6. 提交给手机端 control surface
7. 在提交前清理手机端旧的 pending pairing 状态
8. 自动批准首个 pending request
9. 等手机桥接状态进入 `connected`
10. 再发送文本

## Recommended flow

### 日常循环（不依赖重装 APK）

```powershell
pnpm bridge:desktop-start
pnpm bridge:mobile-start
pnpm bridge:pair
pnpm bridge:send-text hello_from_phone
pnpm bridge:status
```

### 一键 smoke（host 可断言）

```powershell
pnpm bridge:smoke          # clipboard_only + Get-Clipboard 断言
pnpm bridge:smoke-unicode  # automatic + Notepad 落盘；若降级到剪贴板则判失败
```

`bridge:smoke-unicode` 依赖 Notepad 能成为前台窗口，并且桌面端需要能够“安全保存并恢复剪贴板”来支持失败回退。若遇到 `Clipboard unavailable` 之类的拒绝，会直接失败并在输出里附带 diagnostics 摘要。

### 模式与诊断

```powershell
pnpm bridge:desktop-mode clipboard_only
pnpm bridge:diagnostics
pnpm bridge:speech-final hello_from_synthetic_final
pnpm bridge:speech-confirm
```

### 语音链（synthetic final，不用真实麦克风）

```powershell
pnpm bridge:voice-loop
```

这条 lane 只验证：

- speech session state machine
- final candidate staging
- confirm/send/ack
- desktop diagnostics 与 host-side assert

它**不验证**：

- 真实麦克风采集
- 真实 recognizer final
- 真实扫码
- 真实 LAN IP 选择

### 只有 APK 变更时，才执行构建/安装/重置

```powershell
pnpm bridge:mobile-build
pnpm bridge:mobile-install      # 可能被设备侧安装确认拦住；现在会超时 fail-fast
pnpm bridge:mobile-reset        # force-stop + 可选 reinstall + 启动，受确认阻塞会失败返回
```

`bridge:mobile-build` 会把 automation define 烧进 debug APK；`bridge:mobile-install` / `bridge:mobile-reset` 在部分机型上可能需要设备侧确认安装，命令会在超时后失败而不是挂死。重装后 trusted pairing 可能被清空，重新执行 `pnpm bridge:pair` 即可。

## Why this is useful

这条链路先验证的是：

- desktop pairing/session/delivery 是否真的活着
- Android `PcLinkClient` 是否真的能 pair / hello / send
- ADB 转发/反向转发能否替代同网发现和扫码

这样你后面再去测真实扫码、真实语音、真实局域网 IP 时，问题会被收敛到：

- UI
- 权限
- 网卡/IP 选择
- 摄像头/语音

## Real QR pairing status

当前 repo 内的真实扫码 happy path 已经收口到现有产品页面：

- desktop pairing page 会持续展示当前可扫码二维码
- Android 扫到后会锁定本次扫码，避免重复提交 pair request
- 手机状态机会按 `scanning -> validating -> connecting -> waitingApproval -> paired/failure` 收口
- desktop approve/reject 后，pending request、trusted devices、connection status 会立即刷新

这个结论只覆盖 **同一局域网 happy path**。它不代表下面这些层面已经自动化或完全产品化：

- 扫码之外的其它配对入口
- 真实语音输入链
- 复杂错误态文案和恢复流程

当前 desktop pairing page 已经支持：

- 自动推荐更适合扫码的 private IPv4
- 在页面里手动切换到其他候选 private IPv4
- 在下次启动时继续保留用户选择，或回退到推荐地址

这个能力仍然只解决 **同局域网** 下的地址选择问题，不代表跨网段、热点、中继网络或公网穿透已经进入产品承诺。

## Product-default note

当前产品默认体验已经和这套命令系统分层：

- **日常产品路径**
  - 配对成功后，手机端首页会自动恢复 trusted desktop session
  - 手机端统一输入区承接语音 final 和输入法/手动输入文本
  - 默认自动同步到桌面；`review_before_send` 只是设置里的可选模式
- **命令系统路径**
  - 继续用于 automation、debug、回归 smoke、diagnostics dump
  - 继续允许 synthetic final、localhost control route、ADB 端口转发等工程能力

也就是说，命令系统仍然是“为了把问题收敛到更小范围”的开发工具，而不是用户需要理解的日常产品操作方式。

而不是整个系统到底哪一层坏了。

## Current limits

- 这套命令系统仍然要求真机在线
- 目前 mobile control surface 是 debug-only / define-gated；日常联调推荐直接走 `bridge:mobile-start`
- 重新安装 automation APK 可能比较慢，部分机型还可能要求设备侧确认安装；只有 APK 变更时才建议执行 `bridge:mobile-build` + `bridge:mobile-install`
- mobile control server 现在会在 app 生命周期内只启动一次，并在 dispose 时关闭；`send-text` 也会在发送前尝试恢复 trusted session
- 当前桌面 pairing entry 会优先推荐更适合扫码的 private IPv4，并允许在 pairing page 或 localhost control surface 中手动切换；脚本在 automation lane 下仍然会把发给手机的 payload endpoint 改写为 `127.0.0.1:38473`
- 它不会替代最终真实扫码和真实 speech 验收
