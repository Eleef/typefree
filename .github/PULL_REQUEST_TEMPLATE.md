## Summary

## User-facing impact

## Tests

- [ ] `node tools/validate_schema.mjs`
- [ ] `powershell -ExecutionPolicy Bypass -File tools/check_docs.ps1`
- [ ] `cargo fmt --all --check`
- [ ] `cargo test -p protocol`
- [ ] `pnpm --dir apps/desktop build`
- [ ] Mobile checks if applicable

## Notes

Do not include signing keys, local config, diagnostics exports, personal device IDs, or generated build outputs.
