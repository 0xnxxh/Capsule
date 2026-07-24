#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"

scripts/policy-scan.sh
scripts/test.sh
scripts/build.sh --clean
scripts/package-app.sh
plutil -lint build/Capsule.app/Contents/Info.plist
codesign --verify --deep --strict build/Capsule.app
test -x build/Capsule.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app/Contents/MacOS/Updater
test "$(plutil -extract SUFeedURL raw build/Capsule.app/Contents/Info.plist)" = \
  "https://github.com/0xnxxh/Capsule/releases/latest/download/appcast.xml"
test "$(plutil -extract SUEnableDownloaderSystemProfiling raw build/Capsule.app/Contents/Info.plist)" = false
scripts/launch.sh --verify

echo "PASS release-verification"
