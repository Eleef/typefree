# Typefree 0.1.0 Release Handoff

## Release State

- Windows installer is present and verified at `target/release/bundle/nsis/Typefree_0.1.0_x64-setup.exe`.
- Android local smoke packaging is proven by `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`.
- The current Android APK is not approved for external tester distribution because it was built with `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1`.

## External-Release Blocker

- The only remaining blocker for a combined Windows + Android public tester package is real Android release signing material.
- The repository does not include `apps/mobile/android/key.properties`, the release keystore, or the associated passwords and alias.
- No additional repo-side code changes are required before the next signed Android build attempt.

## Local Discovery Result

- No release keystore or `key.properties` is included in this repository.
- A standard Android debug keystore is not suitable for external release signing.
- Release operators must provide their own local signing material outside version control.

## Required Inputs

Before the next release operator starts, provide these local-only materials:

1. `apps/mobile/android/key.properties`
2. The referenced release keystore file
3. `storePassword`
4. `keyAlias`
5. `keyPassword`

## Next Operator Checklist

1. Copy `apps/mobile/android/key.properties.example` to `apps/mobile/android/key.properties`.
2. Fill `key.properties` with the real keystore path, alias, and passwords.
3. Ensure the keystore file is present locally and remains outside version control.
4. From `apps/mobile`, run `flutter build apk --release` without `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1`.
5. Verify the rebuilt APK signing identity and confirm it is not using the debug key.
6. Verify the rebuilt APK installs cleanly on a tester device.
7. Replace the smoke-only Android artifact entry in the package set with the properly signed APK.
8. Reconfirm release docs still match the final artifact set.

## Final Package Decision Tree

- If a properly signed Android APK is produced and spot-installed successfully, assemble the combined Windows + Android public tester package.
- If signing material is still unavailable, ship only the Windows-first tester package and keep Android labeled as not attached for public distribution.

## Package Truth Sources

- `docs/release/public-mvp-0.1.0/README.md`
- `docs/release/public-mvp-0.1.0/RELEASE-NOTES.md`
- `docs/release/public-mvp-0.1.0/VALIDATION-STATUS.md`
- `docs/release/public-mvp-0.1.0/PACKAGE-MANIFEST.md`
