#!/bin/sh
# F2 native bridge hook: build libteacell_bridge.dylib and embed it in the app
# bundle's Contents/Frameworks with an @rpath install name. Invoked from the
# "Teacell Bridge" Run Script build phase after Flutter Assemble.
set -eu

REPO_ROOT="$(cd "$SRCROOT/../.." && pwd)"
CONFIGURATION="${CONFIGURATION:-Debug}"
TARGET_TRIPLE="$(uname -m | grep -q arm64 && echo aarch64-apple-darwin || echo x86_64-apple-darwin)"
if [ -n "${CARGO_BUILD_TARGET:-}" ]; then
  TARGET_TRIPLE="$CARGO_BUILD_TARGET"
fi

CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$REPO_ROOT/build-cache/target}"
HEIF_DIR="${HEIF_BINARIES_DIR:-}"
if [ -z "$HEIF_DIR" ] || [ ! -d "$HEIF_DIR" ]; then
  HEIF_DIR="$REPO_ROOT/crates/teacell-core/native/heif/$TARGET_TRIPLE"
fi
if [ ! -d "$HEIF_DIR" ]; then
  echo "error: HEIF native libraries are not prepared for $TARGET_TRIPLE. Run: npm run prepare-heif-libraries -- --target $TARGET_TRIPLE" >&2
  exit 1
fi

# Xcode Run Script phases use a minimal PATH; add the usual Cargo locations.
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v cargo >/dev/null 2>&1; then
  echo "error: cargo not found in Xcode build phase PATH (looked in $HOME/.cargo/bin)." >&2
  exit 1
fi

if [ "$CONFIGURATION" = "Debug" ]; then
  TEACELL_CARGO_PROFILE="dev"
  TEACELL_PROFILE_DIR="debug"
else
  TEACELL_CARGO_PROFILE="release"
  TEACELL_PROFILE_DIR="release"
fi

HEIF_BINARIES_DIR="$HEIF_DIR" CARGO_TARGET_DIR="$CARGO_TARGET_DIR" \
  cargo build --manifest-path "$REPO_ROOT/Cargo.toml" --package teacell-bridge \
  --profile "$TEACELL_CARGO_PROFILE"

if [ -n "${CARGO_BUILD_TARGET:-}" ]; then
  DYLIB="$CARGO_TARGET_DIR/$CARGO_BUILD_TARGET/$TEACELL_PROFILE_DIR/libteacell_bridge.dylib"
else
  DYLIB="$CARGO_TARGET_DIR/$TEACELL_PROFILE_DIR/libteacell_bridge.dylib"
fi
if [ ! -f "$DYLIB" ]; then
  echo "error: built dylib not found at $DYLIB" >&2
  exit 1
fi

FRAMEWORKS_DIR="$BUILT_PRODUCTS_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$FRAMEWORKS_DIR"
DEST="$FRAMEWORKS_DIR/libteacell_bridge.dylib"
cp -f "$DYLIB" "$DEST"
chmod +x "$DEST"

if command -v install_name_tool >/dev/null 2>&1; then
  install_name_tool -id "@rpath/libteacell_bridge.dylib" "$DEST" || true
fi
if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$DEST" >/dev/null 2>&1 || true
fi

echo "Embedded libteacell_bridge.dylib ($TEACELL_CARGO_PROFILE) into $FRAMEWORKS_DIR"
