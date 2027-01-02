# Backup / restore / verify for TeaCell UAT (W4-C Phase 2 driver).
# Backs up %APPDATA%\bagertea_ai_media_v2 (including WAL/shm and subfolders),
# the currently installed 1.0.2 install directory, its uninstall/manufacturer
# registry keys, desktop + Start Menu shortcuts, and (when found) the installer.
# Restore verifies integrity first, then restores the data directory and
# (with -RestoreInstall) the old installation without leaving a second uninstall
# entry behind. Windows PowerShell 5.1 / PowerShell 7+ compatible; ASCII-only.
#
# Usage:
#   pwsh scripts/uat/backup-restore.ps1 -Mode backup
#   pwsh scripts/uat/backup-restore.ps1 -Mode verify [-BackupPath <dir>]
#   pwsh scripts/uat/backup-restore.ps1 -Mode restore [-BackupPath <dir>] [-RestoreInstall]

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('backup','restore','verify')][string]$Mode,
    [string]$BackupRoot = '',
    [string]$BackupPath = '',
    [string]$DataDir = '',
    [string]$InstDir = '',
    [string]$InstallerCandidatePath = '',
    [string]$RepoRoot = '',
    [string]$Name = '',
    [int]$TimeoutSec = 240,
    [string]$ReportPath = '',
    [switch]$RestoreInstall,
    [switch]$SkipHash
)

. (Join-Path $PSScriptRoot 'common.ps1')
Assert-WindowsPlatform

$ErrorActionPreference = 'Stop'
$names = Get-UatNames
$timestamp = Get-UatTimestamp
if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
if (-not $DataDir) { $DataDir = Get-DefaultDataDir }
if (-not $InstDir) { $InstDir = Get-DefaultInstDir }
if (-not $BackupRoot) { $BackupRoot = Join-Path $RepoRoot 'build-cache\uat\backups' }
if (-not $ReportPath) { $ReportPath = Join-Path $RepoRoot ("build-cache\uat\evidence\backup-restore-{0}-{1}.json" -f $Mode, $timestamp) }

$report = [ordered]@{
    script     = 'scripts/uat/backup-restore.ps1'
    mode       = $Mode
    startedAt  = Get-UatIsoNow
    dbCheck    = 'not_applicable'
    checks     = New-Object 'System.Collections.Generic.List[object]'
    error      = $null
    result     = 'failed'
}

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $report.checks.Add([ordered]@{ name = $Name; passed = $Passed; detail = $Detail })
}

function Copy-TreeContents {
    param([string]$Source, [string]$Destination)
    if (-not (Test-Path -LiteralPath $Destination)) { New-Item -ItemType Directory -Path $Destination -Force | Out-Null }
    if (-not (Test-Path -LiteralPath $Source)) { return }
    foreach ($item in @(Get-ChildItem -LiteralPath $Source -Force)) {
        Copy-Item -LiteralPath $item.FullName -Destination $Destination -Recurse -Force
    }
}

function Move-DirectoryAside {
    param([string]$Source, [string]$Destination)
    if (-not (Test-Path -LiteralPath $Source)) { return $false }
    $destParent = Split-Path -Parent $Destination
    if ($destParent -and -not (Test-Path -LiteralPath $destParent)) { New-Item -ItemType Directory -Path $destParent -Force | Out-Null }
    $srcRoot = [System.IO.Path]::GetPathRoot((Resolve-Path -LiteralPath $Source).Path)
    $dstRoot = [System.IO.Path]::GetPathRoot((Join-Path $destParent 'probe'))
    if ($srcRoot -ieq $dstRoot) {
        Move-Item -LiteralPath $Source -Destination $Destination -Force
    } else {
        Copy-TreeContents -Source $Source -Destination $Destination
        Remove-Item -LiteralPath $Source -Recurse -Force
    }
    return $true
}

function Read-JsonFile {
    param([string]$Path)
    return ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
}

function Get-LatestBackupDir {
    if (-not (Test-Path -LiteralPath $BackupRoot)) { return $null }
    $dirs = @(Get-ChildItem -LiteralPath $BackupRoot -Directory -Filter 'backup-*' | Sort-Object Name -Descending)
    foreach ($dir in $dirs) {
        if (Test-Path -LiteralPath (Join-Path $dir.FullName 'backup-manifest.json')) { return $dir.FullName }
    }
    return $null
}

function Resolve-BackupDir {
    if ($BackupPath) {
        if (-not (Test-Path -LiteralPath $BackupPath)) { throw "BackupPath not found: $BackupPath" }
        return (Resolve-Path -LiteralPath $BackupPath).Path
    }
    $latest = Get-LatestBackupDir
    if (-not $latest) { throw "No backup found under $BackupRoot (expected backup-* with backup-manifest.json)." }
    return $latest
}

function Find-InstallerCandidates {
    $candidates = New-Object 'System.Collections.Generic.List[string]'
    if ($InstallerCandidatePath -and (Test-Path -LiteralPath $InstallerCandidatePath -PathType Leaf)) {
        $candidates.Add((Resolve-Path -LiteralPath $InstallerCandidatePath).Path)
    }
    $downloads = Join-Path $env:USERPROFILE 'Downloads'
    if (Test-Path -LiteralPath $downloads) {
        $found = @(Get-ChildItem -LiteralPath $downloads -File -Filter '*.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match 'TeaCell|bagertea|' + [regex]::Escape($names.shortcutName) })
        foreach ($file in ($found | Sort-Object LastWriteTimeUtc -Descending)) { $candidates.Add($file.FullName) }
    }
    $nsisDir = Join-Path $RepoRoot 'build-cache\target\x86_64-pc-windows-msvc\release\bundle\nsis'
    if (Test-Path -LiteralPath $nsisDir) {
        foreach ($file in @(Get-ChildItem -LiteralPath $nsisDir -File -Filter '*.exe' -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)) {
            $candidates.Add($file.FullName)
        }
    }
    # De-duplicate preserving order.
    $unique = New-Object 'System.Collections.Generic.List[string]'
    foreach ($c in $candidates) {
        if (-not ($unique -contains $c)) { $unique.Add($c) }
    }
    return $unique
}

function Test-BackupIntegrity {
    param([string]$Dir, [switch]$NoHash)
    $manifestPath = Join-Path $Dir 'backup-manifest.json'
    $checks = New-Object 'System.Collections.Generic.List[object]'
    $mismatches = New-Object 'System.Collections.Generic.List[object]'
    $checked = 0
    if (-not (Test-Path -LiteralPath $manifestPath)) {
        $checks.Add([ordered]@{ name = 'manifest_exists'; passed = $false; detail = $manifestPath })
        return [ordered]@{ ok = $false; manifest = $null; checks = $checks; mismatches = $mismatches; checkedFiles = 0 }
    }
    $checks.Add([ordered]@{ name = 'manifest_exists'; passed = $true; detail = $manifestPath })
    try {
        $manifest = Read-JsonFile -Path $manifestPath
    } catch {
        $checks.Add([ordered]@{ name = 'manifest_parse'; passed = $false; detail = $_.Exception.Message })
        return [ordered]@{ ok = $false; manifest = $null; checks = $checks; mismatches = $mismatches; checkedFiles = 0 }
    }
    $checks.Add([ordered]@{ name = 'manifest_parse'; passed = $true; detail = "schemaVersion=$($manifest.schemaVersion)" })
    $sets = @(
        @{ key = 'data'; root = (Join-Path $Dir 'data'); files = @($manifest.data.files) },
        @{ key = 'install'; root = (Join-Path $Dir 'install'); files = @($manifest.install.files) }
    )
    foreach ($set in $sets) {
        foreach ($entry in $set.files) {
            $checked += 1
            $rel = [string]$entry.path
            $path = Join-Path $set.root ($rel.Replace('/', '\'))
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                $mismatches.Add([ordered]@{ set = $set.key; path = $rel; reason = 'missing' })
                continue
            }
            $actualBytes = (Get-Item -LiteralPath $path).Length
            if ([int64]$actualBytes -ne [int64]$entry.bytes) {
                $mismatches.Add([ordered]@{ set = $set.key; path = $rel; reason = "bytes_mismatch expected=$($entry.bytes) actual=$actualBytes" })
                continue
            }
            if (-not $NoHash -and $entry.sha256) {
                $actualSha = Get-FileSha256 -Path $path
                if ($actualSha -ne [string]$entry.sha256) {
                    $mismatches.Add([ordered]@{ set = $set.key; path = $rel; reason = "sha256_mismatch expected=$($entry.sha256) actual=$actualSha" })
                }
            }
        }
    }
    if ($manifest.installer -and $manifest.installer.found -and $manifest.installer.backupPath) {
        $instPath = Join-Path $Dir ([string]$manifest.installer.backupPath).Replace('/', '\')
        $checked += 1
        if (-not (Test-Path -LiteralPath $instPath -PathType Leaf)) {
            $mismatches.Add([ordered]@{ set = 'installer'; path = [string]$manifest.installer.backupPath; reason = 'missing' })
        } else {
            $actualBytes = (Get-Item -LiteralPath $instPath).Length
            if ([int64]$actualBytes -ne [int64]$manifest.installer.bytes) {
                $mismatches.Add([ordered]@{ set = 'installer'; path = [string]$manifest.installer.backupPath; reason = "bytes_mismatch expected=$($manifest.installer.bytes) actual=$actualBytes" })
            } elseif (-not $NoHash -and $manifest.installer.sha256) {
                $actualSha = Get-FileSha256 -Path $instPath
                if ($actualSha -ne [string]$manifest.installer.sha256) {
                    $mismatches.Add([ordered]@{ set = 'installer'; path = [string]$manifest.installer.backupPath; reason = "sha256_mismatch expected=$($manifest.installer.sha256) actual=$actualSha" })
                }
            }
        }
    }
    $ok = ($mismatches.Count -eq 0)
    $checks.Add([ordered]@{ name = 'files_integrity'; passed = $ok; detail = "checked=$checked mismatches=$($mismatches.Count)" })
    return [ordered]@{ ok = $ok; manifest = $manifest; checks = $checks; mismatches = $mismatches; checkedFiles = $checked }
}

function Invoke-Backup {
    $dataPresent = Test-Path -LiteralPath $DataDir
    $instPresent = Test-Path -LiteralPath $InstDir
    $processes = @(Get-RunningAppProcesses)
    if ($processes.Count -gt 0) {
        throw ('Close the app before backup. Running processes: ' + (($processes | ForEach-Object { "$($_.name)($($_.id))" }) -join ', '))
    }
    $backupName = $Name
    if (-not $backupName) { $backupName = "backup-$timestamp" }
    $backupDir = Join-Path $BackupRoot $backupName
    if (Test-Path -LiteralPath $backupDir) { throw "Backup directory already exists: $backupDir" }
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    $report.backupDir = $backupDir

    # 1. Data directory (WAL/shm + subfolders included by Copy-TreeContents -Force).
    $dataCopy = Join-Path $backupDir 'data'
    if ($dataPresent) {
        Copy-TreeContents -Source $DataDir -Destination $dataCopy
    } else {
        $report.dbCheck = 'data_dir_absent_at_backup'
    }
    $dataFiles = @(Get-TreeManifest -Root $dataCopy -Hash:(-not $SkipHash))
    $dataTotals = Get-TreeTotals -Root $dataCopy
    Add-Check 'data_dir_backed_up' ($true) ("present=$dataPresent files=$($dataFiles.Count) bytes=$($dataTotals.totalBytes)")

    # 2. Install directory + registry + shortcuts.
    $installCopy = Join-Path $backupDir 'install'
    $installFiles = @()
    $installTotals = [ordered]@{ exists = $false; fileCount = 0; totalBytes = 0 }
    if ($instPresent) {
        Copy-TreeContents -Source $InstDir -Destination $installCopy
        $installFiles = @(Get-TreeManifest -Root $installCopy -Hash:(-not $SkipHash))
        $installTotals = Get-TreeTotals -Root $installCopy
    }
    $installationIdPath = Join-Path $InstDir 'installation-id.txt'
    $installationId = $null
    if (Test-Path -LiteralPath $installationIdPath -PathType Leaf) {
        $installationId = ([System.IO.File]::ReadAllText($installationIdPath)).Trim()
    }
    $registry = @(
        (Get-RegistryEntries -Path $names.uninstallKey),
        (Get-RegistryEntries -Path $names.manufacturerKey),
        (Get-RegistryEntries -Path $names.legacyUninstallKey),
        (Get-RegistryEntries -Path $names.legacyManufacturerKey),
        (Get-RegistryEntries -Path ('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\' + $names.shortcutName)),
        (Get-RegistryEntries -Path ('HKLM:\Software\TeaCell\' + $names.shortcutName))
    )
    $shortcutTargets = @(
        [ordered]@{ role = 'desktop_tea'; path = (Join-Path ([Environment]::GetFolderPath('Desktop')) ($names.shortcutName + '.lnk')) },
        [ordered]@{ role = 'startmenu_tea'; path = (Join-Path ([Environment]::GetFolderPath('Programs')) ($names.shortcutName + '.lnk')) },
        [ordered]@{ role = 'desktop_product'; path = (Join-Path ([Environment]::GetFolderPath('Desktop')) ($names.productName + '.lnk')) },
        [ordered]@{ role = 'startmenu_product'; path = (Join-Path ([Environment]::GetFolderPath('Programs')) ($names.productName + '.lnk')) }
    )
    $shortcuts = @()
    foreach ($item in $shortcutTargets) {
        $info = Get-ShortcutInfo -Path $item.path
        $info['role'] = $item.role
        $shortcuts += $info
    }
    Add-Check 'install_dir_backed_up' ($true) ("present=$instPresent files=$($installFiles.Count) bytes=$($installTotals.totalBytes) installationId=$installationId")

    # 3. Installer package (best effort; old Tauri 1.0.2 installer may live in Downloads).
    $candidates = @(Find-InstallerCandidates)
    $installer = [ordered]@{ found = $false; selectedPath = $null; originalPath = $null; fileName = $null; backupPath = $null; bytes = 0; sha256 = $null; candidates = $candidates }
    if ($candidates.Count -gt 0) {
        $selected = $candidates[0]
        $v102 = @($candidates | Where-Object { $_ -match '1\.0\.2' })
        if ($v102.Count -gt 0) { $selected = $v102[0] }
        $installerDir = Join-Path $backupDir 'installer'
        New-Item -ItemType Directory -Path $installerDir -Force | Out-Null
        $fileName = Split-Path -Leaf $selected
        $dest = Join-Path $installerDir $fileName
        Copy-Item -LiteralPath $selected -Destination $dest -Force
        $installer.found = $true
        $installer.selectedPath = $selected
        $installer.originalPath = $selected
        $installer.fileName = $fileName
        $installer.backupPath = "installer/$fileName"
        $installer.bytes = [int64](Get-Item -LiteralPath $dest).Length
        $installer.sha256 = Get-FileSha256 -Path $dest
    }
    Add-Check 'installer_backup_optional' ($true) ("found=$($installer.found) path=$($installer.originalPath)")

    $manifest = [ordered]@{
        schemaVersion = 1
        createdAt     = Get-UatIsoNow
        computer      = $env:COMPUTERNAME
        user          = $env:USERNAME
        os            = [System.Environment]::OSVersion.VersionString
        psVersion     = $PSVersionTable.PSVersion.ToString()
        paths         = [ordered]@{ repoRoot = $RepoRoot; dataDir = $DataDir; instDir = $InstDir; backupDir = $backupDir; backupRoot = $BackupRoot }
        processes     = @()
        data          = [ordered]@{ present = $dataPresent; files = $dataFiles }
        install       = [ordered]@{ present = $instPresent; installationId = $installationId; files = $installFiles; registry = $registry; shortcuts = $shortcuts }
        installer     = $installer
        skipHash      = [bool]$SkipHash
    }
    Write-JsonFile -Path (Join-Path $backupDir 'backup-manifest.json') -Object $manifest
    Add-Check 'manifest_written' ($true) (Join-Path $backupDir 'backup-manifest.json')
    $report.manifest = [ordered]@{
        dataPresent = $dataPresent; dataFiles = $dataFiles.Count; dataBytes = $dataTotals.totalBytes
        installPresent = $instPresent; installFiles = $installFiles.Count
        installationId = $installationId
        installerFound = $installer.found; installerPath = $installer.originalPath
        installerSha256 = $installer.sha256
        registryKeys = @($registry | ForEach-Object { [ordered]@{ path = $_.path; exists = $_.exists; valueCount = $_.entries.Count } })
        shortcuts = @($shortcuts | ForEach-Object { [ordered]@{ role = $_.role; exists = $_.exists; targetPath = $_.targetPath } })
    }
    $report.result = 'ok'
}

function Invoke-Restore {
    param([string]$Dir, $Manifest)
    $processes = @(Get-RunningAppProcesses)
    if ($processes.Count -gt 0) {
        throw ('Close the app before restore. Running processes: ' + (($processes | ForEach-Object { "$($_.name)($($_.id))" }) -join ', '))
    }
    $report.backupDir = $Dir
    $preRoot = Join-Path $BackupRoot ("pre-restore-$timestamp")
    New-Item -ItemType Directory -Path $preRoot -Force | Out-Null

    # 1. Restore data directory exactly as backed up.
    $dataBackup = Join-Path $Dir 'data'
    $dataWasPresent = [bool]$Manifest.data.present
    if (Test-Path -LiteralPath $DataDir) {
        $moved = Move-DirectoryAside -Source $DataDir -Destination (Join-Path $preRoot 'data')
        Add-Check 'current_data_moved_aside' ($moved) (Join-Path $preRoot 'data')
    }
    if ($dataWasPresent) {
        Copy-TreeContents -Source $dataBackup -Destination $DataDir
        $restoredFiles = @(Get-TreeManifest -Root $DataDir -Hash:(-not $SkipHash))
        $expected = @($Manifest.data.files)
        $ok = ($restoredFiles.Count -eq $expected.Count)
        $detail = "expected=$($expected.Count) restored=$($restoredFiles.Count)"
        if ($ok -and -not $SkipHash) {
            $byPath = @{}
            foreach ($e in $expected) { $byPath[[string]$e.path] = [string]$e.sha256 }
            foreach ($r in $restoredFiles) {
                if ($byPath[[string]$r.path] -ne [string]$r.sha256) { $ok = $false; $detail = "sha mismatch at $($r.path)"; break }
            }
        } elseif ($ok) {
            $byPath = @{}
            foreach ($e in $expected) { $byPath[[string]$e.path] = [int64]$e.bytes }
            foreach ($r in $restoredFiles) {
                if ($byPath[[string]$r.path] -ne [int64]$r.bytes) { $ok = $false; $detail = "bytes mismatch at $($r.path)"; break }
            }
        }
        Add-Check 'data_restored_and_verified' $ok $detail
    } else {
        Add-Check 'data_absent_restored' (-not (Test-Path -LiteralPath $DataDir)) ("dataDirAbsentAfterRestore=$(-not (Test-Path -LiteralPath $DataDir))")
    }

    # 2. Optionally restore the old installation (files, registry, shortcuts).
    if ($RestoreInstall) {
        $existingKeys = @($names.uninstallKey, $names.legacyUninstallKey)
        foreach ($keyPath in $existingKeys) {
            if (-not (Test-Path -LiteralPath $keyPath)) { continue }
            $props = Get-ItemProperty -LiteralPath $keyPath -ErrorAction SilentlyContinue
            $uninst = $null
            if ($props) {
                if ($props.QuietUninstallString) {
                    $m = [regex]::Match([string]$props.QuietUninstallString, '^"([^"]+)"')
                    if ($m.Success) { $uninst = $m.Groups[1].Value } else { $uninst = ([string]$props.QuietUninstallString).Trim() }
                }
                if (-not $uninst -and $props.InstallLocation) {
                    $loc = ([string]$props.InstallLocation).Trim().Trim('"')
                    $candidate = Join-Path $loc 'uninstall.exe'
                    if (Test-Path -LiteralPath $candidate) { $uninst = $candidate }
                }
            }
            if (-not $uninst -and (Test-Path -LiteralPath (Join-Path $InstDir 'uninstall.exe'))) { $uninst = Join-Path $InstDir 'uninstall.exe' }
            if (-not $uninst -or -not (Test-Path -LiteralPath $uninst)) {
                Add-Check 'current_uninstaller_found' $false "key=$keyPath uninstaller=$uninst"
                throw "Cannot uninstall current app: uninstaller not found for $keyPath"
            }
            $proc = Start-Process -FilePath $uninst -ArgumentList '/S' -PassThru
            $deadline = (Get-Date).AddSeconds($TimeoutSec)
            while ((Test-Path -LiteralPath $keyPath) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 300 }
            $gone = -not (Test-Path -LiteralPath $keyPath)
            Add-Check 'current_uninstalled_before_restore' $gone "key=$keyPath remaining=$($keyPath | Test-Path)"
            if (-not $gone) { throw "Current app uninstall did not finish within $TimeoutSec seconds: $keyPath" }
            Start-Sleep -Milliseconds 500
        }

        if ([bool]$Manifest.install.present) {
            if (Test-Path -LiteralPath $InstDir) {
                Remove-Item -LiteralPath $InstDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            Copy-TreeContents -Source (Join-Path $Dir 'install') -Destination $InstDir
            foreach ($snapshot in @($Manifest.install.registry)) {
                Restore-RegistryEntries -Snapshot $snapshot
            }
            foreach ($sc in @($Manifest.install.shortcuts)) {
                Set-ShortcutFromInfo -Info $sc
            }
            $exeOk = Test-Path -LiteralPath (Join-Path $InstDir $names.mainBinary) -PathType Leaf
            Add-Check 'install_files_restored' $exeOk (Join-Path $InstDir $names.mainBinary)
            $restoredId = $null
            $idPath = Join-Path $InstDir 'installation-id.txt'
            if (Test-Path -LiteralPath $idPath -PathType Leaf) { $restoredId = ([System.IO.File]::ReadAllText($idPath)).Trim() }
            $expectedId = [string]$Manifest.install.installationId
            $idOk = ($restoredId -eq $expectedId)
            Add-Check 'installation_id_restored' $idOk "expected=$expectedId actual=$restoredId"
            $regOk = $true
            $regDetail = 'ok'
            foreach ($snapshot in @($Manifest.install.registry)) {
                $now = Get-RegistryEntries -Path $snapshot.path
                if ([bool]$now.exists -ne [bool]$snapshot.exists) { $regOk = $false; $regDetail = "exists mismatch $($snapshot.path)"; break }
                if ([bool]$snapshot.exists) {
                    $expectedMap = @{}
                    foreach ($v in @($snapshot.entries)) { $expectedMap[[string]$v.name] = [string]$v.value }
                    $actualMap = @{}
                    foreach ($v in @($now.entries)) { $actualMap[[string]$v.name] = [string]$v.value }
                    foreach ($k in $expectedMap.Keys) {
                        if (-not $actualMap.ContainsKey($k) -or $actualMap[$k] -ne $expectedMap[$k]) { $regOk = $false; $regDetail = "value mismatch $($snapshot.path)::$k"; break }
                    }
                    if (-not $regOk) { break }
                }
            }
            Add-Check 'registry_restored' $regOk $regDetail
            $scOk = $true
            $scDetail = 'ok'
            foreach ($sc in @($Manifest.install.shortcuts)) {
                $nowSc = Get-ShortcutInfo -Path $sc.path
                if ([bool]$nowSc.exists -ne [bool]$sc.exists) { $scOk = $false; $scDetail = "exists mismatch $($sc.role)"; break }
                if ([bool]$sc.exists -and $nowSc.targetPath -ne $sc.targetPath) { $scOk = $false; $scDetail = "target mismatch $($sc.role): $($nowSc.targetPath)"; break }
            }
            Add-Check 'shortcuts_restored' $scOk $scDetail
        } else {
            Add-Check 'install_absent_at_backup' $true 'no install directory was present when backup ran; skipped install restore'
        }
    } else {
        Add-Check 'install_restore_skipped' $true 'pass -RestoreInstall to also restore the old installation'
    }

    $report.preRestoreDir = $preRoot
    $report.result = 'ok'
}

try {
    $report.environment = [ordered]@{
        computer  = $env:COMPUTERNAME
        user      = $env:USERNAME
        os        = [System.Environment]::OSVersion.VersionString
        psVersion = $PSVersionTable.PSVersion.ToString()
    }
    $report.paths = [ordered]@{ repoRoot = $RepoRoot; dataDir = $DataDir; instDir = $InstDir; backupRoot = $BackupRoot }
    switch ($Mode) {
        'backup' {
            Invoke-Backup
        }
        'verify' {
            $dir = Resolve-BackupDir
            $report.backupDir = $dir
            $verify = Test-BackupIntegrity -Dir $dir -NoHash:$SkipHash
            foreach ($c in $verify.checks) { Add-Check $c.name ([bool]$c.passed) ([string]$c.detail) }
            $report.verify = [ordered]@{ ok = $verify.ok; checkedFiles = $verify.checkedFiles; mismatches = $verify.mismatches }
            if (-not $verify.ok) { throw ("Backup integrity check failed: " + (($verify.mismatches | ForEach-Object { "$($_.set)/$($_.path): $($_.reason)" }) -join '; ')) }
            $report.result = 'ok'
        }
        'restore' {
            $dir = Resolve-BackupDir
            $report.backupDir = $dir
            $verify = Test-BackupIntegrity -Dir $dir -NoHash:$SkipHash
            foreach ($c in $verify.checks) { Add-Check ("pre_" + $c.name) ([bool]$c.passed) ([string]$c.detail) }
            $report.verify = [ordered]@{ ok = $verify.ok; checkedFiles = $verify.checkedFiles; mismatches = $verify.mismatches }
            if (-not $verify.ok) { throw ("Refusing to restore: backup integrity check failed: " + (($verify.mismatches | ForEach-Object { "$($_.set)/$($_.path): $($_.reason)" }) -join '; ')) }
            Invoke-Restore -Dir $dir -Manifest $verify.manifest
        }
    }
} catch {
    $report.error = $_.Exception.Message
    $report['errorStack'] = $_.ScriptStackTrace
    $report.result = 'failed'
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
}

$failed = @($report.checks | Where-Object { -not $_.passed })
if ($failed.Count -gt 0) { $report.result = 'failed' }
$report.finishedAt = Get-UatIsoNow
try { Write-JsonFile -Path $ReportPath -Object $report } catch { [Console]::Error.WriteLine("WARN: failed to write report ${ReportPath}: $($_.Exception.Message)") }

Write-Output ("mode=$Mode result=$($report.result) checks=$($report.checks.Count) failed=$($failed.Count)")
if ($report.backupDir) { Write-Output ("backupDir=$($report.backupDir)") }
if ($report.preRestoreDir) { Write-Output ("preRestoreDir=$($report.preRestoreDir)") }
Write-Output ("report=$ReportPath")
if ($report.result -ne 'ok') { exit 1 }
exit 0
