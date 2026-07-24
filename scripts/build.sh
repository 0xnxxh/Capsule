#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
swift_command=$(xcrun --find swift)

if [ "${1:-}" = "--clean" ]; then
  "$swift_command" package clean
fi

"$swift_command" build
