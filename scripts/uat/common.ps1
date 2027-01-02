# Shared helpers for scripts/uat/*.ps1.
# Targets Windows PowerShell 5.1 and PowerShell 7+ on Windows.
# Files in this folder are intentionally ASCII-only: Windows PowerShell 5.1 reads
# BOM-less scripts as ANSI, so non-ASCII literals are built from code points via U.

Set-StrictMode -Off

function U {
    param([Parameter(ValueFromRemainingArguments=$true)][int[]]$Codes)
    $chars = @()
    foreach ($c in $Codes) { $chars += [char]$c }
    return (-join $chars)
}

function Assert-WindowsPlatform {
    if ($env:OS -ne 'Windows_NT') {
        [Console]::Error.WriteLine('These UAT scripts require Windows (Windows PowerShell 5.1 or PowerShell 7+).')
        exit 2
    }
}

function Get-UatTimestamp {
    return (Get-Date -Format 'yyyyMMdd-HHmmss')
}

function Get-UatIsoNow {
    return (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
}

function New-Utf8NoBom {
    return (New-Object System.Text.UTF8Encoding($false))
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Text
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    [System.IO.File]::WriteAllText($Path, $Text, (New-Utf8NoBom))
}

function Write-JsonFile {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)]$Object
    )
    $json = $Object | ConvertTo-Json -Depth 14
    Write-Utf8File -Path $Path -Text ($json + "`n")
}

function Get-RepoRoot {
    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    return (Resolve-Path -LiteralPath $root).Path
}

function Get-DefaultDataDir {
    return (Join-Path $env:APPDATA 'bagertea_ai_media_v2')
}

function Get-DefaultInstDir {
    return (Join-Path $env:LOCALAPPDATA 'TeaCell AI Media Manager')
}

function Get-UatNames {
    return [ordered]@{
        productName   = 'TeaCell AI Media Manager'
        shortcutName  = (U 0x8336 0x9986)
        mainBinary    = 'teacell_ai_media_manager.exe'
        mainProcess   = 'teacell_ai_media_manager'
        uninstallKey  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TeaCell AI Media Manager'
        legacyUninstallKey = ('HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\' + (U 0x8336 0x9986))
        manufacturerKey = 'HKCU:\Software\TeaCell\TeaCell AI Media Manager'
        legacyManufacturerKey = ('HKCU:\Software\TeaCell\' + (U 0x8336 0x9986))
    }
}

function Get-FileSha256 {
    param([Parameter(Mandatory=$true)][string]$Path)
    return ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant())
}

function Get-TreeManifest {
    param(
        [Parameter(Mandatory=$true)][string]$Root,
        [switch]$Hash
    )
    $items = New-Object 'System.Collections.Generic.List[object]'
    if (-not (Test-Path -LiteralPath $Root)) { return $items }
    $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')
    $files = Get-ChildItem -LiteralPath $Root -Recurse -Force -File -ErrorAction Stop | Sort-Object FullName
    foreach ($file in $files) {
        $rel = $file.FullName.Substring($rootFull.Length).TrimStart('\').Replace('\', '/')
        $entry = [ordered]@{
            path         = $rel
            bytes        = [int64]$file.Length
            lastWriteUtc = $file.LastWriteTimeUtc.ToString('o')
        }
        if ($Hash) { $entry.sha256 = Get-FileSha256 -Path $file.FullName }
        $items.Add($entry)
    }
    return $items
}

function Get-TreeTotals {
    param([Parameter(Mandatory=$true)][string]$Root)
    $count = 0
    $bytes = [int64]0
    if (Test-Path -LiteralPath $Root) {
        $files = Get-ChildItem -LiteralPath $Root -Recurse -Force -File -ErrorAction SilentlyContinue
        foreach ($file in $files) { $count += 1; $bytes += $file.Length }
    }
    return [ordered]@{ exists = (Test-Path -LiteralPath $Root); fileCount = $count; totalBytes = $bytes }
}

function Get-DirectoryFingerprint {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        return [ordered]@{ exists = $false; fileCount = 0; totalBytes = [int64]0; maxLastWriteUtc = $null }
    }
    $files = Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue
    $count = 0
    $total = [int64]0
    $max = $null
    foreach ($file in $files) {
        $count += 1
        $total += $file.Length
        if ($null -eq $max -or $file.LastWriteTimeUtc -gt $max) { $max = $file.LastWriteTimeUtc }
    }
    $maxText = $null
    if ($null -ne $max) { $maxText = $max.ToString('o') }
    return [ordered]@{ exists = $true; fileCount = $count; totalBytes = $total; maxLastWriteUtc = $maxText }
}

function Get-RunningAppProcesses {
    $names = @(
        'teacell_ai_media_manager',
        'TeaCell AI Media Manager',
        'TeaCell_AI_Media_Manager',
        (U 0x8336 0x9986)
    )
    $result = New-Object 'System.Collections.Generic.List[object]'
    foreach ($name in $names) {
        $found = @(Get-Process -Name $name -ErrorAction SilentlyContinue)
        foreach ($proc in $found) {
            $path = $null
            try { $path = $proc.Path } catch { }
            $result.Add([ordered]@{ name = $proc.ProcessName; id = $proc.Id; path = $path })
        }
    }
    return $result
}

function Get-ShortcutInfo {
    param([Parameter(Mandatory=$true)][string]$Path)
    $exists = Test-Path -LiteralPath $Path
    if (-not $exists) {
        return [ordered]@{ path = $Path; exists = $false; targetPath = $null; arguments = $null; workingDirectory = $null; iconLocation = $null }
    }
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($Path)
    return [ordered]@{
        path             = $Path
        exists           = $true
        targetPath       = $shortcut.TargetPath
        arguments        = $shortcut.Arguments
        workingDirectory = $shortcut.WorkingDirectory
        iconLocation     = $shortcut.IconLocation
    }
}

function Set-ShortcutFromInfo {
    param($Info)
    if ($null -eq $Info) { return }
    if (-not $Info.exists) {
        if ($Info.path -and (Test-Path -LiteralPath $Info.path)) { Remove-Item -LiteralPath $Info.path -Force }
        return
    }
    $parent = Split-Path -Parent $Info.path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($Info.path)
    $shortcut.TargetPath = [string]$Info.targetPath
    if ($Info.arguments) { $shortcut.Arguments = [string]$Info.arguments }
    if ($Info.workingDirectory) { $shortcut.WorkingDirectory = [string]$Info.workingDirectory }
    if ($Info.iconLocation) { $shortcut.IconLocation = [string]$Info.iconLocation }
    $shortcut.Save()
}

function Get-RegistryEntries {
    param([Parameter(Mandatory=$true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) {
        return [ordered]@{ path = $Path; exists = $false; entries = @() }
    }
    $key = Get-Item -LiteralPath $Path
    $values = New-Object 'System.Collections.Generic.List[object]'
    foreach ($name in $key.GetValueNames()) {
        $kind = [string]$key.GetValueKind($name)
        $raw = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $encoding = 'text'
        $value = $raw
        if ($raw -is [byte[]]) {
            $encoding = 'base64'
            $value = [Convert]::ToBase64String($raw)
        } elseif ($raw -is [array]) {
            $value = @($raw | ForEach-Object { [string]$_ })
        } else {
            $value = [string]$raw
        }
        $values.Add([ordered]@{ name = $name; kind = $kind; encoding = $encoding; value = $value })
    }
    return [ordered]@{ path = $Path; exists = $true; entries = $values.ToArray() }
}

function Restore-RegistryEntries {
    param($Snapshot)
    if ($null -eq $Snapshot) { return }
    if (-not $Snapshot.exists) {
        if (Test-Path -LiteralPath $Snapshot.path) { Remove-Item -LiteralPath $Snapshot.path -Recurse -Force }
        return
    }
    if (-not (Test-Path -LiteralPath $Snapshot.path)) { New-Item -Path $Snapshot.path -Force | Out-Null }
    $key = $null
    if ($Snapshot.path -match '^(HKCU|HKEY_CURRENT_USER):\\(.*)$') {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($Matches[2])
    } elseif ($Snapshot.path -match '^(HKLM|HKEY_LOCAL_MACHINE):\\(.*)$') {
        $key = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($Matches[2])
    } else {
        throw "Unsupported registry path for restore: $($Snapshot.path)"
    }
    if ($null -eq $key) { throw "Could not open writable registry key: $($Snapshot.path)" }
    $wanted = @{}
    foreach ($entry in $Snapshot.entries) { $wanted[[string]$entry.name] = $true }
    try {
        foreach ($existing in @($key.GetValueNames())) {
            if (-not $wanted.ContainsKey([string]$existing)) { $key.DeleteValue($existing, $false) }
        }
        foreach ($entry in $Snapshot.entries) {
            $raw = $entry.value
            switch ([string]$entry.kind) {
                'Binary'      { $raw = [Convert]::FromBase64String([string]$entry.value) }
                'DWord'       { $raw = [int][int64]$entry.value }
                'QWord'       { $raw = [int64]$entry.value }
                'MultiString' { $raw = [string[]]@($entry.value | ForEach-Object { [string]$_ }) }
                default       { $raw = [string]$entry.value }
            }
            $kind = [Enum]::Parse([Microsoft.Win32.RegistryValueKind], [string]$entry.kind)
            $key.SetValue([string]$entry.name, $raw, $kind)
        }
    } finally {
        $key.Close()
    }
}

function Save-ScreenCapture {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [int]$X = 0,
        [int]$Y = 0,
        [int]$Width = 0,
        [int]$Height = 0
    )
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    if ($Width -le 0 -or $Height -le 0) {
        $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $X = $bounds.X
        $Y = $bounds.Y
        $Width = $bounds.Width
        $Height = $bounds.Height
    }
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $bitmap = New-Object System.Drawing.Bitmap($Width, $Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.CopyFromScreen($X, $Y, 0, 0, (New-Object System.Drawing.Size($Width, $Height)))
    } finally {
        $graphics.Dispose()
    }
    try {
        $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $bitmap.Dispose()
    }
    return $Path
}
