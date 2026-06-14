#!/bin/bash
# Builds dist/TubeBar-<version>.dmg with the app and an /Applications shortcut.
# When signing/notarization credentials are available the DMG is signed,
# notarized and stapled — see "Signing releases" in the README.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="TubeBar"
VERSION="1.2.0"   # keep in sync with Scripts/build-app.sh and AppInfo.version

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

if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F '"' '/Developer ID Application/ {print $2; exit}') || true
fi

if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
    echo "Signed $DMG"
fi

# Notarize with either a `notarytool store-credentials` keychain profile
# (local) or Apple ID + app-specific password + team ID (CI secrets).
if [ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
    xcrun stapler staple "$DMG"
    echo "Notarized and stapled $DMG"
elif [ -n "${NOTARY_APPLE_ID:-}" ] && [ -n "${NOTARY_PASSWORD:-}" ] && [ -n "${NOTARY_TEAM_ID:-}" ]; then
    xcrun notarytool submit "$DMG" \
        --apple-id "$NOTARY_APPLE_ID" \
        --password "$NOTARY_PASSWORD" \
        --team-id "$NOTARY_TEAM_ID" \
        --wait
    xcrun stapler staple "$DMG"
    echo "Notarized and stapled $DMG"
else
    echo "Notarization skipped (no credentials configured)"
fi

echo "Built $DMG"
