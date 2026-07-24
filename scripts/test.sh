#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
swift_command=$(xcrun --find swift)

"$swift_command" build --build-tests
bin_path=$("$swift_command" build --show-bin-path)
mkdir -p "$bin_path/PackageFrameworks"
rm -rf "$bin_path/PackageFrameworks/Sparkle.framework"
cp -R "$bin_path/Sparkle.framework" "$bin_path/PackageFrameworks/"
"$swift_command" test --skip-build
