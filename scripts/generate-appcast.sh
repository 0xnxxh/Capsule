#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/version.sh"

SPARKLE_DIR="$("$ROOT_DIR/scripts/sparkle-tools.sh")"
PRIVATE_KEY="${SPARKLE_PRIVATE_KEY:-$ROOT_DIR/sparkle_private_key}"
ACCOUNT="${SPARKLE_KEY_ACCOUNT:-0xnxxh.Capsule}"
DIST_DIR="$ROOT_DIR/dist"
DMG_PATH="$DIST_DIR/Capsule-v$APP_VERSION.dmg"
APPCAST_PATH="$DIST_DIR/appcast.xml"
WORK_DIR="$DIST_DIR/appcast-work"
RELEASE_BASE_URL="${RELEASE_BASE_URL:-https://github.com/0xnxxh/Capsule/releases/download/v$APP_VERSION/}"

if [[ ! -s "$PRIVATE_KEY" ]]; then
  echo "missing Sparkle private key: $PRIVATE_KEY" >&2
  exit 1
fi

if [[ ! -f "$DMG_PATH" ]]; then
  "$ROOT_DIR/scripts/package-dmg.sh" >/dev/null
fi

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
cp "$DMG_PATH" "$WORK_DIR/"

"$SPARKLE_DIR/bin/generate_appcast" \
  --account "$ACCOUNT" \
  --ed-key-file "$PRIVATE_KEY" \
  --download-url-prefix "$RELEASE_BASE_URL" \
  "$WORK_DIR" >/dev/null

if [[ ! -f "$WORK_DIR/appcast.xml" ]]; then
  echo "appcast was not generated" >&2
  exit 1
fi

cp "$WORK_DIR/appcast.xml" "$APPCAST_PATH"
rm -rf "$WORK_DIR"
echo "$APPCAST_PATH"
