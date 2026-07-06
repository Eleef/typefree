# Typefree

[![CI](https://github.com/Eleef/typefree/actions/workflows/ci.yml/badge.svg)](https://github.com/Eleef/typefree/actions/workflows/ci.yml)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![Status](https://img.shields.io/badge/status-early%20MVP-f59e0b.svg)](#project-status)

Use your Android phone as a fast input companion for Windows.

Typefree turns an Android phone into a simple input companion for Windows. Pair the phone with the desktop app once, then speak or type on the phone and send the final text to the current cursor on the Windows PC.

The project is Windows-first and local-network-first. It is not a remote desktop tool, not a cloud sync service, and not a general device-control framework.

![Typefree prototype](docs/prototype/prototype1.png)

## Why Typefree?

Typing on a phone is often faster than setting up desktop dictation, switching input methods, or copying text through chat apps. Typefree keeps that loop local: phone input in, final text out at the Windows cursor.

## Features

- Android companion app with speech and text input.
- Windows desktop helper built with Tauri.
- QR-based pairing with desktop approval.
- Reusable trusted desktop sessions.
- Automatic final-text sync to the active Windows target.
- Clipboard fallback and clipboard-only mode for targets that reject direct input.
- Diagnostics and local automation commands for development and support.

## Project Status

Typefree is an early MVP. The core Android-to-Windows final-text path exists, but distribution, installer signing, icons, screenshots, and broad app compatibility evidence are still being hardened.

The next major exploration area is a separate phone-as-microphone mode. That mode is not implemented yet.

## Boundaries

- Windows 11 is the main supported desktop target.
- Android is the only mobile companion in this repository.
- Both devices should be on the same private LAN for the product flow.
- Administrator windows, games, anti-cheat surfaces, and custom-rendered controls may reject text injection.
- Typefree currently sends final text only. It does not stream live audio as a system microphone yet.

## How It Works

```text
Android phone
  speech or typed text
      |
      | same-LAN secure bridge
      v
Windows desktop helper
  validates trusted session
      |
      v
current Windows input target
```

The desktop remains in control of final delivery. It can use direct Unicode input, clipboard fallback, or clipboard-only mode depending on the target application and user settings.

## Repository Layout

- `apps/mobile` - Flutter Android companion app.
- `apps/desktop` - Tauri Windows desktop helper.
- `crates` - Rust protocol, pairing, diagnostics, and input delivery crates.
- `schemas` - Protocol schema source.
- `tools` - Local validation and automation scripts.
- `tests` - Protocol fixtures and manual E2E validation assets.
- `docs` - Public support, release, and architecture notes.

## Prerequisites

- Windows 11 for desktop validation.
- Android device with USB debugging for local mobile testing.
- Rust toolchain from `rust-toolchain.toml`.
- Node.js 24 and pnpm `10.30.3`.
- Flutter `3.41.x`.
- Android SDK and platform tools when building or installing the mobile app.

## Quick Start for Developers

Install desktop dependencies and build the desktop frontend:

```powershell
pnpm --dir apps/desktop install
pnpm --dir apps/desktop build
```

Run protocol and schema checks:

```powershell
cargo test -p protocol
node tools/validate_schema.mjs
powershell -ExecutionPolicy Bypass -File tools/check_docs.ps1
```

Run mobile checks:

```powershell
Set-Location apps/mobile
flutter pub get
flutter analyze
flutter test
```

Build the Windows desktop helper:

```powershell
pnpm --dir apps/desktop tauri build
```

## Product Flow

1. Start the Windows desktop app and open the pairing page.
2. Scan the QR code from the Android app.
3. Approve the pending request on the desktop.
4. Return to the mobile home screen.
5. Speak or type final text on the phone and let it sync to Windows.

## Development Harness

For local core validation without camera, microphone, or real LAN routing:

```powershell
pnpm automation:smoke
```

For real desktop plus Android automation on a development machine:

```powershell
pnpm bridge:desktop-start
pnpm bridge:mobile-start
pnpm bridge:smoke
```

The bridge commands are development tools. They do not replace manual validation of QR pairing, real speech capture, or normal user flows.

## Documentation

- `docs/support/support-matrix.md` - supported and unsupported contexts.
- `docs/support/diagnostics-guide.md` - diagnostics and troubleshooting.
- `docs/support/automation-command-harness.md` - local core harness.
- `docs/support/bridge-command-system.md` - real-device command system.
- `docs/release/public-mvp-packaging.md` - manual packaging runbook.
- `ROADMAP.md` - public roadmap.

## Contributing

Issues and pull requests are welcome while the project is still early. Start with:

- `CONTRIBUTING.md` for local development and checks.
- `SECURITY.md` for private vulnerability reporting.
- `tests/e2e/windows-delivery` for manual compatibility evidence.

## Security

Please report security issues privately. Do not post pairing tokens, private keys, signing material, diagnostics with personal data, or raw transcripts in public issues.

## License

Apache-2.0. See `LICENSE`.
