#!/bin/bash
# 打包 VDRec.app 和给同事装的 DMG：bash scripts/build-app.sh
# 产物在 dist/。没有 Developer ID，用临时签名（ad-hoc）。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=0.1.2
BUILD=3
BUNDLE_ID="${VDREC_BUNDLE_ID:-dev.vdrec.app}"
ARCHS=(--arch arm64 --arch x86_64)
DIST="$PWD/dist"
APP="$DIST/VDRec.app"

swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

rm -rf "${APP:?}"
# 命令行放 Helpers：文件系统默认不分大小写，vdrec 和 VDRec 放同一个目录会互相覆盖
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN/VDRecApp" "$APP/Contents/MacOS/VDRec"
cp "$BIN/vdrec" "$APP/Contents/Helpers/vdrec"
cp Resources/SKILL.md "$APP/Contents/Resources/SKILL.md"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" -e "s/__BUNDLE_ID__/$BUNDLE_ID/" \
    Resources/Info.plist > "$APP/Contents/Info.plist"

ICONSET="$(mktemp -d)/AppIcon.iconset"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP/Contents/Helpers/vdrec"
codesign --force --sign - "$APP"

STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$DIST/VDRec-$VERSION.dmg"
rm -f "${DMG:?}"
hdiutil create -volname "VDRec $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

echo "app: $APP"
echo "dmg: $DMG"
