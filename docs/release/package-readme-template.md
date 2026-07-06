# Typefree Package README

## What This Package Is

Typefree is a Windows-first MVP for sending confirmed speech text from an Android companion phone to the current focus target on a paired Windows desktop.

Typefree sends confirmed final text only. It does not stream live audio or provide continuous dictation.

This MVP is distributed manually. Typefree does not include automatic updates; new builds must be installed manually.

## Manual Install / Replace / Remove

- Install the Windows desktop helper from the bundled Windows installer.
- If the package includes a properly signed Android APK, install the Android companion by sideloading that APK.
- Replace prior builds manually when a new package is provided.
- Remove the product through the normal Windows uninstall flow and Android app removal flow.

If a package only includes a smoke-built Android artifact, label it clearly as local verification only and do not describe it as the external tester APK.

## Supported Contexts

- Supported baseline: Windows 11 desktop paired with the Android companion on the same private LAN.
- Suggested validation: Windows 10. This is a regression-check tier, not an expanded support promise.
- Supported context: ordinary Windows text fields in standard user-level desktop applications.
- Android is the only shipped mobile companion in this MVP.

## Degraded Recovery

- If direct injection is blocked, Typefree may recover through clipboard fallback or clipboard-only mode.
- This is degraded recovery, not equivalent to the primary supported path.
- Clipboard recovery may require manual paste or refocus.

## Unsupported Contexts

- Unsupported or limited contexts include administrator or other elevated windows, games, anti-cheat surfaces, and some custom-rendered or self-drawn controls.
- No public support claims are made for iOS, macOS, Linux, WebRTC/browser clients, offline ASR, or non-LAN operation.

## Diagnostics and Help

- Diagnostics export is manual and privacy-safe by default.
- See the bundled `docs/support/support-matrix.md` for the exact claim line.
- See the bundled `docs/support/diagnostics-guide.md` for troubleshooting and export guidance.
