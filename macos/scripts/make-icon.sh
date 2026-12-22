#!/bin/bash
# 生成 Resources/AppIcon.icns
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p Resources build/AppIcon.iconset
# 用补丁 SDK 编译图标脚本（`swift` 解释器会走未修补的系统 SDK）
swiftc -swift-version 5 \
  -sdk "$PWD/.build-sdk/MacOSX15.1.sdk" \
  -resource-dir "$PWD/.build-sdk/usr/lib/swift" \
  scripts/make-icon.swift -o build/make-icon
./build/make-icon build/icon-1024.png

SRC="build/icon-1024.png"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

sips -z 16 16 "$SRC" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$SRC" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$SRC" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$SRC" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$SRC" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$SRC" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$SRC" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$SRC" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$SRC" --out "$ICONSET/icon_512x512.png" >/dev/null
cp "$SRC" "$ICONSET/icon_512x512@2x.png"

iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
echo "==> Resources/AppIcon.icns"
