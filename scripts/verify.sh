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
scripts/launch.sh --verify

echo "PASS release-verification"
