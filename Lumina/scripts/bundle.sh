#!/bin/zsh
# Build release và đóng gói build/Lumina.app. Dùng --install để cài vào /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --arch arm64
APP=build/Lumina.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/Lumina" "$APP/Contents/MacOS/Lumina"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Bản cài vào /Applications: ký bằng chứng chỉ riêng nếu có (scripts/make-signing-identity.sh), để macOS
# giữ quyền đã cấp (phím độ sáng) qua các lần cập nhật — bản ad-hoc bị coi là app mới mỗi lần build.
# macOS hỏi mật khẩu keychain để cho codesign dùng khoá: bấm "Allow". Bản build để test vẫn ký ad-hoc.
IDENTITY="${LUMINA_SIGN_IDENTITY:-Lumina Local Signing}"
if [[ "${1:-}" == "--install" ]] && security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  if ! codesign --force --timestamp=none -s "$IDENTITY" "$APP"; then
    echo "Không ký được bằng “$IDENTITY” — ký ad-hoc (quyền đã cấp sẽ mất như trước)"
    codesign --force -s - "$APP"
  fi
else
  codesign --force -s - "$APP"
fi
echo "Built $APP"
if [[ "${1:-}" == "--install" ]]; then
  DEST=/Applications/Lumina.app
  pkill -x Lumina 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  rm -rf ~/Applications/Lumina.app          # bản cài cũ ở thư mục riêng
  echo "Installed $DEST"
fi
