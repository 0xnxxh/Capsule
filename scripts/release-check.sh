#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/version.sh"

"$ROOT_DIR/scripts/verify.sh"
DMG_PATH="$("$ROOT_DIR/scripts/package-dmg.sh")"
APPCAST_PATH="$("$ROOT_DIR/scripts/generate-appcast.sh")"
APP_BUNDLE="$ROOT_DIR/build/Capsule.app"
INFO_PLIST="$APP_BUNDLE/Contents/Info.plist"

/usr/bin/plutil -lint "$INFO_PLIST" >/dev/null
/usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE" >/dev/null
/usr/bin/hdiutil verify "$DMG_PATH" >/dev/null

test "$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$INFO_PLIST")" = "$APP_VERSION"
test "$(/usr/bin/plutil -extract CFBundleVersion raw "$INFO_PLIST")" = "$BUILD_NUMBER"
grep -q "Capsule-v$APP_VERSION.dmg" "$APPCAST_PATH"
grep -q "https://github.com/0xnxxh/Capsule/releases/download/v$APP_VERSION/Capsule-v$APP_VERSION.dmg" "$APPCAST_PATH"
grep -q 'sparkle:edSignature=' "$APPCAST_PATH"

echo "app=$APP_BUNDLE"
echo "dmg=$DMG_PATH"
echo "appcast=$APPCAST_PATH"
