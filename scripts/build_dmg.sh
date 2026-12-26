#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${KEYBRIDGE_VERSION:-1.0.1}"
STAGE_DIR="$PROJECT_DIR/.build/dmg-stage"
OUT_DIR="$PROJECT_DIR/dist/release"

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$OUT_DIR"

echo "==> Building KeyBridge.app ($VERSION) into staging directory..."
KEYBRIDGE_VERSION="$VERSION" \
KEYBRIDGE_ARCH="universal" \
KEYBRIDGE_OUT_DIR="$STAGE_DIR" \
"$PROJECT_DIR/scripts/build_app.sh"

APP_BUNDLE="$STAGE_DIR/KeyBridge.app"
BIN_FILE="$APP_BUNDLE/Contents/MacOS/KeyBridge"

# 自动从实际二进制架构确定安装包后缀（universal 或真实本机架构）
ARCHS="$(lipo -archs "$BIN_FILE" 2>/dev/null || uname -m)"
if [[ "$ARCHS" == *"arm64"* && "$ARCHS" == *"x86_64"* ]]; then
    ARCH_LABEL="universal"
else
    ARCH_LABEL="$(uname -m)"
fi

echo "==> Creating drag-to-Applications DMG ($ARCH_LABEL)..."
ln -s /Applications "$STAGE_DIR/Applications"

DMG_NAME="KeyBridge-${VERSION}-macOS-${ARCH_LABEL}.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"
rm -f "$DMG_PATH" "${DMG_PATH}.sha256"

hdiutil create \
  -volname "KeyBridge ${VERSION}" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

(cd "$OUT_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")
rm -rf "$STAGE_DIR"

echo "DMG ready:"
ls -lh "$DMG_PATH" "${DMG_PATH}.sha256"
cat "${DMG_PATH}.sha256"
