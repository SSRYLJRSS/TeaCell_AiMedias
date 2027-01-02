# Display-scale helper for the IME 100% / 150% rows (X-10) in W4-C Phase 2.
# READ-ONLY by default. Changing scaling requires an explicit -Set 100 or -Set 150
# and always records the original per-user values first; -Restore puts them back.
# This uses the standard per-user registry values (HKCU\Control Panel\Desktop
# LogPixels + Win8DpiScaling + WindowMetrics\AppliedDPI) and broadcasts
# WM_SETTINGCHANGE("WindowMetrics"). Some Windows builds only fully apply the new
# scale after signing out and back in; the script records the registry state and
# says so instead of pretending the session already changed.
# Windows PowerShell 5.1 / PowerShell 7+ compatible; ASCII-only.
#
# Usage:
#   pwsh scripts/uat/display-scale.ps1                 # show current state
#   pwsh scripts/uat/display-scale.ps1 -Set 100        # 100% (saves originals)
#   pwsh scripts/uat/display-scale.ps1 -Set 150
#   pwsh scripts/uat/display-scale.ps1 -Restore        # put originals back

[CmdletBinding()]
param(
    [ValidateSet('100','150')][string]$Set = '',
    [switch]$Restore,
    [string]$StateFile = '',
    [string]$RepoRoot = '',
    [string]$ReportPath = '',
    [switch]$NoBroadcast
)

. (Join-Path $PSScriptRoot 'common.ps1')
Assert-WindowsPlatform

$ErrorActionPreference = 'Stop'
$timestamp = Get-UatTimestamp
if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
if (-not $StateFile) { $StateFile = Join-Path $RepoRoot 'build-cache\uat\display-scale-state.json' }
if ($Set -and $Restore) {
    [Console]::Error.WriteLine('ERROR: -Set and -Restore are mutually exclusive.')
    exit 2
}
$action = 'show'
if ($Set) { $action = 'set' }
if ($Restore) { $action = 'restore' }
if (-not $ReportPath) { $ReportPath = Join-Path $RepoRoot ("build-cache\uat\evidence\display-scale-{0}-{1}.json" -f $action, $timestamp) }

$desktopKey = 'HKCU:\Control Panel\Desktop'
$metricsKey = 'HKCU:\Control Panel\Desktop\WindowMetrics'
$valueNames = @('LogPixels', 'Win8DpiScaling', 'AppliedDPI')

$nativeSource = @'
using System;
using System.Runtime.InteropServices;
public static class UatDisplayNative {
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
}
'@

$report = [ordered]@{
    script    = 'scripts/uat/display-scale.ps1'
    action    = $action
    startedAt = Get-UatIsoNow
    stateFile = $StateFile
    checks    = New-Object 'System.Collections.Generic.List[object]'
    error     = $null
    result    = 'failed'
}

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $report.checks.Add([ordered]@{ name = $Name; passed = $Passed; detail = $Detail })
}

function Get-RegDwordInfo {
    param([string]$Path, [string]$Name)
    $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $key) { return [ordered]@{ exists = $false; value = $null } }
    $names = @($key.GetValueNames())
    if ($names -notcontains $Name) { return [ordered]@{ exists = $false; value = $null } }
    return [ordered]@{ exists = $true; value = [int]$key.GetValue($Name) }
}

function Get-ScaleSnapshot {
    return [ordered]@{
        logPixels     = (Get-RegDwordInfo -Path $desktopKey -Name 'LogPixels')
        win8DpiScaling = (Get-RegDwordInfo -Path $desktopKey -Name 'Win8DpiScaling')
        appliedDpi    = (Get-RegDwordInfo -Path $metricsKey -Name 'AppliedDPI')
    }
}

function Get-EffectivePercent {
    param($Snapshot)
    if ($Snapshot.appliedDpi.exists -and $Snapshot.appliedDpi.value -gt 0) {
        return [math]::Round([double]$Snapshot.appliedDpi.value / 96.0 * 100.0, 2)
    }
    if ($Snapshot.logPixels.exists -and $Snapshot.logPixels.value -gt 0) {
        return [math]::Round([double]$Snapshot.logPixels.value / 96.0 * 100.0, 2)
    }
    return $null
}

function Get-DpiForPercent {
    param([string]$Percent)
    switch ($Percent) {
        '100' { return 96 }
        '150' { return 144 }
        default { throw "Unsupported percent: $Percent" }
    }
}

function Set-RegDwordValue {
    param([string]$Path, [string]$Name, [int]$Value)
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value ([int]$Value) -PropertyType DWord -Force | Out-Null
}

function Restore-RegOriginal {
    param([string]$Path, [string]$Name, $Original)
    if ([bool]$Original.exists) {
        Set-RegDwordValue -Path $Path -Name $Name -Value ([int]$Original.value)
    } else {
        Remove-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
    }
}

function Send-SettingChangeBroadcast {
    if ($NoBroadcast) { return $false }
    if (-not ('UatDisplayNative' -as [type])) { Add-Type -TypeDefinition $nativeSource }
    $result = [UIntPtr]::Zero
    $hwndBroadcast = [IntPtr]0xffff
    [void][UatDisplayNative]::SendMessageTimeout($hwndBroadcast, 0x001A, [UIntPtr]::Zero, 'WindowMetrics', 0x0002, 5000, [ref]$result)
    return $true
}

function Invoke-ScaleOriginalRestore {
    param($Original)
    Restore-RegOriginal -Path $desktopKey -Name 'LogPixels' -Original $Original.logPixels
    Restore-RegOriginal -Path $desktopKey -Name 'Win8DpiScaling' -Original $Original.win8DpiScaling
    Restore-RegOriginal -Path $metricsKey -Name 'AppliedDPI' -Original $Original.appliedDpi
    return (Send-SettingChangeBroadcast)
}

function Read-JsonFile {
    param([string]$Path)
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

try {
    $report.before = Get-ScaleSnapshot
    $report.before.percent = Get-EffectivePercent -Snapshot $report.before
    $report.broadcast = $false

    if ($action -eq 'set') {
        $targetDpi = Get-DpiForPercent -Percent $Set
        $existingState = $null
        if (Test-Path -LiteralPath $StateFile -PathType Leaf) {
            try { $existingState = Read-JsonFile -Path $StateFile } catch { $existingState = $null }
        }
        $original = $null
        if ($existingState -and -not [bool]$existingState.restored) {
            # Keep the very first original values across repeated -Set calls.
            $original = [ordered]@{
                logPixels     = [ordered]@{ exists = [bool]$existingState.original.logPixels.exists; value = $existingState.original.logPixels.value }
                win8DpiScaling = [ordered]@{ exists = [bool]$existingState.original.win8DpiScaling.exists; value = $existingState.original.win8DpiScaling.value }
                appliedDpi    = [ordered]@{ exists = [bool]$existingState.original.appliedDpi.exists; value = $existingState.original.appliedDpi.value }
            }
        } else {
            $original = [ordered]@{
                logPixels     = [ordered]@{ exists = [bool]$report.before.logPixels.exists; value = $report.before.logPixels.value }
                win8DpiScaling = [ordered]@{ exists = [bool]$report.before.win8DpiScaling.exists; value = $report.before.win8DpiScaling.value }
                appliedDpi    = [ordered]@{ exists = [bool]$report.before.appliedDpi.exists; value = $report.before.appliedDpi.value }
            }
        }
        $state = [ordered]@{
            schemaVersion = 1
            createdAt     = Get-UatIsoNow
            original      = $original
            before        = $report.before
            target        = [ordered]@{ percent = [int]$Set; dpi = $targetDpi }
            restored      = $false
        }
        Write-JsonFile -Path $StateFile -Object $state
        Add-Check 'original_saved' $true $StateFile

        try {
            Set-RegDwordValue -Path $desktopKey -Name 'LogPixels' -Value $targetDpi
            Set-RegDwordValue -Path $desktopKey -Name 'Win8DpiScaling' -Value 1
            Set-RegDwordValue -Path $metricsKey -Name 'AppliedDPI' -Value $targetDpi
            $report.broadcast = Send-SettingChangeBroadcast

            $after = Get-ScaleSnapshot
            $after.percent = Get-EffectivePercent -Snapshot $after
            $report.after = $after
            $ok = ([bool]$after.logPixels.exists -and [int]$after.logPixels.value -eq $targetDpi -and
                   [bool]$after.appliedDpi.exists -and [int]$after.appliedDpi.value -eq $targetDpi -and
                   [bool]$after.win8DpiScaling.exists -and [int]$after.win8DpiScaling.value -eq 1)
            Add-Check 'registry_matches_target' $ok ("target=$($Set)% dpi=$targetDpi after=logPixels:$($after.logPixels.value),win8:$($after.win8DpiScaling.value),appliedDpi:$($after.appliedDpi.value)")
            $state['afterSet'] = $after
            Write-JsonFile -Path $StateFile -Object $state
            $report.note = 'Full visual/IME effect can require signing out and back in (or restarting Explorer) on Windows 10/11. Verify the actual session scale before running X-10; restore with -Restore.'
            $report.result = 'ok'
            if (-not $ok) { $report.result = 'failed' }
        } catch {
            $originalError = $_
            $autoOk = $false
            $autoDetail = ''
            try {
                $restoredBroadcast = Invoke-ScaleOriginalRestore -Original $state.original
                $restored = Get-ScaleSnapshot
                $restored.percent = Get-EffectivePercent -Snapshot $restored
                $report.after = $restored
                $report.broadcast = $restoredBroadcast
                $autoOk = $true
                $state['restored'] = $true
                $state['restoredAt'] = Get-UatIsoNow
                $state['autoRestoredAfterError'] = $true
                $state['afterRestore'] = $restored
                $stateWriteError = $null
                try { Write-JsonFile -Path $StateFile -Object $state } catch { $stateWriteError = $_.Exception.Message }
                $autoDetail = ("auto-restored original scale after error: after=logPixels:$($restored.logPixels.value),win8:$($restored.win8DpiScaling.value),appliedDpi:$($restored.appliedDpi.value)")
                if ($stateWriteError) { $autoDetail += "; state write failed: $stateWriteError" }
            } catch {
                $autoOk = $false
                $autoDetail = 'auto-restore failed: ' + $_.Exception.Message
            }
            $report.autoRestore = [ordered]@{
                attempted = $true
                ok = $autoOk
                detail = $autoDetail
                originalError = $originalError.Exception.Message
            }
            Add-Check 'auto_restore_after_error' $autoOk $autoDetail
            throw $originalError
        }
    } elseif ($action -eq 'restore') {
        if (-not (Test-Path -LiteralPath $StateFile -PathType Leaf)) {
            throw "State file not found: $StateFile. Nothing to restore (no -Set was recorded)."
        }
        $state = Read-JsonFile -Path $StateFile
        $report.broadcast = Invoke-ScaleOriginalRestore -Original $state.original
        $after = Get-ScaleSnapshot
        $after.percent = Get-EffectivePercent -Snapshot $after
        $report.after = $after
        $ok = $true
        foreach ($name in @('logPixels', 'win8DpiScaling', 'appliedDpi')) {
            $orig = $state.original.$name
            $now = $after.$name
            if ([bool]$orig.exists -ne [bool]$now.exists) { $ok = $false }
            elseif ([bool]$orig.exists -and [int]$orig.value -ne [int]$now.value) { $ok = $false }
        }
        Add-Check 'registry_matches_original' $ok ("after=logPixels:$($after.logPixels.value),win8:$($after.win8DpiScaling.value),appliedDpi:$($after.appliedDpi.value)")
        $state['restored'] = $true
        $state['restoredAt'] = Get-UatIsoNow
        $state['afterRestore'] = $after
        Write-JsonFile -Path $StateFile -Object $state
        $report.result = 'ok'
        if (-not $ok) { $report.result = 'failed' }
    } else {
        $report.result = 'ok'
    }
} catch {
    $report.error = $_.Exception.Message
    $report.result = 'failed'
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
}

$failed = @($report.checks | Where-Object { -not $_.passed })
if ($failed.Count -gt 0) { $report.result = 'failed' }
$report.finishedAt = Get-UatIsoNow
try { Write-JsonFile -Path $ReportPath -Object $report } catch { [Console]::Error.WriteLine("WARN: failed to write report ${ReportPath}: $($_.Exception.Message)") }

$current = if ($report.after) { $report.after } else { $report.before }
Write-Output ("action=$action result=$($report.result) logPixels=$($current.logPixels.value) win8DpiScaling=$($current.win8DpiScaling.value) appliedDpi=$($current.appliedDpi.value) percent=$($current.percent)")
if ($report.note) { Write-Output ("note=$($report.note)") }
Write-Output ("report=$ReportPath")
if ($report.result -ne 'ok') { exit 1 }
exit 0
