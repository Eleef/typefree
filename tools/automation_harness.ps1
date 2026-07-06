param(
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]] $HarnessArgs
)

$ErrorActionPreference = 'Stop'

$globalArgs = New-Object System.Collections.Generic.List[string]
$commandArgs = New-Object System.Collections.Generic.List[string]
$globalOptionNames = @('--state-root', '--delivery')
$deliveryValueMap = @{
  'clipboard_fallback' = 'clipboard-fallback'
  'clipboard_only' = 'clipboard-only'
}

for ($index = 0; $index -lt $HarnessArgs.Count; $index++) {
  $arg = $HarnessArgs[$index]
  if ($globalOptionNames -contains $arg) {
    $globalArgs.Add($arg)
    if ($index + 1 -ge $HarnessArgs.Count) {
      throw "Missing value for global option '$arg'."
    }
    $index += 1
    $value = $HarnessArgs[$index]
    if ($arg -eq '--delivery' -and $deliveryValueMap.ContainsKey($value)) {
      $value = $deliveryValueMap[$value]
    }
    $globalArgs.Add($value)
    continue
  }

  $commandArgs.Add($arg)
}

$command = @('run', '-p', 'voiceinput-command-harness', '--') + $globalArgs + $commandArgs

& cargo @command
exit $LASTEXITCODE
