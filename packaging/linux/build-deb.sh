#!/usr/bin/env bash
# 茶馆 AI 素材管理（Flutter 主线）Linux .deb 构建脚本。
# 由 scripts/desktop.mjs --frontend flutter 调用（Linux 原生 runner）。
# libmpv 按已批准规划声明为系统依赖（libmpv2），不随包（media_kit_libs_linux 只含 mlli 插件）。
#
# 用法：build-deb.sh <bundle_dir> <stage_root> <output_deb> <version> <sidecar_dir> <target> <licenses_dir> <icon_png> <desktop_file> <control_template>
set -euo pipefail

if [ "$#" -lt 10 ]; then
  echo "usage: $0 <bundle_dir> <stage_root> <output_deb> <version> <sidecar_dir> <target> <licenses_dir> <icon_png> <desktop_file> <control_template>" >&2
  exit 2
fi

BUNDLE_DIR="$1"
STAGE_ROOT="$2"
OUTPUT_DEB="$3"
VERSION="$4"
SIDECAR_DIR="$5"
TARGET="$6"
LICENSES_DIR="$7"
ICON_PNG="$8"
DESKTOP_FILE="$9"
CONTROL_TEMPLATE="${10}"

if ! command -v dpkg-deb >/dev/null 2>&1; then
  echo "error: dpkg-deb not found (install dpkg-dev)" >&2
  exit 1
fi
if [ ! -x "$BUNDLE_DIR/teacell_ai_media_manager" ]; then
  echo "error: Flutter bundle executable missing: $BUNDLE_DIR/teacell_ai_media_manager" >&2
  exit 1
fi
if [ ! -f "$BUNDLE_DIR/lib/libteacell_bridge.so" ]; then
  echo "error: libteacell_bridge.so missing from bundle/lib (teacell_bridge.cmake did not install it)" >&2
  exit 1
fi

PACKAGE_NAME="teacell-ai-media-manager"
INSTALL_DIR="/opt/$PACKAGE_NAME"
ROOT="$STAGE_ROOT/deb-root"
rm -rf "$ROOT"
mkdir -p "$ROOT$INSTALL_DIR" "$ROOT/DEBIAN" "$ROOT/usr/share/applications" \
  "$ROOT/usr/share/icons/hicolor/512x512/apps" "$ROOT/usr/share/doc/$PACKAGE_NAME" "$ROOT/usr/bin"

cp -R "$BUNDLE_DIR/." "$ROOT$INSTALL_DIR/"
chmod 755 "$ROOT$INSTALL_DIR/teacell_ai_media_manager"

# release 构建的 sidecar 契约只认主程序同目录（sidecar_path），因此 ffmpeg/ffprobe 放可执行文件旁边。
for name in ffmpeg ffprobe; do
  SRC="$SIDECAR_DIR/$name-$TARGET"
  if [ ! -f "$SRC" ]; then
    echo "error: sidecar not prepared: $SRC" >&2
    exit 1
  fi
  install -m 755 "$SRC" "$ROOT$INSTALL_DIR/$name"
done

# 许可证随包（LICENSE/NOTICE/LICENSES/*.txt + ffmpeg + HEIF 许可证）。
mkdir -p "$ROOT$INSTALL_DIR/licenses"
cp -R "$LICENSES_DIR/." "$ROOT$INSTALL_DIR/licenses/"
cp -R "$LICENSES_DIR/." "$ROOT/usr/share/doc/$PACKAGE_NAME/"
if [ -f "$LICENSES_DIR/LICENSE" ]; then
  cp "$LICENSES_DIR/LICENSE" "$ROOT/usr/share/doc/$PACKAGE_NAME/copyright"
fi

install -m 644 "$DESKTOP_FILE" "$ROOT/usr/share/applications/$PACKAGE_NAME.desktop"
install -m 644 "$ICON_PNG" "$ROOT/usr/share/icons/hicolor/512x512/apps/$PACKAGE_NAME.png"
ln -s "$INSTALL_DIR/teacell_ai_media_manager" "$ROOT/usr/bin/$PACKAGE_NAME"

INSTALLED_SIZE="$(du -sk "$ROOT$INSTALL_DIR" | cut -f1)"
sed -e "s/@VERSION@/$VERSION/g" -e "s/@INSTALLED_SIZE@/$INSTALLED_SIZE/g" "$CONTROL_TEMPLATE" > "$ROOT/DEBIAN/control"
chmod 644 "$ROOT/DEBIAN/control"

mkdir -p "$(dirname "$OUTPUT_DEB")"
rm -f "$OUTPUT_DEB"
dpkg-deb --root-owner-group --build "$ROOT" "$OUTPUT_DEB"
echo "[linux] deb created ($VERSION): $OUTPUT_DEB"
