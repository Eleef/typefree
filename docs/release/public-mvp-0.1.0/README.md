# Typefree Package README

## What This Package Is

Typefree 0.1.0 is a Windows-first MVP for sending confirmed speech text from an Android companion phone to the current focus target on a paired Windows desktop.

Typefree sends confirmed final text only. It does not stream live audio or provide continuous dictation.

This MVP is distributed manually. Typefree does not include automatic updates; new builds must be installed manually.

## Package Composition

- Bundled artifact: the Windows desktop installer.
- Android release packaging has been validated locally by producing `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`.
- The currently verified Android artifact on the build machine used the debug-signing override for smoke validation and is not the approved external-tester APK.
- External Android distribution still requires real local signing material through `apps/mobile/android/key.properties`.
- This specific `0.1.0` package may ship as Windows-only if a properly signed Android APK is not attached.

## Manual Install / Replace / Remove

- Install the Windows desktop helper from the bundled Windows installer.
- If this package variant includes a properly signed Android APK, install the Android companion by sideloading that APK.
- Replace prior builds manually when a new package is provided.
- Remove the product through the normal Windows uninstall flow and Android app removal flow.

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
- No general IM compatibility promise is made in this package. Any IM claim must stay tied to one named app and version with current evidence.
- No public support claims are made for iOS, macOS, Linux, WebRTC/browser clients, offline ASR, or non-LAN operation.

## Diagnostics and Help

- Diagnostics export is manual and privacy-safe by default.
- See the bundled `docs/support/support-matrix.md` for the exact claim line.
- See the bundled `docs/support/diagnostics-guide.md` for troubleshooting and export guidance.
