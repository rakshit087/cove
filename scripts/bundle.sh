#!/usr/bin/env bash
# Build Cove and wrap the executable in a minimal .app bundle at build/Cove.app.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-debug}"
swift build -c "$CONFIG" --product Cove
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Cove"
APP=build/Cove.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Cove"
# App icon: the Icon Composer document gives macOS 26+ its Default, Dark, Clear and Tinted
# looks (Assets.car) plus a Cove.icns for older systems. Without Xcode's actool, fall back to
# the flat icon drawn in code.
ICON_SRC=Resources/Icon/Cove.icon
if xcrun --find actool >/dev/null 2>&1; then
  xcrun actool "$ICON_SRC" --compile "$APP/Contents/Resources" --app-icon Cove \
    --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist "$(mktemp -d)/icon.plist" >/dev/null
else
  scripts/make-icon.sh "$APP/Contents/Resources/Cove.icns"
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Cove</string>
  <key>CFBundleDisplayName</key><string>Cove</string>
  <key>CFBundleIdentifier</key><string>app.cove.desktop</string>
  <key>CFBundleExecutable</key><string>Cove</string>
  <key>CFBundleIconFile</key><string>Cove</string>
  <key>CFBundleIconName</key><string>Cove</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "$APP"
