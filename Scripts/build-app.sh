#!/bin/bash
# Builds TubeBar.app into ./dist (release configuration, ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="TubeBar"
VERSION="1.0.0"
DIST="dist/$APP_NAME.app"

swift build -c release

rm -rf dist
mkdir -p "$DIST/Contents/MacOS"
cp ".build/release/$APP_NAME" "$DIST/Contents/MacOS/$APP_NAME"

cat > "$DIST/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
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

codesign --force --deep --sign - "$DIST"
echo "Built $DIST"
