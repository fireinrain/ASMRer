#!/usr/bin/env bash
# Builds a universal (Apple Silicon + Intel) Lisentme.app and archives it.
#
#   VERSION=1.0.0 BUILD_NUMBER=42 ./Scripts/package-app.sh
#
# Outputs (in dist/):
#   Lisentme.app
#   Lisentme-<version>-macos-universal.zip
#   Lisentme-<version>-macos-universal.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Lisentme"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
MIN_MACOS="14.0"
DIST="dist"
APP="$DIST/$APP_NAME.app"
ARM_BUILD=".build/release-arm64"
X86_BUILD=".build/release-x86_64"
ARM_TRIPLE="arm64-apple-macosx$MIN_MACOS"
X86_TRIPLE="x86_64-apple-macosx$MIN_MACOS"

rm -rf "$DIST"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> Building $APP_NAME $VERSION ($BUILD_NUMBER) for arm64 and x86_64"
swift build -c release --triple "$ARM_TRIPLE" --scratch-path "$ARM_BUILD"
swift build -c release --triple "$X86_TRIPLE" --scratch-path "$X86_BUILD"

ARM_BIN="$(swift build -c release --triple "$ARM_TRIPLE" --scratch-path "$ARM_BUILD" --show-bin-path)"
X86_BIN="$(swift build -c release --triple "$X86_TRIPLE" --scratch-path "$X86_BUILD" --show-bin-path)"

echo "==> Assembling $APP"
lipo -create "$ARM_BIN/$APP_NAME" "$X86_BIN/$APP_NAME" -output "$APP/Contents/MacOS/$APP_NAME"
cp -R "$ARM_BIN/${APP_NAME}_${APP_NAME}.bundle" "$APP/Contents/Resources/"
cp "Sources/Lisentme/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh-Hans</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lisentme.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.music</string>
    <key>LSMinimumSystemVersion</key>
    <string>$MIN_MACOS</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>© 2026 fireinrain</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

# Ad-hoc signature: enough to launch locally. Distribution builds have no
# Developer ID certificate, so Gatekeeper asks on first open after download.
echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Archiving"
ditto -c -k --keepParent "$APP" "$DIST/$APP_NAME-$VERSION-macos-universal.zip"
if hdiutil create -volname "$APP_NAME" -srcfolder "$APP" -ov -format UDZO \
    "$DIST/$APP_NAME-$VERSION-macos-universal.dmg" >/dev/null; then
    echo "    dmg created"
else
    echo "    warning: dmg creation failed, zip is still available"
fi

lipo -info "$APP/Contents/MacOS/$APP_NAME"
ls -lh "$DIST"
