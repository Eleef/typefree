param(
    [Parameter(Position = 0)]
    [ValidateSet(
        'desktop-start', 'desktop-health',
        'mobile-build', 'mobile-install', 'mobile-start', 'mobile-health', 'mobile-reset',
        'adb-wire',
        'pair', 'restore',
        'send-text', 'status',
        'desktop-mode', 'diagnostics',
        'smoke', 'smoke-unicode',
        'speech-final', 'speech-confirm', 'voice-loop'
    )]
    [string]$Command,

    [Parameter(Position = 1)]
    [string]$Text,

    [int]$DesktopControlPort = 38900,

    [int]$MobileControlPort = 38901,

    [int]$DesktopBridgePort = 38473
)

$ErrorActionPreference = 'Stop'

if (-not ('VoiceInputBridge.AutomationWindow' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

namespace VoiceInputBridge {
    public static class AutomationWindow {
        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
    }
}
"@
}

if (-not ('VoiceInputBridge.AutomationClipboard' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

namespace VoiceInputBridge {
    public static class AutomationClipboard {
        public const uint CF_UNICODETEXT = 13;
        public const uint GMEM_MOVEABLE = 0x0002;

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool OpenClipboard(IntPtr hWndNewOwner);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool CloseClipboard();

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool EmptyClipboard();

        [DllImport("user32.dll", SetLastError = true)]
        public static extern int CountClipboardFormats();

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool IsClipboardFormatAvailable(uint format);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern IntPtr GetClipboardData(uint format);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern IntPtr SetClipboardData(uint format, IntPtr memory);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern IntPtr GlobalAlloc(uint flags, UIntPtr bytes);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern IntPtr GlobalLock(IntPtr memory);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern bool GlobalUnlock(IntPtr memory);

        [DllImport("kernel32.dll", SetLastError = true)]
        public static extern IntPtr GlobalFree(IntPtr memory);
    }
}
"@
}

function Get-RepoRoot {
    return (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

function Invoke-NativeOrThrow {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [string]$WorkingDirectory
    )

    $oldLocation = Get-Location
    try {
        if ($WorkingDirectory) {
            Set-Location $WorkingDirectory
        }
        & $FilePath @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "$FilePath exited with code $LASTEXITCODE"
        }
    }
    finally {
        if ($WorkingDirectory) {
            Set-Location $oldLocation
        }
    }
}

function Invoke-AdbWithTimeout {
    param(
        [Parameter(Mandatory = $true)]
        [string]$AdbPath,
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [int]$TimeoutSeconds = 25
    )

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $AdbPath
    $startInfo.WorkingDirectory = Get-RepoRoot
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.Arguments = ($Arguments | ForEach-Object {
            if ($_ -match '\s|"') {
                '"' + ($_ -replace '"', '\"') + '"'
            }
            else {
                $_
            }
        }) -join ' '

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    [void]$process.Start()

    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        try { $process.Kill() } catch { }
        throw "adb $($Arguments -join ' ') hung; likely device-side install/permission confirmation. Please confirm USB install on the device."
    }

    $stdout = $process.StandardOutput.ReadToEnd().Trim()
    $stderr = $process.StandardError.ReadToEnd().Trim()
    if ($process.ExitCode -ne 0) {
        $details = @($stdout, $stderr) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        if ($details.Count -gt 0) {
            throw "adb $($Arguments -join ' ') exited with code $($process.ExitCode): $($details -join ' | ')"
        }
        throw "adb $($Arguments -join ' ') exited with code $($process.ExitCode)"
    }
}

function Invoke-JsonRequest {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Method,
        [Parameter(Mandatory = $true)]
        [string]$Uri,
        [string]$Body,
        [string]$ContentType = 'application/json',
        [int]$TimeoutSeconds = 8
    )

    $params = @{
        Method = $Method
        Uri = $Uri
        TimeoutSec = $TimeoutSeconds
    }

    if ($PSBoundParameters.ContainsKey('Body')) {
        $params['Body'] = $Body
        $params['ContentType'] = $ContentType
    }

    $response = Invoke-RestMethod @params
    return $response
}

function Read-TextFileCapped {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [int]$MaxChars = 8192
    )

    if (-not (Test-Path $Path)) {
        return [pscustomobject]@{ text = ''; byte_length = 0; truncated = $false }
    }

    $fileItem = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    $byteLength = if ($fileItem) { [int64]$fileItem.Length } else { 0 }

    # Avoid reading a huge file into memory; read up to MaxChars via a stream.
    $reader = $null
    try {
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8, $true)
        $buffer = New-Object char[] $MaxChars
        $readCount = $reader.Read($buffer, 0, $MaxChars)
        $text = if ($readCount -gt 0) { -join $buffer[0..($readCount - 1)] } else { '' }
        $truncated = $false
        try {
            if (-not $reader.EndOfStream) { $truncated = $true }
        }
        catch {
        }
        return [pscustomobject]@{ text = $text; byte_length = $byteLength; truncated = $truncated }
    }
    catch {
        # Fallback: best-effort raw read (still capped)
        try {
            $text = (Get-Content -LiteralPath $Path -Raw -ErrorAction SilentlyContinue)
            if ($null -eq $text) { $text = '' }
            $truncated = $text.Length -gt $MaxChars
            if ($truncated) { $text = $text.Substring(0, $MaxChars) }
            return [pscustomobject]@{ text = $text; byte_length = $byteLength; truncated = $truncated }
        }
        catch {
            return [pscustomobject]@{ text = ''; byte_length = $byteLength; truncated = $false }
        }
    }
    finally {
        if ($reader) {
            try { $reader.Close() } catch { }
            try { $reader.Dispose() } catch { }
        }
    }
}

function Invoke-WithClipboardOpen {
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock]$Script,
        [int]$TimeoutMilliseconds = 1500
    )

    $deadline = (Get-Date).AddMilliseconds($TimeoutMilliseconds)
    do {
        if ([VoiceInputBridge.AutomationClipboard]::OpenClipboard([IntPtr]::Zero)) {
            try {
                return & $Script
            }
            finally {
                [VoiceInputBridge.AutomationClipboard]::CloseClipboard() | Out-Null
            }
        }

        Start-Sleep -Milliseconds 50
    } while ((Get-Date) -lt $deadline)

    throw 'clipboard was busy and could not be opened'
}

function Get-SimpleUnicodeClipboardSnapshot {
    return Invoke-WithClipboardOpen -Script {
        $formatCount = [VoiceInputBridge.AutomationClipboard]::CountClipboardFormats()
        if ($formatCount -eq 0) {
            return [pscustomobject]@{
                state = 'empty'
                text = ''
            }
        }

        if ($formatCount -gt 1 -or -not [VoiceInputBridge.AutomationClipboard]::IsClipboardFormatAvailable([VoiceInputBridge.AutomationClipboard]::CF_UNICODETEXT)) {
            return [pscustomobject]@{
                state = 'unsupported'
                text = $null
            }
        }

        $handle = [VoiceInputBridge.AutomationClipboard]::GetClipboardData([VoiceInputBridge.AutomationClipboard]::CF_UNICODETEXT)
        if ($handle -eq [IntPtr]::Zero) {
            throw 'clipboard unicode text handle was unavailable'
        }

        $locked = [VoiceInputBridge.AutomationClipboard]::GlobalLock($handle)
        if ($locked -eq [IntPtr]::Zero) {
            throw 'clipboard unicode text buffer could not be locked'
        }

        try {
            return [pscustomobject]@{
                state = 'simple_unicode'
                text = [System.Runtime.InteropServices.Marshal]::PtrToStringUni($locked)
            }
        }
        finally {
            [void][VoiceInputBridge.AutomationClipboard]::GlobalUnlock($handle)
        }
    }
}

function Set-SimpleUnicodeClipboardText {
    param([Parameter(Mandatory = $true)][string]$Text)

    $bytes = [System.Text.Encoding]::Unicode.GetBytes($Text + [char]0)
    $allocation = [VoiceInputBridge.AutomationClipboard]::GlobalAlloc(
        [VoiceInputBridge.AutomationClipboard]::GMEM_MOVEABLE,
        [System.UIntPtr]::new([uint64]$bytes.Length)
    )
    if ($allocation -eq [IntPtr]::Zero) {
        throw 'clipboard allocation failed'
    }

    $locked = [VoiceInputBridge.AutomationClipboard]::GlobalLock($allocation)
    if ($locked -eq [IntPtr]::Zero) {
        [void][VoiceInputBridge.AutomationClipboard]::GlobalFree($allocation)
        throw 'clipboard allocation could not be locked'
    }

    try {
        [System.Runtime.InteropServices.Marshal]::Copy($bytes, 0, $locked, $bytes.Length)
    }
    finally {
        [void][VoiceInputBridge.AutomationClipboard]::GlobalUnlock($allocation)
    }

    try {
        Invoke-WithClipboardOpen -Script {
            if (-not [VoiceInputBridge.AutomationClipboard]::EmptyClipboard()) {
                throw 'clipboard could not be emptied'
            }

            $result = [VoiceInputBridge.AutomationClipboard]::SetClipboardData(
                [VoiceInputBridge.AutomationClipboard]::CF_UNICODETEXT,
                $allocation
            )
            if ($result -eq [IntPtr]::Zero) {
                throw 'clipboard unicode text could not be written'
            }
        } | Out-Null

        $allocation = [IntPtr]::Zero
    }
    finally {
        if ($allocation -ne [IntPtr]::Zero) {
            [void][VoiceInputBridge.AutomationClipboard]::GlobalFree($allocation)
        }
    }
}

function Ensure-SmokeUnicodeClipboardPrecondition {
    $snapshot = Get-SimpleUnicodeClipboardSnapshot
    if ($snapshot.state -eq 'unsupported') {
        $marker = '__voiceinputbridge_unicode_smoke_marker__'
        Set-SimpleUnicodeClipboardText -Text $marker
        return [pscustomobject]@{
            state = 'overwritten_with_marker'
            text = $marker
        }
    }

    return [pscustomobject]@{
        state = $snapshot.state
        text = $snapshot.text
    }
}

function Invoke-DesktopControlRequest {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Method,
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [string]$Body,
        [string]$ContentType = 'application/json',
        [int]$TimeoutSeconds = 8
    )

    $params = @{
        Method = $Method
        Uri = "$(Get-DesktopBaseUri)$Path"
    }

    if ($PSBoundParameters.ContainsKey('Body')) {
        $params['Body'] = $Body
        $params['ContentType'] = $ContentType
    }

    $response = Invoke-JsonRequest @params -TimeoutSeconds $TimeoutSeconds

    if ($response.status -ne 'ok') {
        $stepDetail = if ($response.step) { " [$($response.step)]" } else { '' }
        throw ("desktop control returned error{0}: {1}" -f $stepDetail, $response.error)
    }

    return $response.data
}

function Ensure-Adb {
    $adb = 'C:\Android\platform-tools\adb.exe'
    if (-not (Test-Path $adb)) {
        throw "adb not found at $adb"
    }
    return $adb
}

function Ensure-Flutter {
    $candidates = @(
        'flutter'
    )

    foreach ($candidate in $candidates) {
        if ($candidate -eq 'flutter') {
            $command = Get-Command flutter -ErrorAction SilentlyContinue
            if ($command) {
                return $command.Source
            }
            continue
        }

        if (Test-Path $candidate) {
            return $candidate
        }
    }

    throw 'flutter executable was not found'
}

function Get-DesktopExePath {
    return Join-Path (Get-RepoRoot) 'target\debug\voiceinputbridge-desktop.exe'
}

function Get-DesktopRoot {
    return Join-Path (Get-RepoRoot) 'apps\desktop'
}

function Build-DesktopShell {
    Invoke-NativeOrThrow `
        -FilePath 'pnpm' `
        -Arguments @('tauri', 'build', '--debug', '--no-bundle') `
        -WorkingDirectory (Get-DesktopRoot)
}

function Stop-DesktopControlHosts {
    $processes = Get-Process -Name 'voiceinputbridge-desktop' -ErrorAction SilentlyContinue
    if (-not $processes) {
        return
    }

    foreach ($process in $processes) {
        try {
            Stop-Process -Id $process.Id -Force -ErrorAction Stop
        }
        catch {
        }
    }

    Start-Sleep -Milliseconds 800
}

function Test-DesktopBinaryIsCurrent {
    $desktopExe = Get-DesktopExePath
    if (-not (Test-Path $desktopExe)) {
        return $false
    }

    $sourceRoots = @(
        (Join-Path (Get-DesktopRoot) 'package.json'),
        (Join-Path (Get-DesktopRoot) 'index.html'),
        (Join-Path (Get-DesktopRoot) 'src'),
        (Join-Path (Get-DesktopRoot) 'vite.config.ts'),
        (Join-Path (Get-RepoRoot) 'apps\desktop\src-tauri\Cargo.toml'),
        (Join-Path (Get-RepoRoot) 'apps\desktop\src-tauri\tauri.conf.json'),
        (Join-Path (Get-RepoRoot) 'apps\desktop\src-tauri\src'),
        (Join-Path (Get-RepoRoot) 'crates\core'),
        (Join-Path (Get-RepoRoot) 'crates\diagnostics'),
        (Join-Path (Get-RepoRoot) 'crates\input'),
        (Join-Path (Get-RepoRoot) 'crates\platform-windows'),
        (Join-Path (Get-RepoRoot) 'crates\protocol')
    )

    $binaryWriteTime = (Get-Item $desktopExe).LastWriteTimeUtc
    foreach ($root in $sourceRoots) {
        if (-not (Test-Path $root)) {
            continue
        }

        if ((Get-Item $root) -is [System.IO.DirectoryInfo]) {
            $newestSource = Get-ChildItem -Path $root -Recurse -File |
                Sort-Object LastWriteTimeUtc -Descending |
                Select-Object -First 1
            if ($newestSource -and $newestSource.LastWriteTimeUtc -gt $binaryWriteTime) {
                return $false
            }
            continue
        }

        if ((Get-Item $root).LastWriteTimeUtc -gt $binaryWriteTime) {
            return $false
        }
    }

    return $true
}

function Get-MobileRoot {
    return Join-Path (Get-RepoRoot) 'apps\mobile'
}

function Get-MobileDebugApkPath {
    return Join-Path (Get-MobileRoot) 'build\app\outputs\flutter-apk\app-debug.apk'
}

function Require-AndroidDevice {
    param([string]$AdbPath)
    $lines = & $AdbPath devices
    $deviceLines = $lines | Where-Object { $_ -match '^\S+\s+device$' }
    if (-not $deviceLines -or $deviceLines.Count -eq 0) {
        throw 'no Android device is connected via adb'
    }
}

function Connect-MobileControl {
    param([string]$AdbPath)
    Require-AndroidDevice -AdbPath $AdbPath
    & $AdbPath forward "tcp:$MobileControlPort" "tcp:$MobileControlPort" | Out-Null
}

function Connect-DesktopBridgeForDevice {
    param([string]$AdbPath)
    Require-AndroidDevice -AdbPath $AdbPath
    & $AdbPath reverse "tcp:$DesktopBridgePort" "tcp:$DesktopBridgePort" | Out-Null
}

function Get-DesktopBaseUri {
    return "http://127.0.0.1:$DesktopControlPort"
}

function Get-MobileBaseUri {
    return "http://127.0.0.1:$MobileControlPort"
}

function Wait-ForDesktopHealth {
    param([int]$TimeoutSeconds = 15)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        try {
            return Assert-DesktopHealth
        }
        catch {
            Start-Sleep -Milliseconds 500
        }
    } while ((Get-Date) -lt $deadline)

    throw 'desktop control surface did not become healthy before timeout'
}

function Get-DesktopPairingEntry {
    Invoke-DesktopControlRequest -Method 'GET' -Path '/pairing-entry'
}

function Get-ReadyDesktopPairingEntry {
    $entry = Get-DesktopPairingEntry
    if ($entry.qr_payload_json -and -not $entry.refresh_required) {
        return $entry
    }

    return Invoke-DesktopControlRequest -Method 'POST' -Path '/pairing-entry/refresh'
}

function Get-MobileHealth {
    Invoke-JsonRequest -Method 'GET' -Uri "$(Get-MobileBaseUri)/health"
}

function Assert-DesktopHealth {
    $health = Invoke-DesktopControlRequest -Method 'GET' -Path '/health'
    return [pscustomobject]@{
        status = 'ok'
        surface = $health.surface
    }
}

function Assert-MobileHealth {
    param([string]$AdbPath)
    Connect-MobileControl -AdbPath $AdbPath
    Get-MobileHealth
}

function Wait-ForMobileHealth {
    param(
        [Parameter(Mandatory = $true)]
        [string]$AdbPath,
        [int]$TimeoutSeconds = 20
    )

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        try {
            return Assert-MobileHealth -AdbPath $AdbPath
        }
        catch {
            Start-Sleep -Milliseconds 500
        }
    } while ((Get-Date) -lt $deadline)

    throw 'mobile control surface did not become healthy before timeout'
}

function Convert-ToAdbReverseQrPayloadJson {
    param([Parameter(Mandatory = $true)] $PairingEntry)

    if (-not $PairingEntry.qr_payload_json) {
        throw 'desktop pairing entry does not expose qr_payload_json'
    }

    $payload = $PairingEntry.qr_payload_json | ConvertFrom-Json
    $payload.endpoint = "wss://127.0.0.1:$DesktopBridgePort/ws"
    return ($payload | ConvertTo-Json -Compress)
}

function Start-DesktopControlHost {
    try {
        $health = Assert-DesktopHealth
        if (Test-DesktopBinaryIsCurrent) {
            try {
                Get-DesktopDiagnosticsSnapshot | Out-Null
                return [pscustomobject]@{
                    status = 'already_running'
                    health = $health
                }
            }
            catch {
            }
        }
    }
    catch {
    }

    Stop-DesktopControlHosts

    $desktopExe = Get-DesktopExePath
    if (-not (Test-DesktopBinaryIsCurrent)) {
        Build-DesktopShell
    }

    $env:VOICEINPUTBRIDGE_CONTROL_PORT = "$DesktopControlPort"
    $process = Start-Process `
        -FilePath $desktopExe `
        -WorkingDirectory (Join-Path (Get-RepoRoot) 'apps\desktop\src-tauri') `
        -PassThru
    $health = Wait-ForDesktopHealth

    return [pscustomobject]@{
        status = 'started'
        pid = $process.Id
        health = $health
    }
}

function Build-MobileAutomationApk {
    $flutter = Ensure-Flutter
    $mobileRoot = Get-MobileRoot

    Invoke-NativeOrThrow `
        -FilePath $flutter `
        -Arguments @(
            'build',
            'apk',
            '--debug',
            '--dart-define=VOICEINPUTBRIDGE_AUTOMATION_SERVER=true',
            '--dart-define=VOICEINPUTBRIDGE_AUTOMATION_PORT=38901'
        ) `
        -WorkingDirectory $mobileRoot

    $apkPath = Get-MobileDebugApkPath
    if (-not (Test-Path $apkPath)) {
        throw "mobile automation apk was not generated at $apkPath"
    }

    return [pscustomobject]@{
        status = 'built'
        apk_path = $apkPath
    }
}

function Start-MobileAutomationApp {
    param([string]$AdbPath)

    Require-AndroidDevice -AdbPath $AdbPath
    Invoke-AdbWithTimeout `
        -AdbPath $AdbPath `
        -Arguments @('shell', 'monkey', '-p', 'com.jiang.voiceinputbridge', '-c', 'android.intent.category.LAUNCHER', '1')

    return Wait-ForMobileHealth -AdbPath $AdbPath
}

function Install-MobileAutomationApk {
    param([string]$AdbPath)

    $apkPath = Get-MobileDebugApkPath
    if (-not (Test-Path $apkPath)) {
        throw "mobile debug automation apk not found at $apkPath; run mobile-build first"
    }

    Require-AndroidDevice -AdbPath $AdbPath
    Invoke-AdbWithTimeout -AdbPath $AdbPath -Arguments @('shell', 'am', 'force-stop', 'com.jiang.voiceinputbridge')
    Invoke-AdbWithTimeout -AdbPath $AdbPath -Arguments @('install', '-r', $apkPath)

    $health = Start-MobileAutomationApp -AdbPath $AdbPath

    return [pscustomobject]@{
        status = 'installed'
        apk_path = $apkPath
        health = $health
    }
}

function Mobile-Reset {
    param([string]$AdbPath)

    Require-AndroidDevice -AdbPath $AdbPath

    $apkPath = Get-MobileDebugApkPath
    $hadApk = Test-Path $apkPath

    Invoke-AdbWithTimeout -AdbPath $AdbPath -Arguments @('shell', 'am', 'force-stop', 'com.jiang.voiceinputbridge')

    if ($hadApk) {
        try {
            Invoke-AdbWithTimeout -AdbPath $AdbPath -Arguments @('install', '-r', $apkPath) -TimeoutSeconds 25
        }
        catch {
            throw "mobile-reset failed during install: $($_.Exception.Message). Ensure device-side USB install confirmation is allowed."
        }
    }

    $health = Start-MobileAutomationApp -AdbPath $AdbPath

    return [pscustomobject]@{
        status = if ($hadApk) { 'reinstalled' } else { 'restarted' }
        apk_path = if ($hadApk) { $apkPath } else { $null }
        health = $health
    }
}

function Wait-ForPendingRequest {
    param([int]$TimeoutSeconds = 12)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $entry = Get-DesktopPairingEntry
        if ($entry.pending_requests -and $entry.pending_requests.Count -gt 0) {
            return $entry
        }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)

    throw 'desktop did not receive a pending pair request before timeout'
}

function Wait-ForMobileConnected {
    param([int]$TimeoutSeconds = 12)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    do {
        $health = Get-MobileHealth
        if ($health.connection.status -eq 'connected') {
            return $health
        }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)

    throw 'mobile control surface did not report connected before timeout'
}

function Restore-MobileBridgeIfNeeded {
    param([string]$AdbPath)

    $health = Assert-MobileHealth -AdbPath $AdbPath
    if ($health.connection.status -eq 'connected') {
        return $health
    }
    if ($health.connection.status -eq 'unpaired') {
        throw 'mobile is not paired yet; run pair first'
    }

    Invoke-JsonRequest -Method 'POST' -Uri "$(Get-MobileBaseUri)/pairing/restore" | Out-Null
    return Wait-ForMobileConnected
}

function Ensure-DesktopMode {
    param([string]$Mode)
    Invoke-DesktopControlRequest -Method 'POST' -Path "/settings/delivery-mode/$Mode"
}

function Get-DesktopConnectionStatus {
    Invoke-DesktopControlRequest -Method 'GET' -Path '/connection-status'
}

function Get-DesktopDiagnosticsSnapshot {
    Invoke-DesktopControlRequest -Method 'GET' -Path '/diagnostics/snapshot'
}

function Get-DesktopEnhancedDiagnosticsStatus {
    Invoke-DesktopControlRequest -Method 'GET' -Path '/diagnostics/enhanced-status'
}

function Export-DesktopDiagnostics {
    # Export may involve disk IO / packaging; allow more time than typical control calls.
    Invoke-DesktopControlRequest -Method 'POST' -Path '/diagnostics/export' -TimeoutSeconds 30
}

function Get-LatestDiagnosticsSummary {
    $snapshot = Get-DesktopDiagnosticsSnapshot
    if (-not $snapshot.recent_summaries -or $snapshot.recent_summaries.Count -eq 0) {
        return $null
    }
    return $snapshot.recent_summaries[0]
}

function Set-DesktopForegroundWindow {
    param(
        [Parameter(Mandatory = $true)]
        [int]$ProcessId,
        [int]$TimeoutSeconds = 5
    )

    $shell = New-Object -ComObject WScript.Shell
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $process = Get-Process -Id $ProcessId -ErrorAction Stop
    do {
        $process.Refresh()
        $windowHandle = $process.MainWindowHandle
        if ($windowHandle -ne 0) {
            [VoiceInputBridge.AutomationWindow]::ShowWindowAsync($windowHandle, 9) | Out-Null
            $shell.SendKeys('%')
            Start-Sleep -Milliseconds 100
            if ([VoiceInputBridge.AutomationWindow]::SetForegroundWindow($windowHandle)) {
                Start-Sleep -Milliseconds 250
                return
            }
        }

        if ($process.MainWindowTitle -and $shell.AppActivate($process.MainWindowTitle)) {
            Start-Sleep -Milliseconds 250
            return
        }
        Start-Sleep -Milliseconds 200
    } while ((Get-Date) -lt $deadline)

    throw "failed to foreground desktop process $ProcessId"
}

function Resolve-NotepadWindowProcess {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [int]$TimeoutSeconds = 10
    )

    $fileName = [System.IO.Path]::GetFileName($FilePath)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)

    do {
        $candidate = Get-Process -Name 'notepad' -ErrorAction SilentlyContinue |
            Where-Object {
                $_.MainWindowHandle -ne 0 -and
                $_.MainWindowTitle -like "*$fileName*"
            } |
            Sort-Object StartTime -Descending |
            Select-Object -First 1

        if ($candidate) {
            return $candidate
        }

        Start-Sleep -Milliseconds 300
    } while ((Get-Date) -lt $deadline)

    throw "failed to resolve the Notepad window for $fileName"
}

function Save-NotepadBuffer {
    param([Parameter(Mandatory = $true)][int]$ProcessId)

    $shell = New-Object -ComObject WScript.Shell
    if (-not $shell.AppActivate($ProcessId)) {
        throw "failed to re-activate notepad process $ProcessId for save"
    }
    Start-Sleep -Milliseconds 250
    $shell.SendKeys('^s')
    Start-Sleep -Milliseconds 700
}

function Bridge-Pair-Or-Restore {
    param([string]$AdbPath)
    try {
        return Restore-MobileBridgeIfNeeded -AdbPath $AdbPath
    }
    catch {
        # Fallback to a fresh pair
        $pairResult = & $PSCommandPath 'pair'
        return $pairResult
    }
}

function Run-SmokeClipboard {
    param(
        [string]$AdbPath,
        [string]$Text = 'hello_from_phone'
    )

    Start-DesktopControlHost | Out-Null
    Start-MobileAutomationApp -AdbPath $AdbPath | Out-Null
    Bridge-Pair-Or-Restore -AdbPath $AdbPath | Out-Null
    Ensure-DesktopMode -Mode 'clipboard_only' | Out-Null
    $sendResult = Invoke-JsonRequest -Method 'POST' -Uri "$(Get-MobileBaseUri)/bridge/send-text" -Body (@{ text = $Text } | ConvertTo-Json -Compress) -ContentType 'application/json'
    Start-Sleep -Milliseconds 500
    $clipboard = Get-Clipboard
    $diagnostics = Get-DesktopDiagnosticsSnapshot
    $latest = Get-LatestDiagnosticsSummary

    return [pscustomobject]@{
        status = if ($clipboard -eq $Text) { 'passed' } else { 'failed' }
        clipboard = $clipboard
        expected = $Text
        send_result = $sendResult
        diagnostics = [pscustomobject]@{
            total_records = $diagnostics.total_records
            latest_summary = $latest
        }
    }
}

function Run-SmokeUnicode {
    param(
        [string]$AdbPath,
        [string]$Text = 'hello_from_phone'
    )

    Start-DesktopControlHost | Out-Null
    Start-MobileAutomationApp -AdbPath $AdbPath | Out-Null
    Bridge-Pair-Or-Restore -AdbPath $AdbPath | Out-Null
    Ensure-DesktopMode -Mode 'automatic' | Out-Null

    $clipboardPrecondition = Ensure-SmokeUnicodeClipboardPrecondition
    $tempDirectory = Join-Path ([System.IO.Path]::GetTempPath()) 'voiceinputbridge-smoke'
    New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
    $tempFile = Join-Path $tempDirectory "unicode-smoke-$([Guid]::NewGuid().ToString('N')).txt"
    Set-Content -Path $tempFile -Value '' -Encoding UTF8
    $launcherProcess = $null
    $notepadProcess = $null
    $sendResult = $null
    $normalizedContent = ''
    $observedPreview = ''
    $observedByteLength = 0
    $observedTruncated = $false

    try {
        $launcherProcess = Start-Process -FilePath 'notepad.exe' -ArgumentList @($tempFile) -PassThru
        $notepadProcess = Resolve-NotepadWindowProcess -FilePath $tempFile -TimeoutSeconds 12
        Set-DesktopForegroundWindow -ProcessId $notepadProcess.Id -TimeoutSeconds 8
        Start-Sleep -Milliseconds 500

        $sendResult = Invoke-JsonRequest `
            -Method 'POST' `
            -Uri "$(Get-MobileBaseUri)/bridge/send-text" `
            -Body (@{ text = $Text } | ConvertTo-Json -Compress) `
            -ContentType 'application/json' `
            -TimeoutSeconds 10

        Start-Sleep -Milliseconds 800
        Save-NotepadBuffer -ProcessId $notepadProcess.Id

        $deadline = (Get-Date).AddSeconds(10)
        while ((Get-Date) -lt $deadline) {
            $cap = Read-TextFileCapped -Path $tempFile -MaxChars 8192
            $observedPreview = $cap.text
            $observedByteLength = $cap.byte_length
            $observedTruncated = $cap.truncated
            $normalizedContent = ($observedPreview).TrimEnd("`r", "`n")
            if ($normalizedContent -eq $Text) {
                break
            }
            Start-Sleep -Milliseconds 400
        }
    }
    finally {
        try {
            if ($notepadProcess -and -not $notepadProcess.HasExited) {
                $notepadProcess.CloseMainWindow() | Out-Null
                Start-Sleep -Milliseconds 500
                if (-not $notepadProcess.HasExited) {
                    $notepadProcess.Kill()
                }
            }
        }
        catch {
        }

        try {
            if ($launcherProcess -and -not $launcherProcess.HasExited) {
                $launcherProcess.Kill()
            }
        }
        catch {
        }
    }

    $diagnostics = Get-DesktopDiagnosticsSnapshot
    $latest = Get-LatestDiagnosticsSummary
    $isUnicode = $latest -and $latest.method_label -match 'Unicode'
    $resultStatus = if ($normalizedContent -eq $Text -and $isUnicode) { 'passed' } else { 'failed' }

    return [pscustomobject]@{
        status = $resultStatus
        expected = $Text
        observed = $normalizedContent
        observed_preview = $observedPreview
        observed_byte_length = $observedByteLength
        observed_truncated = $observedTruncated
        note = 'requires desktop unicode path; fails if clipboard fallback occurs'
        temp_file = $tempFile
        clipboard_precondition = $clipboardPrecondition
        send_result = $sendResult
        diagnostics = [pscustomobject]@{
            latest_summary = $latest
            total_records = $diagnostics.total_records
        }
    }
}

function Run-DiagnosticsSummary {
    Start-DesktopControlHost | Out-Null
    return [ordered]@{
        connection_status = Get-DesktopConnectionStatus
        diagnostics_snapshot = Get-DesktopDiagnosticsSnapshot
        enhanced_status = Get-DesktopEnhancedDiagnosticsStatus
        export = Export-DesktopDiagnostics
    }
}

function Run-SpeechSimulateFinal {
    param(
        [string]$Text
    )
    if ([string]::IsNullOrWhiteSpace($Text)) {
        throw 'speech-final requires text'
    }
    $body = @{ text = $Text } | ConvertTo-Json -Compress
    Invoke-JsonRequest -Method 'POST' -Uri "$(Get-MobileBaseUri)/speech/simulate-final" -Body $body -ContentType 'application/json'
}

function Run-SpeechConfirmSend {
    Invoke-JsonRequest -Method 'POST' -Uri "$(Get-MobileBaseUri)/speech/confirm-send"
}

switch ($Command) {
    'desktop-start' {
        Start-DesktopControlHost | ConvertTo-Json -Depth 8
        break
    }
    'desktop-health' {
        Assert-DesktopHealth | ConvertTo-Json -Depth 8
        break
    }
    'mobile-build' {
        Build-MobileAutomationApk | ConvertTo-Json -Depth 8
        break
    }
    'mobile-install' {
        $adb = Ensure-Adb
        Install-MobileAutomationApk -AdbPath $adb | ConvertTo-Json -Depth 8
        break
    }
    'mobile-reset' {
        $adb = Ensure-Adb
        Mobile-Reset -AdbPath $adb | ConvertTo-Json -Depth 8
        break
    }
    'mobile-start' {
        $adb = Ensure-Adb
        Start-MobileAutomationApp -AdbPath $adb | ConvertTo-Json -Depth 8
        break
    }
    'mobile-health' {
        $adb = Ensure-Adb
        Assert-MobileHealth -AdbPath $adb | ConvertTo-Json -Depth 8
        break
    }
    'adb-wire' {
        $adb = Ensure-Adb
        Connect-MobileControl -AdbPath $adb
        Connect-DesktopBridgeForDevice -AdbPath $adb
        [pscustomobject]@{
            mobile_control = "tcp:$MobileControlPort"
            desktop_bridge = "tcp:$DesktopBridgePort"
            status = 'wired'
        } | ConvertTo-Json -Depth 4
        break
    }
    'pair' {
        $adb = Ensure-Adb
        Assert-DesktopHealth | Out-Null
        Assert-MobileHealth -AdbPath $adb | Out-Null
        Connect-DesktopBridgeForDevice -AdbPath $adb

        Invoke-JsonRequest -Method 'POST' -Uri "$(Get-MobileBaseUri)/pairing/clear" | Out-Null

        $pairingEntry = Get-ReadyDesktopPairingEntry
        $qrPayloadJson = Convert-ToAdbReverseQrPayloadJson -PairingEntry $pairingEntry
        $receipt = Invoke-JsonRequest `
            -Method 'POST' `
            -Uri "$(Get-MobileBaseUri)/pairing/submit-qr" `
            -Body $qrPayloadJson `
            -ContentType 'application/json'

        $pending = Wait-ForPendingRequest
        $approved = Invoke-DesktopControlRequest `
            -Method 'POST' `
            -Path '/pairing-entry/approve-first'
        $mobile = Wait-ForMobileConnected

        [pscustomobject]@{
            receipt = $receipt
            pending_request_count = $pending.pending_requests.Count
            approved_state = $approved.state
            mobile_connection = $mobile.connection
        } | ConvertTo-Json -Depth 8
        break
    }
    'restore' {
        $adb = Ensure-Adb
        Assert-DesktopHealth | Out-Null
        Connect-DesktopBridgeForDevice -AdbPath $adb
        Restore-MobileBridgeIfNeeded -AdbPath $adb | ConvertTo-Json -Depth 8
        break
    }
    'send-text' {
        if ([string]::IsNullOrWhiteSpace($Text)) {
            throw 'send-text requires -Text'
        }
        $adb = Ensure-Adb
        Assert-DesktopHealth | Out-Null
        Connect-DesktopBridgeForDevice -AdbPath $adb
        Restore-MobileBridgeIfNeeded -AdbPath $adb | Out-Null
        $body = @{ text = $Text } | ConvertTo-Json -Compress
        Invoke-JsonRequest `
            -Method 'POST' `
            -Uri "$(Get-MobileBaseUri)/bridge/send-text" `
            -Body $body `
            -ContentType 'application/json' | ConvertTo-Json -Depth 8
        break
    }
    'status' {
        $adb = Ensure-Adb
        $desktop = Assert-DesktopHealth
        $mobile = Assert-MobileHealth -AdbPath $adb
        [pscustomobject]@{
            desktop = $desktop
            mobile = $mobile
            pairing = Get-ReadyDesktopPairingEntry
        } | ConvertTo-Json -Depth 10
        break
    }
    'desktop-mode' {
        if ([string]::IsNullOrWhiteSpace($Text)) {
            throw 'desktop-mode requires -Text automatic|clipboard_only'
        }
        Start-DesktopControlHost | Out-Null
        $result = Ensure-DesktopMode -Mode $Text
        $result | ConvertTo-Json -Depth 8
        break
    }
    'diagnostics' {
        Run-DiagnosticsSummary | ConvertTo-Json -Depth 10
        break
    }
    'smoke' {
        $adb = Ensure-Adb
        Run-SmokeClipboard -AdbPath $adb | ConvertTo-Json -Depth 10
        break
    }
    'smoke-unicode' {
        $adb = Ensure-Adb
        Run-SmokeUnicode -AdbPath $adb | ConvertTo-Json -Depth 10
        break
    }
    'speech-final' {
        if ([string]::IsNullOrWhiteSpace($Text)) {
            throw 'speech-final requires -Text'
        }
        $adb = Ensure-Adb
        Assert-DesktopHealth | Out-Null
        Connect-DesktopBridgeForDevice -AdbPath $adb
        Restore-MobileBridgeIfNeeded -AdbPath $adb | Out-Null
        Run-SpeechSimulateFinal -Text $Text | ConvertTo-Json -Depth 8
        break
    }
    'speech-confirm' {
        $adb = Ensure-Adb
        Assert-DesktopHealth | Out-Null
        Connect-DesktopBridgeForDevice -AdbPath $adb
        Restore-MobileBridgeIfNeeded -AdbPath $adb | Out-Null
        Run-SpeechConfirmSend | ConvertTo-Json -Depth 8
        break
    }
    'voice-loop' {
        $adb = Ensure-Adb
        Start-DesktopControlHost | Out-Null
        Start-MobileAutomationApp -AdbPath $adb | Out-Null
        Bridge-Pair-Or-Restore -AdbPath $adb | Out-Null
        Ensure-DesktopMode -Mode 'clipboard_only' | Out-Null
        $voiceText = if ([string]::IsNullOrWhiteSpace($Text)) { 'hello_from_phone' } else { $Text }
        Run-SpeechSimulateFinal -Text $voiceText | Out-Null
        $sendResult = Run-SpeechConfirmSend
        Start-Sleep -Milliseconds 400
        $clipboard = Get-Clipboard
        $diagnostics = Get-DesktopDiagnosticsSnapshot
        [pscustomobject]@{
            status = if ($clipboard -eq $voiceText) { 'passed' } else { 'failed' }
            expected = $voiceText
            clipboard = $clipboard
            send_result = $sendResult
            diagnostics = [pscustomobject]@{
                total_records = $diagnostics.total_records
                latest_summary = Get-LatestDiagnosticsSummary
            }
        } | ConvertTo-Json -Depth 10
        break
    }
    default {
        throw 'unsupported command'
    }
}
