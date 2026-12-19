#!/bin/bash
# Build a self-contained, ad-hoc signed Camera Wacth.app plus zip + DMG.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
VERSION="0.0.0"
CONFIG="${1:-release}"

echo "▸ Building Swift executable ($CONFIG)…"
swift build -c "$CONFIG" --product CameraWacth
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$BIN_DIR/CameraWacth"

APP="$ROOT/dist/Camera Wacth.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/CameraWacth"
chmod +x "$APP/Contents/MacOS/CameraWacth"
cp "$ROOT/Supporting/Info.plist" "$APP/Contents/Info.plist"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
if [ -f "$ROOT/README.md" ]; then
  cp "$ROOT/README.md" "$APP/Contents/Resources/README.md"
fi
if [ -f "$ROOT/LICENSE" ]; then cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"; fi
if [ -f "$ROOT/NOTICE.md" ]; then cp "$ROOT/NOTICE.md" "$APP/Contents/Resources/NOTICE.md"; fi

plutil -lint "$APP/Contents/Info.plist" >/dev/null
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP" >/dev/null
codesign --verify --deep --strict "$APP"

echo "▸ App: $APP"
echo "▸ Creating zip…"
(cd "$ROOT/dist" && rm -f "CameraWacth-$VERSION.zip" && ditto -c -k --keepParent "Camera Wacth.app" "CameraWacth-$VERSION.zip")

echo "▸ Creating DMG…"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/camerawacth-dmg.XXXXXX")"
cp -R "$APP" "$STAGE/Camera Wacth.app"
ln -sf /Applications "$STAGE/Applications"
if [ -f "$ROOT/README.md" ]; then cp "$ROOT/README.md" "$STAGE/README.md"; fi
if [ -f "$ROOT/CHANGELOG.md" ]; then cp "$ROOT/CHANGELOG.md" "$STAGE/CHANGELOG.md"; fi
if [ -f "$ROOT/LICENSE" ]; then cp "$ROOT/LICENSE" "$STAGE/LICENSE"; fi
if [ -f "$ROOT/NOTICE.md" ]; then cp "$ROOT/NOTICE.md" "$STAGE/NOTICE.md"; fi
if [ -d "$ROOT/docs" ]; then cp -R "$ROOT/docs" "$STAGE/docs"; fi
cat > "$STAGE/安装说明.txt" <<'TXT'
Camera Wacth 0.0.0（内部开发版，ad-hoc 签名，未公证）

1. 将「Camera Wacth.app」拖到 Applications。
2. 首次打开若被 Gatekeeper 阻止：在 Finder 中右键 App → 打开 → 确认打开；
   或在终端执行：xattr -dr com.apple.quarantine "/Applications/Camera Wacth.app"
3. 首次使用 QTAKE 本地监听，请在 App「集成」页授予「屏幕录制」权限；授权后重新打开 App。
4. 新建项目 → 检查机位 → 启用规则 → 开始监听 → 检测或「生成巡检汇报」。
5. DeepSeek API Key 在「集成」页填写，只保存到 macOS 登录钥匙串。

产品纲领、限制与测试方法请见 App 内「设置」及压缩包中的 README / docs。
TXT
chmod -R u+rwX,go+rX "$STAGE"
DMG="$ROOT/dist/CameraWacth-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Camera Wacth $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

(cd "$ROOT/dist" && shasum -a 256 "CameraWacth-$VERSION.dmg" "CameraWacth-$VERSION.zip" | tee SHA256SUMS.txt)
echo "▸ Done: $ROOT/dist"
