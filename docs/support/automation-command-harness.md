# Automation Command Harness

## Purpose

`voiceinput-command-harness` 是一套 **host-driven** 的本地验证命令，用来在不依赖真实二维码、摄像头、语音输入、局域网路由和桌面 UI 操作的前提下，稳定验证 Typefree 的核心链路：

- pairing request 进入待批准状态
- trusted device 被批准并持久化
- reusable session 建立
- bridge probe 往返成功
- `insert_text` 进入 desktop delivery / diagnostics 路径

这套命令 **不** 代替真实端到端联调。它的定位是：

1. 先验证 core protocol / pairing / delivery / diagnostics 是否成立
2. 把“IP 选错、扫码失败、摄像头权限、语音识别波动”这类噪音排除掉
3. 在进入真机联调前，给开发和测试提供一个可重复、可脚本化的最小闭环

## Boundary

这套 harness 当前 **不会** 覆盖以下内容：

- 真实 `WSS` socket 建连
- `TLS SPKI pinning` 的真实握手过程
- 桌面端 Tauri 页面交互
- 手机端 Flutter UI、扫码、麦克风、语音识别
- 真实局域网 IP 选择与跨网卡问题

也就是说，它验证的是 **业务核心链路**，不是完整产品交互表面。

## Command Entry

推荐入口是根目录脚本：

```powershell
pnpm automation:reset
pnpm automation:snapshot
pnpm automation:pair
pnpm automation:session
pnpm automation:send --text hello_from_harness
```

常见参数可以直接跟在根脚本后面；需要改 `state-root` 等底层入口时，再用 `automation:harness`。

底层入口仍然保留：

```powershell
cargo run -p voiceinput-command-harness -- <command>
```

默认状态目录：

```text
<repo>\.codex-run\command-harness
```

如需隔离多组实验，可通过 `--state-root` 指定其他目录。

## Commands

### `reset`

清空 harness 状态目录。

```powershell
cargo run -p voiceinput-command-harness -- reset
```

适用场景：
- 开始一轮新的验证
- 清理旧的 trusted device / diagnostics / config 残留

### `snapshot`

生成一份新的 desktop pairing snapshot，不启动真实 transport。

```powershell
cargo run -p voiceinput-command-harness -- snapshot
```

预期输出：
- pairing entry JSON
- desktop `pc_id / pc_name`
- QR payload
- delivery / connection / pending requests / trusted devices 摘要

### `pair`

直接模拟手机发起 `pair_request`，并由 harness 自动完成 approve。

```powershell
cargo run -p voiceinput-command-harness -- pair
```

可选参数：

```powershell
cargo run -p voiceinput-command-harness -- pair --phone-name Android-LAB --app-version 0.1.0+lab
```

预期输出：
- `pair_request_json`
- `registration.status = pending`
- `pair_accept` 响应
- trusted device 已进入 snapshot

### `session`

从零开始完成：

1. pair
2. approve
3. `hello`
4. bridge probe

```powershell
cargo run -p voiceinput-command-harness -- session
```

预期输出：
- `hello_ack`
- probe `ack`
- `connection_status.state = connected`

### `send`

从零开始完成完整文本投递：

1. pair
2. approve
3. `hello`
4. bridge probe
5. `insert_text`

```powershell
cargo run -p voiceinput-command-harness -- send --text hello_from_harness
```

预期输出：
- 最终 `ack`
- `delivered_texts` 包含输入文本
- diagnostics snapshot 出现最近一次投递记录

## Delivery Modes

通过 `--delivery` 可以把同一条协议链路映射到不同 desktop delivery 结果，便于小步验证 UI-safe semantics：

### `recording`

```powershell
pnpm automation:send --text hello --delivery recording
```

作用：
- 不走真实 Win32 注入
- 只记录文本并返回 `unicode delivered`
- 适合先验证协议、session、diagnostics

### `rejecting`

```powershell
pnpm automation:send --text hello --delivery rejecting
```

作用：
- 模拟 direct injection 被目标拒绝
- 验证 `limited_target` / 失败分类

### `clipboard_fallback`

```powershell
pnpm automation:send --text hello --delivery clipboard_fallback
```

作用：
- 模拟 direct path 失败后走 clipboard fallback
- 验证 `ack` 仍然成功，但 user-visible status 为 fallback

### `clipboard_only`

```powershell
pnpm automation:send --text hello --delivery clipboard_only
```

作用：
- 模拟 desktop 被设置为 clipboard-only
- 验证最近一次结果与 diagnostics 表示层

### `noop`

```powershell
pnpm automation:send --text hello --delivery noop
```

作用：
- 主要用于最弱行为占位
- 不适合作为主要验收模式

## Recommended Automation-First Flow

### Step 1: Reset

```powershell
cargo run -p voiceinput-command-harness -- reset
```

### Step 2: Check desktop snapshot

```powershell
cargo run -p voiceinput-command-harness -- snapshot
```

确认：
- pairing entry 正常生成
- 没有历史 pending requests / trusted devices 污染

### Step 3: Verify pairing

```powershell
cargo run -p voiceinput-command-harness -- pair
```

确认：
- request 进入 pending
- approve 后返回 `pair_accept`

### Step 4: Verify reusable session

```powershell
cargo run -p voiceinput-command-harness -- reset
cargo run -p voiceinput-command-harness -- session
```

确认：
- `hello_ack` 返回
- probe `ack` 返回
- connection status 变成 `connected`

### Step 5: Verify direct delivery semantics

```powershell
pnpm automation:reset
pnpm automation:send --text hello_from_harness --delivery recording
```

确认：
- `delivered_texts` 包含文本
- diagnostics 出现 `delivered`

### Step 6: Verify failure and recovery semantics

```powershell
pnpm automation:reset
pnpm automation:send --text hello_from_harness --delivery rejecting

pnpm automation:reset
pnpm automation:send --text hello_from_harness --delivery clipboard_fallback

pnpm automation:reset
pnpm automation:send --text hello_from_harness --delivery clipboard_only
```

确认：
- `rejecting` 能稳定给出失败类别
- `clipboard_fallback` 与 `clipboard_only` 能被明确区分

### Step 7: 再进入真实双端联调

只有在上面几步都稳定后，才建议继续：

- 启动桌面端 `pnpm tauri dev`
- 启动手机端 `flutter run`
- 再去验证扫码、同网、语音、真实 Windows 当前焦点落字

## When To Use This Harness

优先在以下场景使用：

- 你怀疑问题在 core protocol / session / delivery / diagnostics，而不是 UI
- pairing 连不上，无法确认是 IP / LAN / TLS 还是业务逻辑问题
- 想先验证“发送文字到 PC”这条抽象链路是否成立
- 需要把 bug 缩小到单一模块后再做真机复现

## Current Limits

- 当前命令是 **phase-based fresh runs**，不是长期驻留 daemon
- `pair` / `session` / `send` 都会从头跑到指定检查点
- 真实局域网 transport 和扫码能力仍需后续联调覆盖
