# ADR-0001：MVP 技术栈拍板

## 状态
- **Accepted**

## 决策摘要
- **移动端主栈**：**Flutter + 原生语音桥接**
- **桌面端主栈**：**Rust 核心服务 + Tauri 托盘/设置页**
- **协议层**：**JSON**；**`TLS pinning` 与应用层签名按阶段推进**
- **仓库形态**：**单仓（monorepo）**
- **PoC 例外**：允许 **Android 原生 + Windows C#** 做快速实验，但**不作为正式主路线**

## 1. 决策内容

### 1.1 移动端
- **采用 Flutter 作为主 UI 壳层**
- **语音识别能力通过原生桥接实现**
  - iOS：Speech framework
  - Android：`SpeechRecognizer`

### 1.2 桌面端
- **采用 Rust 作为桌面核心服务主栈**
- **采用 Tauri 承载托盘与设置页**
- 输入注入、协议、安全、日志与诊断全部进入 Rust 核心层

### 1.3 协议与安全
- **协议使用 JSON**
- **`WSS + 配对确认 + allowlist` 是所有公开版本底线**
- **`TLS pinning` 是 Public MVP 的硬要求**
- **JCS + Ed25519 应用层签名作为 v0.2 或 v0.3 的加固项**
- **是否把应用层签名前置到 Public MVP，取决于 PoC 后的工程评估**

### 1.4 仓库结构
- **采用单仓**
- 推荐目录：
  - `apps/mobile`
  - `apps/desktop`
  - `packages/protocol` 或 `crates/protocol`
  - `docs`

## 2. 选择理由
- **Flutter** 适合统一 UI，而本项目真正需要原生能力的部分主要是语音识别与权限控制。
- **Rust** 更适合承载协议、安全、网络、状态机和跨平台核心逻辑。
- **Tauri** 足以承载托盘、设置页和配对页，不必引入 Electron 的体积和常驻成本。
- **安全分层**比“一次性把所有安全机制首发做满”更符合当前项目的首发目标：先保证主链路成功率，再逐步补强。

## 3. 明确排除
- MVP 阶段**不采用 Electron 作为主桌面栈**
- MVP 阶段**不采用 React Native 作为首选移动栈**
- MVP 阶段**不把 C# 视作正式长期桌面栈**

## 4. PoC 例外策略
- **允许**单独做“Android 原生 + Windows C#”快速验证注入成功率与体验
- **但该 PoC 不进入长期主仓**
- 一旦进入正式 MVP 开发，必须回到 **Flutter + Rust** 主路线
