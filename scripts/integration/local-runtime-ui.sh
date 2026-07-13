#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
temporary_root=${TMPDIR:-/tmp}
temporary_root=${temporary_root%/}
fixture=$(mktemp -d "$temporary_root/capsule-apple-runtime-ui.XXXXXX")
fixture_root="$fixture/runtime"
output="$fixture/ui-result.json"
log="$fixture/app.log"
pid=

cleanup() {
  if [ -n "$pid" ]; then
    kill "$pid" >/dev/null 2>&1 || true
    wait "$pid" >/dev/null 2>&1 || true
  fi
  rm -rf "$fixture"
}
trap cleanup EXIT INT TERM

snapshot_real() {
  destination=$1
  mkdir -p "$destination"
  /usr/local/bin/container system version --format json > "$destination/version.json"
  status_code=0
  /usr/local/bin/container system status --format json > "$destination/status.json" \
    || status_code=$?
  if [ "$status_code" -ne 0 ] && [ "$status_code" -ne 1 ]; then
    echo "Apple container status snapshot failed with $status_code" >&2
    exit 1
  fi
  printf '%s\n' "$status_code" > "$destination/status-code"
  /usr/sbin/pkgutil --pkg-info-plist com.apple.container-installer \
    > "$destination/receipt.plist"
  stat -f '%d:%i:%z:%m' /usr/local/bin/container > "$destination/binary.identity"
  shasum -a 256 /usr/local/bin/container > "$destination/binary.sha256"
}

mkdir -p \
  "$fixture_root/bin" \
  "$fixture_root/package" \
  "$fixture_root/tools/Installer.app" \
  "$fixture_root/downloads" \
  "$fixture/data"

cd "$root"
snapshot_real "$fixture/real-before"
swift build -c release --product CapsuleAppleRuntimeFixture >/dev/null
fixture_binary="$(swift build -c release --show-bin-path)/CapsuleAppleRuntimeFixture"
cp "$fixture_binary" "$fixture_root/bin/container"
chmod 700 "$fixture_root/bin/container"
printf '%s' 'fixture-pkgutil' > "$fixture_root/tools/pkgutil"
printf '%s' 'fixture-open' > "$fixture_root/tools/open"
printf '%s' 'controlled-ui-package' > "$fixture_root/package/container.pkg"
printf '%s\n' '1.1.0' > "$fixture_root/target.txt"

printf '%s\n' \
  '[{"appName":"container","buildType":"release","commit":"ui-fixture-1.0.0","version":"1.0.0"}]' \
  > "$fixture_root/version.json"
printf '%s\n' \
  '{"apiServerAppName":"container-apiserver","apiServerBuild":"release","apiServerCommit":"ui-server","apiServerVersion":"1.1.0","appRoot":"/private/tmp/capsule-ui","installRoot":"/usr/local","status":"running"}' \
  > "$fixture_root/status.json"
printf '%s\n' '[]' > "$fixture_root/containers.json"
printf '%s\n' '[]' > "$fixture_root/images.json"
printf '%s\n' \
  '[{"id":"capsule-ui-volume","configuration":{"name":"capsule-ui-volume","driver":"local","format":"ext4","source":"/private/ui-volume","creationDate":10,"labels":{},"options":{},"sizeInBytes":1048576}}]' \
  > "$fixture_root/volumes.json"
printf '%s\n' \
  '[{"id":"capsule-ui-network","configuration":{"name":"capsule-ui-network","mode":"host","creationDate":20,"labels":{},"plugin":"container-network-vmnet","options":{}},"status":{"ipv4Subnet":"192.168.65.0/24","ipv4Gateway":"192.168.65.1"}}]' \
  > "$fixture_root/networks.json"
printf '%s\n' \
  '[{"id":"registry.ui.local","name":"registry.ui.local","username":"capsule-ui-account","creationDate":30,"modificationDate":40}]' \
  > "$fixture_root/registries.json"

receipt="$fixture_root/receipt.plist"
plutil -create xml1 "$receipt"
plutil -insert install-time -integer 1783664014 "$receipt"
plutil -insert pkg-version -string 1.0.0 "$receipt"
plutil -insert pkgid -string com.apple.container-installer "$receipt"

package_size=$(stat -f '%z' "$fixture_root/package/container.pkg")
package_digest=$(shasum -a 256 "$fixture_root/package/container.pkg" | awk '{print $1}')
python3 - "$fixture_root/metadata.json" "$package_size" "$package_digest" <<'PY'
import json
import sys

path, size, digest = sys.argv[1:]
version = "1.1.0"
name = f"container-{version}-installer-signed.pkg"
payload = {
    "id": 349799048,
    "tag_name": version,
    "draft": False,
    "prerelease": False,
    "published_at": "2026-07-06T01:00:00Z",
    "html_url": f"https://github.com/apple/container/releases/tag/{version}",
    "assets": [{
        "id": 468443218,
        "name": name,
        "size": int(size),
        "digest": f"sha256:{digest}",
        "browser_download_url": (
            "https://github.com/apple/container/releases/download/"
            f"{version}/{name}"
        ),
    }],
}
with open(path, "w", encoding="utf-8") as handle:
    json.dump(payload, handle, sort_keys=True)
PY

"$root/scripts/package-app.sh" >/dev/null
app="$root/build/Capsule.app"
CAPSULE_DATA_DIR="$fixture/data" \
CAPSULE_APPLE_RUNTIME_UI_FIXTURE=1 \
CAPSULE_APPLE_RUNTIME_UI_ROOT="$fixture_root" \
CAPSULE_APPLE_RUNTIME_UI_OUTPUT="$output" \
  "$app/Contents/MacOS/Capsule" > "$log" 2>&1 &
pid=$!

attempt=0
while [ ! -s "$output" ]; do
  attempt=$((attempt + 1))
  if ! kill -0 "$pid" >/dev/null 2>&1; then
    sed -n '1,200p' "$log" >&2
    echo "Packaged Capsule exited before Local Runtime UI smoke completed" >&2
    exit 1
  fi
  if [ "$attempt" -ge 300 ]; then
    sed -n '1,200p' "$log" >&2
    echo "Timed out waiting for packaged Local Runtime UI smoke" >&2
    exit 1
  fi
  sleep 0.1
done

test "$(plutil -extract fixture raw "$output")" = "true"
test "$(plutil -extract result raw "$output")" = "verified"
test "$(plutil -extract currentVersion raw "$output")" = "1.1.0"
test "$(plutil -extract targetVersion raw "$output")" = "1.1.0"
test "$(plutil -extract service raw "$output")" = "stopped"
test "$(plutil -extract installerPresented raw "$output")" = "true"
test "$(plutil -extract auditPersistenceFailed raw "$output")" = "false"
test "$(plutil -extract coreExecutable raw "$output")" = "$fixture_root/bin/container"
test "$(plutil -extract coreCLIVersion raw "$output")" = "1.1.0"
test "$(plutil -extract coreCLICommit raw "$output")" = "ui-fixture-1.1.0"
test "$(plutil -extract coreService raw "$output")" = "stopped"
test "$(plutil -extract containerAvailability raw "$output")" = "unavailable"
test "$(plutil -extract containerCount raw "$output")" = "0"
test "$(plutil -extract imageAvailability raw "$output")" = "unavailable"
test "$(plutil -extract imageCount raw "$output")" = "0"
test "$(plutil -extract volumeAvailability raw "$output")" = "available"
test "$(plutil -extract volumeCount raw "$output")" = "1"
test "$(plutil -extract networkAvailability raw "$output")" = "available"
test "$(plutil -extract networkCount raw "$output")" = "1"
test "$(plutil -extract registryAvailability raw "$output")" = "available"
test "$(plutil -extract registryCount raw "$output")" = "1"
test "$(plutil -extract gate7Service raw "$output")" = "running"
test "$(plutil -extract dashboardAvailable raw "$output")" = "true"
test "$(plutil -extract coreBinarySize raw "$output")" = "$(stat -f '%z' "$fixture_root/bin/container")"
fixture_binary_identity=$(stat -f '%d:%i' "$fixture_root/bin/container")
test "$(plutil -extract coreFileSystemIdentity raw "$output")" = "$fixture_binary_identity"

direct_version=$(
  "$fixture_root/bin/container" system version --format json \
    | plutil -extract 0.version raw -o - -- -
)
test "$direct_version" = "1.1.0"
direct_status=$(
  "$fixture_root/bin/container" system status --format json \
    | plutil -extract status raw -o - -- -
)
test "$direct_status" = "stopped"
test "$(plutil -extract pkg-version raw "$fixture_root/receipt.plist")" = "1.1.0"
test -s "$fixture_root/presentation.json"
if find "$fixture_root/downloads" -mindepth 1 -print -quit | grep . >/dev/null 2>&1; then
  echo "Packaged Local Runtime UI left download residue" >&2
  exit 1
fi

snapshot_real "$fixture/real-after"
diff -ru "$fixture/real-before" "$fixture/real-after"
echo "PASS packaged-local-runtime-ui-smoke"
echo "PASS packaged-local-runtime-cli-service-parity"
echo "PASS packaged-local-runtime-gate6-core-parity"
echo "PASS packaged-local-runtime-gate7-resource-dashboard-parity"
echo "PASS packaged-local-runtime-real-state-unchanged"
