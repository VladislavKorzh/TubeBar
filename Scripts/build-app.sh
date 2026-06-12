#!/bin/bash
# Builds TubeBar.app into ./dist.
# Signs with a "Developer ID Application" identity when one is in the keychain
# (or $SIGN_IDENTITY is set), otherwise falls back to ad-hoc signing so anyone
# can build without an Apple Developer account.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="TubeBar"
VERSION="1.1.0"   # keep in sync with Scripts/make-dmg.sh and AppInfo.version
DIST="dist/$APP_NAME.app"

swift build -c release

rm -rf dist
mkdir -p "$DIST/Contents/MacOS" "$DIST/Contents/Resources"
cp ".build/release/$APP_NAME" "$DIST/Contents/MacOS/$APP_NAME"
cp "Assets/AppIcon.icns" "$DIST/Contents/Resources/AppIcon.icns"

cat > "$DIST/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>com.velzie.TubeBar</string>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
EOF

if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F '"' '/Developer ID Application/ {print $2; exit}') || true
fi

if [ -n "${SIGN_IDENTITY:-}" ]; then
    echo "Signing app with: $SIGN_IDENTITY"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$DIST"
else
    echo "No Developer ID identity found — ad-hoc signing"
    codesign --force --sign - "$DIST"
fi

echo "Built $DIST"
