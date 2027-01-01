param(
  [string]$DestinationRoot = (Join-Path (Split-Path -Parent $PSScriptRoot) "third_party\libmpv")
)

$ErrorActionPreference = "Stop"

# Same pinned archive + MD5 as media_kit_libs_windows_video 1.0.11, but extracted
# by our own script so the probe needs no Flutter plugin symlinks on Windows.
$libmpvUrl = "https://github.com/media-kit/libmpv-win32-video-build/releases/download/2023-09-24/mpv-dev-x86_64-20230924-git-652a1dd.7z"
$libmpvMd5 = "A832EF24B3A6FF97CD2560B5B9D04CD8"
$archiveName = "mpv-dev-x86_64-20230924-git-652a1dd.7z"

$dllPath = Join-Path $DestinationRoot "libmpv-2.dll"
if (Test-Path $dllPath) {
  Write-Output "libmpv already present: $dllPath"
  exit 0
}

New-Item -ItemType Directory -Force -Path $DestinationRoot | Out-Null
$archivePath = Join-Path $DestinationRoot $archiveName

$needsDownload = $true
if (Test-Path $archivePath) {
  $existingHash = (Get-FileHash -Path $archivePath -Algorithm MD5).Hash
  if ($existingHash -eq $libmpvMd5) {
    $needsDownload = $false
  } else {
    Remove-Item -Force $archivePath
  }
}

if ($needsDownload) {
  Write-Output "Downloading pinned libmpv archive: $libmpvUrl"
  $ProgressPreference = "SilentlyContinue"
  Invoke-WebRequest -Uri $libmpvUrl -OutFile $archivePath -UseBasicParsing
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$actualHash = (Get-FileHash -Path $archivePath -Algorithm MD5).Hash
if ($actualHash -ne $libmpvMd5) {
  Write-Error "libmpv archive MD5 mismatch: expected $libmpvMd5 actual $actualHash"
  exit 1
}

tar -xf $archivePath -C $DestinationRoot libmpv-2.dll
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

if (-not (Test-Path $dllPath)) {
  Write-Error "libmpv-2.dll was not extracted to $dllPath"
  exit 1
}
Write-Output "libmpv prepared: $dllPath"
exit 0
