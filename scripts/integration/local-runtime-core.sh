#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
run_id="capsule-g6-$(date +%Y%m%d%H%M%S)-$$"
temporary_root=${TMPDIR:-/tmp}
temporary_root=${temporary_root%/}
fixture=$(mktemp -d "$temporary_root/$run_id.XXXXXX")
run_root="$fixture/$run_id"
app_root="$run_root/app-root"
logs="$run_root/logs"
context="$run_root/build-context"
registry="$run_root/registry"
port_file="$run_root/registry-port"
evidence="$run_root/evidence"
source_root="$HOME/Library/Application Support/com.apple.container"
registry_pid=
test_finished=0
original_status=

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
  if [ -f "$source_root/state.json" ]; then
    cp "$source_root/state.json" "$destination/state.json"
  fi
  find "$source_root/containers" -mindepth 1 -maxdepth 1 -type d -print 2>/dev/null \
    | LC_ALL=C sort > "$destination/container-paths.txt" || true
  find "$source_root" -type f -print0 2>/dev/null \
    | LC_ALL=C sort -z \
    | xargs -0 stat -f '%N|%z|%m' > "$destination/file-inventory.txt" || true
}

cleanup() {
  set +e
  /usr/local/bin/container system stop >/dev/null 2>&1
  if [ "$original_status" = "running" ]; then
    /usr/local/bin/container system start --disable-kernel-install --timeout 120 \
      >/dev/null 2>&1
  fi
  if [ -n "$registry_pid" ]; then
    kill "$registry_pid" >/dev/null 2>&1
    wait "$registry_pid" >/dev/null 2>&1
  fi
  if [ "$test_finished" -eq 1 ]; then
    rm -rf "$fixture"
  else
    echo "Gate 6 failure evidence retained at $run_root" >&2
  fi
}
trap cleanup EXIT INT TERM

if [ ! -x /usr/local/bin/container ]; then
  echo "Apple container CLI 1.1.0 is required" >&2
  exit 1
fi

mkdir -p "$run_root" "$logs" "$context" "$registry" "$evidence/before"
snapshot_real "$evidence/before"
original_status=$(plutil -extract status raw "$evidence/before/status.json")
if [ "$original_status" = "running" ]; then
  echo "Gate 6 harness requires the original service to be stopped or unregistered" >&2
  exit 1
fi

cp -cR "$source_root" "$app_root"
rm -rf \
  "$app_root/apiserver" \
  "$app_root/containers" \
  "$app_root/networks" \
  "$app_root/volumes" \
  "$app_root/builder"
mkdir -p "$app_root/containers" "$app_root/builder"
printf '%s\n' 'FROM alpine:3.22' 'CMD ["sleep", "300"]' \
  > "$context/Dockerfile"

python3 "$root/Tests/Integration/local-registry-fixture.py" \
  "$registry" "$port_file" > "$run_root/registry.log" 2>&1 &
registry_pid=$!
attempt=0
while [ ! -s "$port_file" ]; do
  attempt=$((attempt + 1))
  if ! kill -0 "$registry_pid" >/dev/null 2>&1; then
    cat "$run_root/registry.log" >&2
    exit 1
  fi
  if [ "$attempt" -ge 100 ]; then
    echo "Loopback OCI registry did not start" >&2
    exit 1
  fi
  sleep 0.1
done
registry_port=$(cat "$port_file")

cd "$root"
if ! CAPSULE_GATE6_REAL_INTEGRATION=1 \
  CAPSULE_GATE6_ROOT="$run_root" \
  CAPSULE_GATE6_RUN_ID="$run_id" \
  CAPSULE_GATE6_REGISTRY_PORT="$registry_port" \
  swift test --filter AppleContainerGate6RealIntegrationTests \
  > "$evidence/test.log" 2>&1; then
  cat "$evidence/test.log" >&2
  exit 1
fi
cat "$evidence/test.log"

mkdir -p "$evidence/after"
snapshot_real "$evidence/after"
diff -ru "$evidence/before" "$evidence/after"
test "$(plutil -extract status raw "$evidence/after/status.json")" = "$original_status"
if find "$app_root/containers" -mindepth 1 -maxdepth 1 -type d -name "*$run_id*" \
  -print -quit | grep . >/dev/null 2>&1; then
  echo "Run-scoped container residue remains" >&2
  exit 1
fi
if grep -q "$run_id" "$app_root/state.json"; then
  echo "Run-scoped image residue remains" >&2
  exit 1
fi
test -s "$registry/inventory.json"

test_finished=1
echo "PASS gate6-real-protected-inventory-unchanged"
echo "PASS gate6-real-service-state-restored"
echo "PASS gate6-real-zero-run-scoped-residue"
echo "PASS gate6-real-controlled-integration"
