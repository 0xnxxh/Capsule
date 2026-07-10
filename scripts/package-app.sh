#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
configuration=${HOSTLIGHT_CONFIGURATION:-release}
app="$root/build/Hostlight.app"
contents="$app/Contents"
macos="$contents/MacOS"
frameworks="$contents/Frameworks"

cd "$root"
swift build -c "$configuration"
bin_path=$(swift build -c "$configuration" --show-bin-path)

rm -rf "$app"
mkdir -p "$macos" "$frameworks"
cp "$bin_path/Hostlight" "$macos/Hostlight"
cp "$root/Resources/Info.plist" "$contents/Info.plist"

stdlib_tool=$(xcrun --find swift-stdlib-tool)
"$stdlib_tool" \
  --copy \
  --scan-executable "$macos/Hostlight" \
  --destination "$frameworks" \
  --platform macosx

find "$frameworks" -type f -perm +111 -exec codesign --force --sign - {} \; 2>/dev/null || true
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
