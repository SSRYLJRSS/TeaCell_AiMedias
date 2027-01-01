$ErrorActionPreference = "Stop"

$spikeRoot = Split-Path -Parent $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $spikeRoot "..\..")).Path
$rustManifest = Join-Path $spikeRoot "rust\Cargo.toml"
$rustTargetDir = Join-Path $spikeRoot "rust\target"
$targetTriple = "x86_64-pc-windows-msvc"
$validHeifDir = (Resolve-Path (Join-Path $repoRoot "src-tauri\native\heif\$targetTriple")).Path
$manifestPath = Join-Path $repoRoot "src-tauri\native\heif-manifest.json"
$evidenceDir = Join-Path $spikeRoot "evidence"
New-Item -ItemType Directory -Force -Path $evidenceDir | Out-Null
$logPath = Join-Path $evidenceDir "negative-heif.log"

$tempRoot = Join-Path $env:TEMP ("spike-negative-heif-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

$logLines = New-Object System.Collections.Generic.List[string]
$noExpectedFailure = 0

function Run-NegativeCase {
  param(
    [string]$Name,
    [string]$HeifDir,
    [string]$ManifestFile,
    [string]$ExpectPattern
  )
  $env:HEIF_BINARIES_DIR = $HeifDir
  $env:CARGO_TARGET_DIR = $rustTargetDir
  if ($ManifestFile) {
    $env:HEIF_MANIFEST_PATH = $ManifestFile
  } else {
    Remove-Item Env:HEIF_MANIFEST_PATH -ErrorAction SilentlyContinue
  }

  Write-Output "== Negative case: $Name =="
  $output = (& cargo build --manifest-path $rustManifest --locked --offline --target-dir $rustTargetDir 2>&1 | Out-String)
  $code = $LASTEXITCODE
  $matched = ($output -match $ExpectPattern)
  $expectedFailure = ($code -ne 0) -and $matched

  $logLines.Add("=== $Name ===")
  $logLines.Add("HEIF_BINARIES_DIR=$HeifDir")
  $logLines.Add("HEIF_MANIFEST_PATH=$ManifestFile")
  $logLines.Add("cargo build exit code: $code")
  if ($expectedFailure) {
    $logLines.Add("EXPECTED FAILURE RECORDED: YES (exit nonzero and failure message matched)")
  } else {
    $logLines.Add("EXPECTED FAILURE RECORDED: NO")
  }
  $logLines.Add("--- cargo output (tail) ---")
  $trimmed = ($output -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 } | Select-Object -Last 25)
  foreach ($line in $trimmed) {
    $logLines.Add($line)
  }
  $logLines.Add("")

  Write-Output $output
  Write-Output "Negative case '$Name' exit code: $code; expected failure recorded: $expectedFailure"
  if (-not $expectedFailure) {
    $script:noExpectedFailure += 1
  }
}

try {
  # Case 1: tamper the HEIF cache copy's static library bytes (HEIF_BINARIES_DIR gate).
  $tamperedHeifDir = Join-Path $tempRoot "heif-tampered-lib"
  Copy-Item -Path $validHeifDir -Destination $tamperedHeifDir -Recurse -Force
  $libPath = Join-Path $tamperedHeifDir "lib\heif.lib"
  [System.IO.File]::AppendAllText($libPath, "tampered")
  Run-NegativeCase -Name "tampered HEIF_BINARIES_DIR static library hash" -HeifDir $tamperedHeifDir -ManifestFile "" -ExpectPattern "HEIF native libraries for .* are missing or unverified"

  # Case 2: tamper the manifest's expected heif.lib SHA-256 (HEIF_MANIFEST_PATH gate).
  $manifestJson = Get-Content -Path $manifestPath -Raw | ConvertFrom-Json
  $windowsTarget = $manifestJson.targets.'x86_64-pc-windows-msvc'
  $windowsTarget.staticLibrarySha256s.'heif.lib' = ("0" * 64)
  $tamperedManifestPath = Join-Path $tempRoot "heif-manifest-tampered.json"
  $manifestJson | ConvertTo-Json -Depth 20 | Set-Content -Path $tamperedManifestPath -Encoding UTF8
  Run-NegativeCase -Name "tampered manifest expected heif.lib SHA-256" -HeifDir $validHeifDir -ManifestFile $tamperedManifestPath -ExpectPattern "HEIF native libraries for .* are missing or unverified"
} finally {
  Remove-Item Env:HEIF_MANIFEST_PATH -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force -Path $tempRoot -ErrorAction SilentlyContinue
}

$logLines | Set-Content -Path $logPath -Encoding UTF8
Write-Output "Negative HEIF gate evidence written to $logPath"

if ($noExpectedFailure -ne 0) {
  Write-Error "$noExpectedFailure negative case(s) did not fail as expected."
  exit 1
}
Write-Output "Both negative HEIF cases failed as expected."
exit 0
