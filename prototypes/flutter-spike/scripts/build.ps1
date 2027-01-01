$ErrorActionPreference = "Stop"

$spikeRoot = Split-Path -Parent $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $spikeRoot "..\..")).Path
$rustManifest = Join-Path $spikeRoot "rust\Cargo.toml"
$rustTargetDir = Join-Path $spikeRoot "rust\target"
$targetTriple = "x86_64-pc-windows-msvc"
$heifDir = Join-Path $repoRoot "crates\teacell-core\native\heif\$targetTriple"
$legacyHeifDir = Join-Path $repoRoot "src-tauri\native\heif\$targetTriple"
$heifManifest = Join-Path $repoRoot "crates\teacell-core\native\heif-manifest.json"
if (-not (Test-Path $heifManifest)) {
  $heifManifest = Join-Path $repoRoot "src-tauri\native\heif-manifest.json"
}

# Resolve Flutter without relying on a shell wrapper (C:\tools\flutter\bin\flutter.bat on this machine).
$flutter = if ($env:FLUTTER_BIN) { $env:FLUTTER_BIN } else { "C:\tools\flutter\bin\flutter.bat" }
if (-not (Test-Path $flutter)) {
  Write-Error "Flutter not found at $flutter; set FLUTTER_BIN to flutter.bat."
  exit 1
}

$flutterVersion = (& $flutter --version 2>&1 | Out-String)
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($flutterVersion -notmatch "Flutter 3\.50\.1") {
  Write-Error "Expected Flutter 3.50.1, got:`n$flutterVersion"
  exit 1
}
Write-Output "Flutter 3.50.1 confirmed."

$env:PATH = "$(Split-Path -Parent $flutter);$env:PATH"
if (-not $env:PUB_HOSTED_URL) { $env:PUB_HOSTED_URL = "https://pub.flutter-io.cn" }
if (-not $env:FLUTTER_STORAGE_BASE_URL) { $env:FLUTTER_STORAGE_BASE_URL = "https://storage.flutter-io.cn" }

# 1. Prepare / verify the pinned HEIF static libraries in the existing src-tauri cache.
Push-Location $repoRoot
node scripts\prepare-heif-libraries.mjs --target $targetTriple
$rc = $LASTEXITCODE
Pop-Location
if ($rc -ne 0) { exit $rc }
if (-not (Test-Path $heifDir)) {
  if (Test-Path $legacyHeifDir) {
    $heifDir = $legacyHeifDir
  } else {
    Write-Error "HEIF cache missing after prepare: $heifDir"
    exit 1
  }
}
$env:HEIF_BINARIES_DIR = (Resolve-Path $heifDir).Path
$env:HEIF_MANIFEST_PATH = (Resolve-Path $heifManifest).Path
Write-Output "HEIF_BINARIES_DIR=$env:HEIF_BINARIES_DIR"
Write-Output "HEIF_MANIFEST_PATH=$env:HEIF_MANIFEST_PATH"

# 2. Prepare pinned libmpv-2.dll for media_kit (manual native bundling, no plugin symlinks).
& (Join-Path $PSScriptRoot "prepare-libmpv.ps1")
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# 3. Fetch Dart packages and regenerate FRB bindings in check-friendly form.
Push-Location $spikeRoot
try {
  & $flutter pub get
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  $codegen = Get-Command flutter_rust_bridge_codegen.exe -ErrorAction SilentlyContinue
  if (-not $codegen) {
    Write-Error "flutter_rust_bridge_codegen.exe 2.13.0 not found in PATH."
    exit 1
  }
  $codegenVersion = (& $codegen.Source --version 2>&1 | Out-String).Trim()
  if ($codegenVersion -notmatch "2\.13\.0") {
    Write-Error "Expected flutter_rust_bridge_codegen 2.13.0, got: $codegenVersion"
    exit 1
  }

  $env:CARGO_TARGET_DIR = $rustTargetDir
  & $codegen.Source generate --config-file flutter_rust_bridge.yaml --no-dart-fix
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  # 4. Build the Rust cdylib manually (Cargo, not Cargokit).
  cargo build --manifest-path $rustManifest --locked --target-dir $rustTargetDir
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  # 5. Run automated IME guard widget test, then the Windows integration probe.
  & $flutter test test/ime_guard_test.dart
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

  $env:SPIKE_TEST_VIDEO = Join-Path $spikeRoot "test_assets\sample.mp4"
  & $flutter test integration_test/spike_test.dart -d windows
  $rc = $LASTEXITCODE
  if ($rc -ne 0) { exit $rc }
} finally {
  Pop-Location
}

# The Windows integration test rewrites the Debug runner kernel with its own
# test entrypoint, so rebuild the real app (lib/main.dart) last for manual use
# and for scripts/ime-auto.ps1.
Push-Location $spikeRoot
try {
  & $flutter build windows --debug
  if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
  Pop-Location
}

Write-Output "F0 spike build and integration probe passed."
exit 0
