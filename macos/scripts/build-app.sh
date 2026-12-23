#!/bin/bash
# 构建 MacRecorder.app（只需要 CommandLineTools，不需要完整 Xcode）
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="MacRecorder"
DISPLAY_NAME="录屏"
BUNDLE_ID="com.imsprojo2fan.macrecorder"
VERSION="1.0.10"
DIST_DIR="$PWD/dist"
APP="$DIST_DIR/$APP_NAME.app"

# 默认 SDK 探测：部分机器 CommandLineTools 混装（编译器 6.0.2 + SDK 15.1 由 6.0.0 构建），
# 直接用系统 SDK 会报 "SDK is not supported by the compiler" / SwiftBridging 重复定义。
# 这种情况下克隆一份 SDK / usr 到 .build-sdk（APFS clonefile，不占额外空间），
# 把 swiftinterface 里的编译器版本改成当前版本、并删掉重复的 SwiftBridging modulemap。
SDK_ARGS=()
PROBE_SWIFT="$(mktemp "${TMPDIR:-/tmp}/cleanrec_probe.XXXXXX.swift")"
echo 'import Foundation' > "$PROBE_SWIFT"
if ! swiftc -typecheck "$PROBE_SWIFT" >/dev/null 2>&1; then
  SDK_SRC="/Library/Developer/CommandLineTools/SDKs/MacOSX15.1.sdk"
  CLT_USR="/Library/Developer/CommandLineTools/usr"
  SDK_CLONE="$PWD/.build-sdk/MacOSX15.1.sdk"
  USR_CLONE="$PWD/.build-sdk/usr"
  if [ -d "$SDK_SRC" ] && [ -d "$CLT_USR" ]; then
    if [ ! -d "$SDK_CLONE" ] || [ ! -d "$USR_CLONE" ]; then
      echo "==> 克隆并修补贴合本机编译器的 SDK 副本（只需一次）"
      mkdir -p "$PWD/.build-sdk"
      [ -d "$SDK_CLONE" ] || cp -cR "$SDK_SRC" "$SDK_CLONE"
      [ -d "$USR_CLONE" ] || cp -cR "$CLT_USR" "$USR_CLONE"
      find "$SDK_CLONE" -name "*.swiftinterface" -print0 | xargs -0 sed -i '' \
        's/Apple Swift version 6\.0 effective-5\.10 (swiftlang-6\.0\.0\.7\.43 clang-1600\.0\.25\.3)/Apple Swift version 6.0.2 effective-5.10 (swiftlang-6.0.2.1.2 clang-1600.0.26.4)/g'
      rm -f "$USR_CLONE/include/swift/module.modulemap"
    fi
    SDK_ARGS=(-sdk "$SDK_CLONE" -resource-dir "$USR_CLONE/lib/swift")
  else
    echo "警告：默认 SDK 不可用，且找不到可修补的 CLT SDK" >&2
  fi
fi
rm -f "$PROBE_SWIFT"

BUILD_DIR="$PWD/build"
BIN="$BUILD_DIR/$APP_NAME"
mkdir -p "$BUILD_DIR"

echo "==> 编译（swiftc）"
swiftc -swift-version 5 -parse-as-library -O \
  ${SDK_ARGS[@]+"${SDK_ARGS[@]}"} \
  -target "$(uname -m)-apple-macosx15.0" \
  Sources/MacRecorder/*.swift Sources/MacRecorder/Overlays/*.swift \
  -o "$BIN"

echo "==> 打包 $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"

ICON_PLIST=""
if [ -f "Resources/AppIcon.icns" ]; then
  cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  ICON_PLIST='    <key>CFBundleIconFile</key><string>AppIcon</string>'
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$DISPLAY_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSUIElement</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSMicrophoneUsageDescription</key><string>录屏时需要录制麦克风声音</string>
    <key>NSCameraUsageDescription</key><string>录屏时需要在画中画里显示摄像头画面</string>
$ICON_PLIST
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> codesign (ad-hoc + 稳定的 designated requirement)"
# 不用默认的 cdhash 要求：ad-hoc 每次重新编译 cdhash 都会变，TCC 里的
# 「屏幕录制」授权会对不上新二进制（系统设置里开关开着但应用显示未授权）。
# 改成只要求 bundle id，重新编译后授权仍然有效。
codesign --force --deep --sign - \
  -r '=designated => identifier "com.imsprojo2fan.macrecorder"' \
  "$APP"
codesign --verify --deep --strict "$APP"

echo "完成: $APP"
echo "启动: open \"$APP\""
