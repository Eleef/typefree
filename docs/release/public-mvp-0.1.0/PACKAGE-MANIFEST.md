# Typefree 0.1.0 Package Manifest

## Release Documents

- [README.md](README.md)
- [RELEASE-NOTES.md](RELEASE-NOTES.md)
- [RELEASE-HANDOFF.md](RELEASE-HANDOFF.md)
- [VALIDATION-STATUS.md](VALIDATION-STATUS.md)

## Support Documents

- [support-matrix.md](../../support/support-matrix.md)
- [diagnostics-guide.md](../../support/diagnostics-guide.md)

## Artifact Status

| Artifact | Status | Path / Note |
| --- | --- | --- |
| Windows installer | Present and verified | `target/release/bundle/nsis/Typefree_0.1.0_x64-setup.exe` |
| Android smoke APK | Present, local verification only | `apps/mobile/build/app/outputs/flutter-apk/app-release.apk` |
| Android external tester APK | Not yet assembled in approved form | Requires local release signing material and a rebuild without `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1` |

## Packaging Notes

- This manifest describes a manual package. It does not imply auto-update, store rollout, or background patching.
- The current Android artifact was produced with `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1` and is valid for local smoke verification only.
- Replace the smoke APK with a properly signed Android APK before any external tester distribution.
