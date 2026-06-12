#!/bin/bash
# Builds dist/TubeBar-<version>.dmg with the app and an /Applications shortcut.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="TubeBar"
VERSION="1.0.0"   # keep in sync with Scripts/build-app.sh and AppInfo.version

./Scripts/build-app.sh

STAGING="dist/dmg"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "dist/$APP_NAME.app" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

DMG="dist/$APP_NAME-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG"
rm -rf "$STAGING"
echo "Built $DMG"
