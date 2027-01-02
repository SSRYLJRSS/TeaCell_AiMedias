#!/usr/bin/env bash
# 茶馆 AI 素材管理（Flutter 主线）macOS ad-hoc DMG 构建脚本。
# 由 scripts/desktop.mjs --frontend flutter 调用（macOS 原生 runner）。
#
# 用法：build-dmg.sh <app> <stage_root> <output_dmg> <version> <sidecar_dir> <target> <licenses_dir> [volume_name]
#   app           flutter build macos --release 产出的 .app（已含 Contents/Frameworks/libteacell_bridge.dylib）
#   stage_root    工作目录（dmg-root 建在其下）
#   output_dmg    输出 .dmg 路径（文件名必须含版本号）
#   version       产品版本（1.0.2）
#   sidecar_dir   含 ffmpeg-<target> / ffprobe-<target> 的目录
#   target        Rust 目标三元组（aarch64-apple-darwin）
#   licenses_dir  已汇总的许可证目录（LICENSE/NOTICE/LICENSES/media-tools/heif）
set -euo pipefail

if [ "$#" -lt 7 ]; then
  echo "usage: $0 <app> <stage_root> <output_dmg> <version> <sidecar_dir> <target> <licenses_dir> [volume_name]" >&2
  exit 2
fi

APP_PATH="$1"
STAGE_ROOT="$2"
OUTPUT_DMG="$3"
VERSION="$4"
SIDECAR_DIR="$5"
TARGET="$6"
LICENSES_DIR="$7"
VOLUME_NAME="${8:-茶馆}"

if [ ! -d "$APP_PATH" ]; then
  echo "error: app bundle not found: $APP_PATH" >&2
  exit 1
fi

for tool in codesign hdiutil; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "error: required macOS tool not found: $tool" >&2
    exit 1
  fi
done

APP_NAME="$(basename "$APP_PATH")"
DMG_ROOT="$STAGE_ROOT/dmg-root"
rm -rf "$DMG_ROOT"
mkdir -p "$DMG_ROOT"
APP_COPY="$DMG_ROOT/$APP_NAME"
cp -R "$APP_PATH" "$APP_COPY"

MACOS_DIR="$APP_COPY/Contents/MacOS"
RESOURCES_DIR="$APP_COPY/Contents/Resources"
if [ ! -f "$MACOS_DIR/teacell_ai_media_manager" ]; then
  echo "error: main executable missing in app bundle: $MACOS_DIR/teacell_ai_media_manager" >&2
  exit 1
fi
if [ ! -f "$APP_COPY/Contents/Frameworks/libteacell_bridge.dylib" ]; then
  echo "error: libteacell_bridge.dylib missing from app bundle (runner script did not embed it)" >&2
  exit 1
fi

# release 构建的 sidecar 契约只认主程序同目录（crates/teacell-core/src/services/video.rs::sidecar_path），
# macOS 主程序在 Contents/MacOS，因此 ffmpeg/ffprobe 必须放在 Contents/MacOS 而非 Resources。
for name in ffmpeg ffprobe; do
  SRC="$SIDECAR_DIR/$name-$TARGET"
  if [ ! -f "$SRC" ]; then
    echo "error: sidecar not prepared: $SRC" >&2
    exit 1
  fi
  install -m 755 "$SRC" "$MACOS_DIR/$name"
done

mkdir -p "$RESOURCES_DIR/licenses"
cp -R "$LICENSES_DIR/." "$RESOURCES_DIR/licenses/"

# 移除可能残留的扩展属性，避免 ad-hoc 签名校验因 detritus 失败。
xattr -cr "$APP_COPY" 2>/dev/null || true

# 开源不上架不公证：对整包（主程序、桥库、ffmpeg/ffprobe、Frameworks/插件）做 ad-hoc 重签。
codesign --force --deep --sign - "$APP_COPY"
codesign --verify --deep --strict --verbose=2 "$APP_COPY"

mkdir -p "$(dirname "$OUTPUT_DMG")"
rm -f "$OUTPUT_DMG"
hdiutil create -volname "$VOLUME_NAME" -srcfolder "$DMG_ROOT" -ov -format UDZO -fs HFS+ "$OUTPUT_DMG"
echo "[macos] dmg created ($VERSION): $OUTPUT_DMG"
