# Contributing to Typefree

## Development Setup

Use the toolchain versions documented in `README.md`. Install dependencies before running checks:

```powershell
pnpm --dir apps/desktop install
Set-Location apps/mobile
flutter pub get
```

## Expected Checks

Run the checks relevant to your change before opening a pull request:

```powershell
node tools/validate_schema.mjs
powershell -ExecutionPolicy Bypass -File tools/check_docs.ps1
cargo fmt --all --check
cargo test -p protocol
pnpm --dir apps/desktop build
```

For mobile changes:

```powershell
Set-Location apps/mobile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```

## Pull Requests

- Keep changes focused.
- Include the user-facing impact.
- Include the checks you ran.
- Do not commit signing keys, local configuration, diagnostics exports, personal device IDs, or generated build outputs.

## Public Boundaries

Typefree is currently Windows-first and Android-first. Claims for other platforms should not be added without validation evidence.
