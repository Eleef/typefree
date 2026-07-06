$ErrorActionPreference = 'Stop'

$required = @(
  'README.md',
  'LICENSE',
  'CONTRIBUTING.md',
  'SECURITY.md',
  'schemas/protocol-v1.schema.json',
  'docs/adr/ADR-0001-mvp-tech-stack.md',
  'docs/support/support-matrix.md',
  'docs/support/diagnostics-guide.md',
  'docs/support/automation-command-harness.md',
  'docs/support/bridge-command-system.md',
  'docs/release/public-mvp-packaging.md'
)

$missing = @()
foreach ($path in $required) {
  if (-not (Test-Path -LiteralPath $path)) {
    $missing += $path
  }
}

if ($missing.Count -gt 0) {
  Write-Error ("Missing required docs or schema files:`n- " + ($missing -join "`n- "))
}

Write-Host 'Documentation baseline OK.'
