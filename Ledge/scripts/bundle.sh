#!/bin/zsh
# Build release và đóng gói build/Ledge.app (kèm Share Extension, Widget, bản dịch, Alfred/Raycast).
# Dùng --install để cài vào /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=$(xcrun --show-sdk-path)
TARGET=arm64-apple-macos26.0

swift build -c release --arch arm64
APP=build/Ledge.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/PlugIns"
cp "$(swift build -c release --arch arm64 --show-bin-path)/Ledge" "$APP/Contents/MacOS/Ledge"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/en.lproj Resources/vi.lproj "$APP/Contents/Resources/"

# Tích hợp: Alfred workflow (zip) và Raycast script commands.
INT="$APP/Contents/Resources/Integrations"
mkdir -p "$INT"
(cd Integrations/Alfred && zip -qr -X "../../$INT/Ledge.alfredworkflow" info.plist icon.png)
cp -R Integrations/Raycast "$INT/Raycast"

# App extension: biên dịch thẳng bằng swiftc (không cần Xcode), đóng thành .appex rồi ký kèm entitlements.
build_appex() { # tên thư-mục-nguồn tên-executable [cờ thêm…]
  local src=$1 exe=$2; shift 2
  local appex="$APP/Contents/PlugIns/$exe.appex"
  mkdir -p "$appex/Contents/MacOS" "$appex/Contents/Resources"
  swiftc -parse-as-library -swift-version 5 -target $TARGET -sdk "$SDK" -O -application-extension \
    -module-name "$exe" "$@" Extensions/$src/*.swift -o "$appex/Contents/MacOS/$exe"
  cp Extensions/$src/Info.plist "$appex/Contents/Info.plist"
  cp Resources/AppIcon.icns "$appex/Contents/Resources/AppIcon.icns"
  codesign --force -s - --entitlements Extensions/$src/$src.entitlements "$appex"
}
build_appex Share LedgeShare -Xlinker -e -Xlinker _NSExtensionMain
mkdir -p "$APP/Contents/PlugIns/LedgeWidgets.appex/Contents/Resources/vi.lproj"
cp Extensions/Widgets/vi.Localizable.strings "$APP/Contents/PlugIns/LedgeWidgets.appex/Contents/Resources/vi.lproj/Localizable.strings"
build_appex Widgets LedgeWidgets

codesign --force -s - "$APP"
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  DEST=/Applications/Ledge.app
  pkill -x Ledge 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  # Đăng ký lại app, extension và Services với hệ thống.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" || true
  pluginkit -a "$DEST/Contents/PlugIns/LedgeShare.appex" 2>/dev/null || true
  pluginkit -a "$DEST/Contents/PlugIns/LedgeWidgets.appex" 2>/dev/null || true
  /System/Library/CoreServices/pbs -update 2>/dev/null || true
  echo "Installed $DEST"
fi
