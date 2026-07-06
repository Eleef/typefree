# Typefree Release Notes

## Release Identity

- Release version: 0.1.0
- Desktop build: 0.1.0
- Mobile build: 0.1.0+1
- Release date: 2026-04-05

## Included Artifacts

- Windows installer: `Typefree_0.1.0_x64-setup.exe`
- Android APK: a local smoke `app-release.apk` was produced on `2026-04-05`, but the successful build used the debug-signing override and is not the approved external-tester APK

Distribution model: manual package download and manual replacement of prior builds.

## Validation Baseline

- Support boundary for this release is unchanged from the bundled support matrix.
- Windows 11 remains the must-pass baseline.
- Windows 10 remains a suggested validation tier only.

## Known Limitations

- Known limitation: clipboard recovery is best-effort, user-visible, and may require manual paste or refocus.
- Known limitation: unsupported administrator, game, anti-cheat, and custom-control targets remain outside the support promise for this release.
- No general IM compatibility promise is made in this release.
- Android external distribution still requires real signing material because the repo only provides the signing seam and the verified local smoke APK was built with the debug-signing override.

## Diagnostics / Support Path

- This release provides manual diagnostics export only; no automatic background upload is performed.
- Use the bundled diagnostics guide when collecting privacy-safe support evidence.

## Evidence-Gated Compatibility Notes

- Evidence-gated IM target for this release: None. No exact app and version is promoted to a public claim in the current repo docs.
- Additional release-specific notes: The bundled support matrix remains the authority for supported, degraded, and unsupported contexts in 0.1.0, and Android public distribution must use a properly signed APK rather than the local smoke artifact.
