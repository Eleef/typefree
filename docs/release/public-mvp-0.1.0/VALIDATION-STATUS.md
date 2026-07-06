# Typefree 0.1.0 Validation Status

## Verdict

- **Windows-only tester package:** Verified on this machine.
- **Combined Windows + Android public tester package:** Not yet verified on this machine because the successful Android build was a smoke artifact produced with the debug-signing override.

## Current State

- **Windows desktop packaging:** Verified in-repo. The Windows NSIS installer was produced successfully at `target/release/bundle/nsis/Typefree_0.1.0_x64-setup.exe`.
- **Android release packaging:** Verified in-repo for local smoke packaging. This machine now has a working JDK 17 + Flutter + Android SDK toolchain and successfully completed `flutter build apk --release`.
- **Android release artifact:** Produced locally at `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`, but not approved for external distribution because the successful build used `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1`.

## Claim Evidence Status

- **Windows 11 must-pass claims:** The repo contains the validation pack, support matrix, and evidence templates, but it does not yet contain filled release-window run sheets.
- **Windows 10 claims:** Still advisory only. This remains a regression-check tier, not a public support expansion.
- **IM claims:** Unverified for public promotion. No named app/version has current in-repo evidence.

## Implications for a Tester Package

- A Windows-only tester package can be assembled today with the installer plus the bundled support docs.
- A combined Windows + Android internal validation package can be assembled today by pairing the Windows installer with the locally produced smoke APK.
- A combined Windows + Android public tester package still requires a properly signed Android APK built without the debug-signing override.
- The repo has validation assets for the Windows claim line, but it does not yet bundle filled release-window run sheets.
- Public support wording must remain anchored to `docs/support/support-matrix.md` and must not imply that the current smoke APK is the final Android distribution artifact.

## Remaining External Blockers

- Real Android release signing material is still local-only and intentionally excluded from the repository.
- Final Android public packaging still needs one clean rebuild without `VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1` plus a spot install check of the signed APK.
