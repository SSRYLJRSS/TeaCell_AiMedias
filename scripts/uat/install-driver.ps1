# Silent install / uninstall / assertion driver for the Flutter NSIS candidate
# (TeaCell AI Media Manager, user-scope install, shortcut name = "Tea " + "guan").
# Drives the real installer with /S, records installer SHA256, exit codes and
# verifies every install/uninstall contract point from packaging/nsis/*.nsi.
# Windows PowerShell 5.1 / PowerShell 7+ compatible; ASCII-only.
#
# Usage:
#   pwsh scripts/uat/install-driver.ps1 -Action install -InstallerPath <setup.exe>
#   pwsh scripts/uat/install-driver.ps1 -Action uninstall
#   pwsh scripts/uat/install-driver.ps1 -Action assert [-ExpectedVersion 1.0.2]

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('install','uninstall','assert')][string]$Action,
    [string]$InstallerPath = '',
    [string]$InstDir = '',
    [string]$DataDir = '',
    [string]$ExpectedVersion = '1.0.2',
    [int]$TimeoutSec = 300,
    [string]$PreviousInstallationId = '',
    [string]$RepoRoot = '',
    [string]$ReportPath = '',
    [switch]$AllowAlreadyAbsent
)

. (Join-Path $PSScriptRoot 'common.ps1')
Assert-WindowsPlatform

$ErrorActionPreference = 'Stop'
$names = Get-UatNames
$timestamp = Get-UatTimestamp
if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
if (-not $InstDir) { $InstDir = Get-DefaultInstDir }
if (-not $DataDir) { $DataDir = Get-DefaultDataDir }
if (-not $ReportPath) { $ReportPath = Join-Path $RepoRoot ("build-cache\uat\evidence\install-driver-{0}-{1}.json" -f $Action, $timestamp) }

$report = [ordered]@{
    script    = 'scripts/uat/install-driver.ps1'
    action    = $Action
    startedAt = Get-UatIsoNow
    checks    = New-Object 'System.Collections.Generic.List[object]'
    error     = $null
    result    = 'failed'
}

function Add-CheckToList {
    param($List, [string]$Name, [bool]$Passed, [string]$Detail)
    $List.Add([ordered]@{ name = $Name; passed = $Passed; detail = $Detail })
}

function Get-RegValueMap {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $entries = Get-RegistryEntries -Path $Path
    $map = @{}
    foreach ($entry in $entries.entries) { $map[[string]$entry.name] = [string]$entry.value }
    return $map
}

function Get-RegValue {
    param($Map, [string]$Name)
    if ($null -eq $Map) { return $null }
    if (-not $Map.ContainsKey($Name)) { return $null }
    return $Map[$Name]
}

function Get-ShortcutExpectations {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $programs = [Environment]::GetFolderPath('Programs')
    return @(
        [ordered]@{ role = 'desktop_tea'; path = (Join-Path $desktop ($names.shortcutName + '.lnk')); shouldExist = $true },
        [ordered]@{ role = 'startmenu_tea'; path = (Join-Path $programs ($names.shortcutName + '.lnk')); shouldExist = $true },
        [ordered]@{ role = 'desktop_product'; path = (Join-Path $desktop ($names.productName + '.lnk')); shouldExist = $false },
        [ordered]@{ role = 'startmenu_product'; path = (Join-Path $programs ($names.productName + '.lnk')); shouldExist = $false }
    )
}

function Get-InstallationId {
    $path = Join-Path $InstDir 'installation-id.txt'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    return ([System.IO.File]::ReadAllText($path)).Trim()
}

function Test-InstalledState {
    param($Checks, [string]$DataFingerprintBefore, [string]$PreviousId, $PreviousSnapshot)
    $reg = Get-RegValueMap -Path $names.uninstallKey
    $exists = ($null -ne $reg)
    Add-CheckToList $Checks 'reg_uninstall_key' $exists $names.uninstallKey
    Add-CheckToList $Checks 'reg_display_name' ((Get-RegValue $reg 'DisplayName') -eq $names.productName) ("actual=" + (Get-RegValue $reg 'DisplayName'))
    Add-CheckToList $Checks 'reg_display_version' ((Get-RegValue $reg 'DisplayVersion') -eq $ExpectedVersion) ("expected=$ExpectedVersion actual=" + (Get-RegValue $reg 'DisplayVersion'))
    Add-CheckToList $Checks 'reg_publisher' ((Get-RegValue $reg 'Publisher') -eq 'TeaCell') ("actual=" + (Get-RegValue $reg 'Publisher'))
    $installLocation = [string](Get-RegValue $reg 'InstallLocation')
    $locOk = ($installLocation.TrimEnd('\') -ieq $InstDir.TrimEnd('\'))
    Add-CheckToList $Checks 'reg_install_location' $locOk ("expected=$InstDir actual=$installLocation")
    $uninst = [string](Get-RegValue $reg 'UninstallString')
    $expectedUninst = '"' + (Join-Path $InstDir 'uninstall.exe') + '"'
    Add-CheckToList $Checks 'reg_uninstall_string' ($uninst -ieq $expectedUninst) ("expected=$expectedUninst actual=$uninst")
    $quiet = [string](Get-RegValue $reg 'QuietUninstallString')
    Add-CheckToList $Checks 'reg_quiet_uninstall_string' (($quiet -ieq ($expectedUninst + ' /S'))) ("actual=$quiet")
    Add-CheckToList $Checks 'reg_main_binary_name' ((Get-RegValue $reg 'MainBinaryName') -eq $names.mainBinary) ("actual=" + (Get-RegValue $reg 'MainBinaryName'))
    Add-CheckToList $Checks 'reg_display_icon' ([string](Get-RegValue $reg 'DisplayIcon') -ieq (Join-Path $InstDir $names.mainBinary)) ("actual=" + (Get-RegValue $reg 'DisplayIcon'))
    $manu = Get-RegValueMap -Path $names.manufacturerKey
    $manuOk = ($null -ne $manu) -and ([string](Get-RegValue $manu '') -ieq $InstDir)
    Add-CheckToList $Checks 'reg_install_dir_value' $manuOk ($names.manufacturerKey + ' default=' + (Get-RegValue $manu ''))

    $mainExe = Join-Path $InstDir $names.mainBinary
    $uninstExe = Join-Path $InstDir 'uninstall.exe'
    Add-CheckToList $Checks 'main_exe_exists' (Test-Path -LiteralPath $mainExe -PathType Leaf) $mainExe
    Add-CheckToList $Checks 'uninstall_exe_exists' (Test-Path -LiteralPath $uninstExe -PathType Leaf) $uninstExe
    $bridge = Join-Path $InstDir 'teacell_bridge.dll'
    Add-CheckToList $Checks 'bridge_dll_exists' (Test-Path -LiteralPath $bridge -PathType Leaf) $bridge
    $ffmpeg = Join-Path $InstDir 'ffmpeg.exe'
    $ffprobe = Join-Path $InstDir 'ffprobe.exe'
    Add-CheckToList $Checks 'ffmpeg_exists' (Test-Path -LiteralPath $ffmpeg -PathType Leaf) $ffmpeg
    Add-CheckToList $Checks 'ffprobe_exists' (Test-Path -LiteralPath $ffprobe -PathType Leaf) $ffprobe
    $agentHost = Join-Path $InstDir 'agent-host'
    Add-CheckToList $Checks 'agent_host_staged' (Test-Path -LiteralPath $agentHost -PathType Container) $agentHost

    $id = Get-InstallationId
    $isGuid = $false
    if ($id) { $isGuid = [System.Guid]::TryParse($id, [ref]([System.Guid]::Empty)) }
    Add-CheckToList $Checks 'installation_id_guid' ($null -ne $id -and $id.Length -gt 0 -and $isGuid) ("value=$id")
    if ($PreviousId) {
        Add-CheckToList $Checks 'installation_id_changed' ($null -ne $id -and $id -ne $PreviousId) ("previous=$PreviousId current=$id")
    } else {
        Add-CheckToList $Checks 'installation_id_changed' $true 'not_applicable: no previous installation-id'
    }

    $shortcutsOk = $true
    $shortcutDetail = New-Object 'System.Collections.Generic.List[string]'
    foreach ($expect in (Get-ShortcutExpectations)) {
        $info = Get-ShortcutInfo -Path $expect.path
        if ([bool]$info.exists -ne [bool]$expect.shouldExist) {
            $shortcutsOk = $false
            $shortcutDetail.Add("$($expect.role):exists=$($info.exists) expected=$($expect.shouldExist)")
            continue
        }
        if ($expect.shouldExist) {
            $targetOk = ($info.targetPath -ieq $mainExe)
            if (-not $targetOk) { $shortcutsOk = $false }
            $shortcutDetail.Add("$($expect.role):target=$($info.targetPath)")
        }
    }
    Add-CheckToList $Checks 'shortcuts_contract' $shortcutsOk (($shortcutDetail -join '; '))

    $legacyHkcu = Test-Path -LiteralPath $names.legacyUninstallKey
    $legacyHklm = Test-Path -LiteralPath ('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\' + $names.shortcutName)
    $hkcuFlutter = Test-Path -LiteralPath $names.uninstallKey
    $hklmFlutter = Test-Path -LiteralPath ('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\' + $names.productName)
    $single = (-not $legacyHkcu) -and (-not $legacyHklm) -and $hkcuFlutter -and (-not $hklmFlutter)
    Add-CheckToList $Checks 'single_uninstall_entry' $single ("legacy_hkcu=$legacyHkcu legacy_hklm=$legacyHklm flutter_hkcu=$hkcuFlutter flutter_hklm=$hklmFlutter")

    $running = @(Get-RunningAppProcesses)
    Add-CheckToList $Checks 'no_residual_process' ($running.Count -eq 0) ("count=$($running.Count)")

    if ($PreviousSnapshot) {
        if ($PreviousSnapshot.installationId) {
            # Already covered by installation_id_changed; keep previous id visible in report.
        }
        if ($PreviousSnapshot.shortcuts) {
            $prevOk = $true
            foreach ($sc in @($PreviousSnapshot.shortcuts)) {
                if ($sc.role -eq 'desktop_tea' -or $sc.role -eq 'startmenu_tea') {
                    if (-not $sc.exists) { $prevOk = $false }
                }
            }
            Add-CheckToList $Checks 'previous_tea_shortcuts_existed' $prevOk 'upgrade baseline'
        }
    }
}

function Test-DataUnchanged {
    param($Checks, [string]$BeforeJson)
    if (-not $BeforeJson) {
        Add-CheckToList $Checks 'data_dir_unchanged' $true 'not_applicable: no baseline captured'
        return
    }
    $before = $BeforeJson | ConvertFrom-Json
    $after = Get-DirectoryFingerprint -Path $DataDir
    # ConvertFrom-Json may parse an ISO timestamp string into DateTime (PowerShell 7+);
    # normalize it back to the same UTC round-trip string Get-DirectoryFingerprint emits.
    $beforeMax = $before.maxLastWriteUtc
    if ($beforeMax -is [datetime]) { $beforeMax = $beforeMax.ToUniversalTime().ToString('o') }
    $beforeMax = [string]$beforeMax
    $afterMax = [string]$after.maxLastWriteUtc
    $same = ([bool]$before.exists -eq [bool]$after.exists) -and ([int]$before.fileCount -eq [int]$after.fileCount) -and ([int64]$before.totalBytes -eq [int64]$after.totalBytes) -and ($beforeMax -eq $afterMax)
    Add-CheckToList $Checks 'data_dir_unchanged' $same ("before=files:$($before.fileCount),bytes:$($before.totalBytes),max:$beforeMax after=files:$($after.fileCount),bytes:$($after.totalBytes),max:$afterMax")
}

try {
    $report.environment = [ordered]@{
        computer  = $env:COMPUTERNAME
        user      = $env:USERNAME
        os        = [System.Environment]::OSVersion.VersionString
        psVersion = $PSVersionTable.PSVersion.ToString()
        instDir   = $InstDir
        dataDir   = $DataDir
    }
    $runningBefore = @(Get-RunningAppProcesses)
    $dataBefore = Get-DirectoryFingerprint -Path $DataDir
    $dataBeforeJson = $dataBefore | ConvertTo-Json -Depth 6
    $report.dataFingerprintBefore = $dataBefore

    switch ($Action) {
        'install' {
            if (-not $InstallerPath) { throw 'InstallerPath is required for -Action install.' }
            if (-not (Test-Path -LiteralPath $InstallerPath -PathType Leaf)) { throw "InstallerPath not found: $InstallerPath" }
            $installerFull = (Resolve-Path -LiteralPath $InstallerPath).Path
            $installerItem = Get-Item -LiteralPath $installerFull
            $installerSha = Get-FileSha256 -Path $installerFull
            $versionInfo = $installerItem.VersionInfo
            $report.installer = [ordered]@{
                path        = $installerFull
                fileName    = $installerItem.Name
                bytes       = [int64]$installerItem.Length
                sha256      = $installerSha
                fileVersion = $versionInfo.FileVersion
                productVersion = $versionInfo.ProductVersion
            }
            Add-CheckToList $report.checks 'app_not_running_before_install' ($runningBefore.Count -eq 0) ("count=$($runningBefore.Count)")
            if ($runningBefore.Count -gt 0) {
                throw ('Close the app before install. Running processes: ' + (($runningBefore | ForEach-Object { "$($_.name)($($_.id))" }) -join ', '))
            }

            $previousId = $PreviousInstallationId
            $prevIdFromDisk = Get-InstallationId
            if (-not $previousId -and $prevIdFromDisk) { $previousId = $prevIdFromDisk }
            $prevReg = Get-RegValueMap -Path $names.uninstallKey
            $prevShortcuts = @()
            foreach ($expect in (Get-ShortcutExpectations)) {
                $info = Get-ShortcutInfo -Path $expect.path
                $info['role'] = $expect.role
                $prevShortcuts += $info
            }
            $previousSnapshot = [ordered]@{
                installationId = $previousId
                displayVersion = (Get-RegValue $prevReg 'DisplayVersion')
                installLocation = (Get-RegValue $prevReg 'InstallLocation')
                shortcuts = $prevShortcuts
            }
            $report.previous = $previousSnapshot
            $report.previousInstallationId = $previousId

            $argLine = '/S'
            $defaultInstDir = Get-DefaultInstDir
            if ($InstDir.TrimEnd('\') -ine $defaultInstDir.TrimEnd('\')) {
                $argLine = '/S /D=' + $InstDir
            }
            $report.installArgs = $argLine
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $proc = Start-Process -FilePath $installerFull -ArgumentList $argLine -PassThru
            $exited = $false
            try { $exited = $proc.WaitForExit($TimeoutSec * 1000) } catch { }
            if (-not $exited) {
                try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch { }
            }
            $sw.Stop()
            $exitCode = $null
            if ($exited) { try { $exitCode = $proc.ExitCode } catch { } }
            $report.installerProcess = [ordered]@{
                pid         = $proc.Id
                exited      = $exited
                exitCode    = $exitCode
                elapsedMs   = [int64]$sw.ElapsedMilliseconds
                timedOut    = (-not $exited)
            }
            Add-CheckToList $report.checks 'installer_exited' $exited ("exitCode=$exitCode elapsedMs=$($sw.ElapsedMilliseconds)")
            Add-CheckToList $report.checks 'installer_exit_code_zero' ($exited -and $exitCode -eq 0) ("exitCode=$exitCode")

            # Poll until registry + main exe + installation-id settle.
            $deadline = (Get-Date).AddSeconds($TimeoutSec)
            $settled = $false
            while ((Get-Date) -lt $deadline) {
                $probeReg = Get-RegValueMap -Path $names.uninstallKey
                $probeExe = Test-Path -LiteralPath (Join-Path $InstDir $names.mainBinary) -PathType Leaf
                $probeId = Get-InstallationId
                if ($probeReg -and $probeExe -and $probeId) { $settled = $true; break }
                Start-Sleep -Milliseconds 300
            }
            Add-CheckToList $report.checks 'installed_artifacts_settled' $settled ("instDir=$InstDir within ${TimeoutSec}s")

            Test-InstalledState -Checks $report.checks -DataFingerprintBefore $dataBeforeJson -PreviousId $previousId -PreviousSnapshot $previousSnapshot
            Test-DataUnchanged -Checks $report.checks -BeforeJson $dataBeforeJson
            $report.installationId = Get-InstallationId
        }
        'uninstall' {
            Add-CheckToList $report.checks 'app_not_running_before_uninstall' ($runningBefore.Count -eq 0) ("count=$($runningBefore.Count)")
            if ($runningBefore.Count -gt 0) {
                throw ('Close the app before uninstall. Running processes: ' + (($runningBefore | ForEach-Object { "$($_.name)($($_.id))" }) -join ', '))
            }
            $uninstExe = Join-Path $InstDir 'uninstall.exe'
            $regBefore = Get-RegValueMap -Path $names.uninstallKey
            if (-not (Test-Path -LiteralPath $uninstExe -PathType Leaf)) {
                $quiet = [string](Get-RegValue $regBefore 'QuietUninstallString')
                if ($quiet) {
                    $m = [regex]::Match($quiet, '^"([^"]+)"')
                    if ($m.Success) { $uninstExe = $m.Groups[1].Value }
                    else { $uninstExe = $quiet.Trim() }
                }
            }
            $uninstExists = Test-Path -LiteralPath $uninstExe -PathType Leaf
            $keyExists = ($null -ne $regBefore)
            if (-not $uninstExists -and -not $keyExists) {
                if ($AllowAlreadyAbsent) {
                    Add-CheckToList $report.checks 'uninstaller_found' $true 'already absent'
                    $report.result = 'ok'
                } else {
                    Add-CheckToList $report.checks 'uninstaller_found' $false ("uninstaller=$uninstExe keyExists=$keyExists")
                    throw "No uninstaller and no uninstall key found under $InstDir; pass -AllowAlreadyAbsent to treat as already uninstalled."
                }
            } else {
                if (-not $uninstExists) { throw "Uninstall registry key exists but uninstaller not found: $uninstExe" }
                $report.uninstaller = $uninstExe
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                $proc = Start-Process -FilePath $uninstExe -ArgumentList '/S' -PassThru
                $exited = $false
                try { $exited = $proc.WaitForExit(30000) } catch { }
                $sw.Stop()
                $exitCode = $null
                if ($exited) { try { $exitCode = $proc.ExitCode } catch { } }
                $report.uninstallerProcess = [ordered]@{ pid = $proc.Id; exited = $exited; exitCode = $exitCode; elapsedMs = [int64]$sw.ElapsedMilliseconds }
                Add-CheckToList $report.checks 'uninstaller_launched' ($proc.Id -gt 0) ("pid=$($proc.Id) launchedExited=$exited exitCode=$exitCode")

                $deadline = (Get-Date).AddSeconds($TimeoutSec)
                $done = $false
                while ((Get-Date) -lt $deadline) {
                    $keyGone = -not (Test-Path -LiteralPath $names.uninstallKey)
                    $mainGone = -not (Test-Path -LiteralPath (Join-Path $InstDir $names.mainBinary))
                    $uninstGone = -not (Test-Path -LiteralPath (Join-Path $InstDir 'uninstall.exe'))
                    if ($keyGone -and $mainGone -and $uninstGone) { $done = $true; break }
                    Start-Sleep -Milliseconds 300
                }
                $report.uninstallSettled = $done

                Add-CheckToList $report.checks 'reg_uninstall_key_removed' (-not (Test-Path -LiteralPath $names.uninstallKey)) $names.uninstallKey
                Add-CheckToList $report.checks 'reg_manufacturer_key_removed' (-not (Test-Path -LiteralPath $names.manufacturerKey)) $names.manufacturerKey
                Add-CheckToList $report.checks 'main_exe_removed' (-not (Test-Path -LiteralPath (Join-Path $InstDir $names.mainBinary))) (Join-Path $InstDir $names.mainBinary)
                Add-CheckToList $report.checks 'uninstall_exe_removed' (-not (Test-Path -LiteralPath (Join-Path $InstDir 'uninstall.exe'))) (Join-Path $InstDir 'uninstall.exe')
                $installDirAbsent = -not (Test-Path -LiteralPath $InstDir)
                $installDirDetail = $InstDir
                if (-not $installDirAbsent -and (Test-Path -LiteralPath $InstDir -PathType Container)) {
                    $left = @(Get-ChildItem -LiteralPath $InstDir -Recurse -Force -ErrorAction SilentlyContinue)
                    if ($left.Count -eq 0) { $installDirAbsent = $true; $installDirDetail = "$InstDir (empty directory remains)" }
                    else { $installDirDetail = "$InstDir leftover=" + (($left | Select-Object -First 8 | ForEach-Object { $_.FullName }) -join ', ') }
                }
                Add-CheckToList $report.checks 'install_dir_removed' $installDirAbsent $installDirDetail

                $scOk = $true
                $scDetail = New-Object 'System.Collections.Generic.List[string]'
                foreach ($expect in (Get-ShortcutExpectations)) {
                    $existsNow = Test-Path -LiteralPath $expect.path
                    if ($existsNow) { $scOk = $false; $scDetail.Add("$($expect.role):$($expect.path) still exists") } else { $scDetail.Add("$($expect.role):absent") }
                }
                Add-CheckToList $report.checks 'shortcuts_removed' $scOk ($scDetail -join '; ')
                $legacyHkcu = Test-Path -LiteralPath $names.legacyUninstallKey
                $legacyHklm = Test-Path -LiteralPath ('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\' + $names.shortcutName)
                Add-CheckToList $report.checks 'legacy_keys_absent' ((-not $legacyHkcu) -and (-not $legacyHklm)) ("legacy_hkcu=$legacyHkcu legacy_hklm=$legacyHklm")
                $runningAfter = @(Get-RunningAppProcesses)
                Add-CheckToList $report.checks 'no_residual_process' ($runningAfter.Count -eq 0) ("count=$($runningAfter.Count)")
                Test-DataUnchanged -Checks $report.checks -BeforeJson $dataBeforeJson
                if ($report.result -ne 'ok') { $report.result = 'failed' }
            }
        }
        'assert' {
            $prevId = $PreviousInstallationId
            if (-not $prevId) { $prevId = '' }
            Test-InstalledState -Checks $report.checks -DataFingerprintBefore $null -PreviousId $prevId -PreviousSnapshot $null
            Test-DataUnchanged -Checks $report.checks -BeforeJson $null
        }
    }
} catch {
    $report.error = $_.Exception.Message
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
}

$failed = @($report.checks | Where-Object { -not $_.passed })
if ($failed.Count -eq 0 -and -not $report.error) { $report.result = 'ok' } else { $report.result = 'failed' }
$report.finishedAt = Get-UatIsoNow
try { Write-JsonFile -Path $ReportPath -Object $report } catch { [Console]::Error.WriteLine("WARN: failed to write report ${ReportPath}: $($_.Exception.Message)") }

Write-Output ("action=$Action result=$($report.result) checks=$($report.checks.Count) failed=$($failed.Count)")
foreach ($check in $failed) { Write-Output ("FAILED: " + $check.name + " - " + $check.detail) }
Write-Output ("report=$ReportPath")
if ($report.result -ne 'ok') { exit 1 }
exit 0
