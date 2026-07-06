# Public MVP Packaging

This runbook defines the first public MVP packaging surface for Typefree. It is intentionally narrow:

- **Windows-first release lane:** Windows desktop helper + Android companion only
- **Distribution model:** manual download, manual install, and manual replacement of prior builds
- **Updater stance:** no automatic updates, no updater artifacts, no store-managed rollout assumptions

Release claims must stay aligned with [../support/support-matrix.md](../support/support-matrix.md), and release evidence must stay aligned with [../../tests/e2e/windows-delivery/README.md](../../tests/e2e/windows-delivery/README.md).

## Approved Artifacts

| Platform | Artifact | Command | Expected Output |
| --- | --- | --- | --- |
| Windows 11 / 10 validation lane | NSIS installer | `pnpm desktop:bundle:windows` | `apps/desktop/src-tauri/target/release/bundle/nsis/*.exe` |
| Android companion | Release APK | `flutter build apk --release` from `apps/mobile` | `apps/mobile/build/app/outputs/flutter-apk/app-release.apk` |

## Toolchain Baseline

- Node.js Active LTS with `pnpm`
- Rust `1.85+`
- Flutter `3.41.x`
- Windows host for the Tauri Windows bundle lane

## Release Checklist

1. Confirm the public claim line still matches [../support/support-matrix.md](../support/support-matrix.md).
2. Confirm the validation pack has current evidence for the must-pass Windows 11 lanes under [../../tests/e2e/windows-delivery/](../../tests/e2e/windows-delivery/).
3. Confirm version identifiers are aligned:
   - root `package.json`
   - `apps/desktop/package.json`
   - `apps/desktop/src-tauri/tauri.conf.json`
   - `apps/mobile/pubspec.yaml`
4. Run the baseline checks:
   - `pnpm --dir apps/desktop build`
   - `cargo check --manifest-path apps/desktop/src-tauri/Cargo.toml`
   - `flutter analyze` from `apps/mobile`
   - `node tools/validate_schema.mjs`
   - `powershell -ExecutionPolicy Bypass -File tools/check_docs.ps1`
5. Build the Windows installer with `pnpm desktop:bundle:windows`.
6. Provision Android signing:
   - copy `apps/mobile/android/key.properties.example` to `apps/mobile/android/key.properties`
   - provide the real keystore path, passwords, and alias in that local file
   - keep `key.properties`, `*.jks`, and `*.keystore` out of version control
7. Build the Android artifact with `flutter build apk --release` from `apps/mobile`.
8. Assemble the tester package with:
   - the Windows installer
   - the Android APK
   - a filled copy of [package-readme-template.md](package-readme-template.md)
   - a filled copy of [release-notes-template.md](release-notes-template.md)
   - the support docs from `docs/support/`

## Android Signing Boundary

- **Public tester builds must not depend on debug signing.**
- The repo only provides `key.properties.example`; real signing material stays local.
- Local `app-release.apk` production has now been confirmed on a correctly provisioned machine, which proves the repo-side packaging seam.
- For local smoke packaging without a release key, set `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1` before `flutter build apk --release`.
- The debug-signing override is for local verification only and must not be used for external tester distribution.

## Manual Install and Update Expectations

- Windows builds are installed manually from the NSIS installer.
- Android builds are installed manually by sideloading the APK.
- Updating to a new build is a manual replacement operation on both platforms.
- If the Android signing identity changes, testers should expect uninstall-and-reinstall rather than in-place upgrade.

## Extension Seams

The MVP already exposes the seams needed for future platform additions. 5.4 documents them; it does not introduce new platform abstractions.

### Pairing and Protocol Seam

- `schemas/protocol-v1.schema.json`
- `crates/protocol`

Future platforms should reuse the frozen `pair_request`, `pair_accept`, `hello`, `hello_ack`, `insert_text`, `ack`, and `error` contract rather than branching the public protocol.

### Delivery Seam

- `crates/input`
- `crates/platform-windows`

Future platform delivery should plug in as a new platform adapter behind the existing delivery strategy and result model. It should not change the current supported/degraded/unsupported user-facing state categories.

### Diagnostics Seam

- `crates/diagnostics`
- `docs/support/diagnostics-guide.md`

Future platforms should emit the same redaction rules, error taxonomy, and export model so support stays consistent across environments.

## Out of Scope for This MVP Package

- Automatic updates or updater channels
- App-store submission pipelines
- Code-signing secret storage in the repository
- iOS, macOS, Linux, or WebRTC release artifacts
