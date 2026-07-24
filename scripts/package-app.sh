#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
configuration=${CAPSULE_CONFIGURATION:-release}
swift_command=$(xcrun --find swift)
app="$root/build/Capsule.app"
contents="$app/Contents"
macos="$contents/MacOS"
frameworks="$contents/Frameworks"
resources="$contents/Resources"
swift_build_diagnostics="$root/.build/capsule-swift-build-diagnostics.$$"

cleanup() {
  rm -f "$swift_build_diagnostics"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

filter_known_dependency_warnings() {
  # Swift 6.4 diagnoses two upstream package manifests even though the affected
  # declarations are outside Capsule's macOS build. Match the complete messages
  # so changed or unrelated diagnostics remain visible.
  /usr/bin/perl -0pe '
    s{^warning: '\''bigint'\'': [^\n]*/BigInt/Package\.swift:18:19: warning: '\''v4'\'' is deprecated: watchOS 9\.0 is the oldest supported version \[#DeprecatedDeclaration\]\n16 \|         \.iOS\(\.v12\),\n17 \|         \.tvOS\(\.v12\),\n18 \|         \.watchOS\(\.v4\),\n   \|                   `- warning: '\''v4'\'' is deprecated: watchOS 9\.0 is the oldest supported version \[#DeprecatedDeclaration\]\n19 \|         \.macCatalyst\(\.v13\),\n20 \|         \.visionOS\(\.v1\),\n\n\[#DeprecatedDeclaration\]: <https://docs\.swift\.org/compiler/documentation/diagnostics/deprecated-declaration>\n?}{}mg;
    s{^warning: '\''swift-sodium'\'': you may be able to install libsodium using your system-packager:\n    brew install libsodium\n?}{}mg;
  '
}

run_swift_build() {
  mkdir -p "$root/.build"
  if "$swift_command" build "$@" 2>"$swift_build_diagnostics"; then
    filter_known_dependency_warnings <"$swift_build_diagnostics" >&2
    return 0
  else
    status=$?
  fi

  cat "$swift_build_diagnostics" >&2
  return "$status"
}

cd "$root"
run_swift_build -c "$configuration"
bin_path=$(run_swift_build -c "$configuration" --show-bin-path)

rm -rf "$app"
mkdir -p "$macos" "$frameworks" "$resources"
cp "$bin_path/Capsule" "$macos/Capsule"
cp "$root/Resources/Info.plist" "$contents/Info.plist"
cp "$root/Resources/Capsule.icns" "$resources/Capsule.icns"
cp -R "$bin_path/Capsule_CapsuleApp.bundle" "$resources/"
cp -R "$bin_path/Sparkle.framework" "$frameworks/"

app_version=$(tr -d '[:space:]' <"$root/VERSION")
build_number=$(tr -d '[:space:]' <"$root/BUILD_NUMBER")
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $app_version" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_number" "$contents/Info.plist"
/usr/bin/install_name_tool -add_rpath "@executable_path/../Frameworks" "$macos/Capsule"

stdlib_tool=$(xcrun --find swift-stdlib-tool)
"$stdlib_tool" \
  --copy \
  --scan-executable "$macos/Capsule" \
  --destination "$frameworks" \
  --platform macosx

find "$frameworks" -type f -perm +111 -exec codesign --force --sign - {} \; 2>/dev/null || true
codesign --force --deep --sign - "$frameworks/Sparkle.framework"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
echo "$app"
