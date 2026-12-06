#!/usr/bin/env bash
# Build Cove and wrap the executable in an .app bundle at build/Cove.app.
#
# Env:
#   CONFIG          debug (default) or release
#   UNIVERSAL=1     build for arm64 and x86_64 (release builds use this)
#   BUILD_NUMBER    CFBundleVersion; default: number of commits on HEAD
#   SU_FEED_URL     Sparkle appcast URL; default: the public GitHub Pages feed
#   SIGN_IDENTITY   codesign identity; default "-" (ad hoc). scripts/release.sh signs for real.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-debug}"
ARCH_ARGS=()
if [ "${UNIVERSAL:-0}" = 1 ]; then ARCH_ARGS=(--arch arm64 --arch x86_64); fi

VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
BUNDLE_ID=io.github.rakshit087.cove
SU_FEED_URL="${SU_FEED_URL:-https://rakshit087.github.io/cove/appcast.xml}"
# Public half of the Sparkle EdDSA key. The private half is in the maintainer's keychain
# (generate_keys --account cove) and in the SPARKLE_ED_PRIVATE_KEY CI secret.
SU_PUBLIC_ED_KEY=Jj4yD1rFN5vuESU6owm4c7VPRZaza0Xvl+1nuVKo2K8=

swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --product Cove
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"
APP=build/Cove.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Cove" "$APP/Contents/MacOS/Cove"

# Sparkle. Cove is not sandboxed, so Sparkle's XPC services are not needed; drop them (and the
# headers) so there is less to sign and ship.
FW="$APP/Contents/Frameworks/Sparkle.framework"
ditto "$BIN_DIR/Sparkle.framework" "$FW"
rm -rf "$FW/XPCServices" "$FW/Versions/B/XPCServices" \
       "$FW/Headers" "$FW/Versions/B/Headers" "$FW/PrivateHeaders" "$FW/Versions/B/PrivateHeaders" \
       "$FW/Modules" "$FW/Versions/B/Modules"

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
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Cove</string>
  <key>CFBundleIconFile</key><string>Cove</string>
  <key>CFBundleIconName</key><string>Cove</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Rakshit Arora. MIT License.</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>SUFeedURL</key><string>$SU_FEED_URL</string>
  <key>SUPublicEDKey</key><string>$SU_PUBLIC_ED_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>
</dict></plist>
PLIST

# Sign inside-out (never --deep). Ad hoc by default; release.sh passes a Developer ID and the
# hardened runtime.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [ "$SIGN_IDENTITY" != "-" ]; then SIGN_ARGS+=(--options runtime --timestamp); fi
codesign "${SIGN_ARGS[@]}" "$FW/Versions/B/Autoupdate"
codesign "${SIGN_ARGS[@]}" "$FW/Versions/B/Updater.app"
codesign "${SIGN_ARGS[@]}" "$FW"
codesign "${SIGN_ARGS[@]}" "$APP"
echo "$APP"
