#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
run_id="capsule-g7-$(date +%Y%m%d%H%M%S)-$$"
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
keychain="$run_root/$run_id.keychain-db"
keychain_snapshot="$evidence/keychain-before.json"
registry_secret_fifo="$run_root/registry-secret-input"
registry_account="$run_id-account"
keychain_signal="$run_root/keychain-authorization-ready"
keychain_ack="$run_root/keychain-authorization-complete"
source_root="$HOME/Library/Application Support/com.apple.container"
registry_pid=
test_pid=
keychain_configured=0
test_finished=0
original_status=

snapshot_runtime_identity() {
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

snapshot_real_inventory() {
  destination=$1
  mkdir -p "$destination"
  /usr/local/bin/container list --all --format json > "$destination/containers.raw.json"
  /usr/local/bin/container image list --format json --verbose > "$destination/images.raw.json"
  /usr/local/bin/container volume list --format json > "$destination/volumes.raw.json"
  /usr/local/bin/container network list --format json > "$destination/networks.raw.json"
  /usr/local/bin/container registry list --format json > "$destination/registries.raw.json"
  for name in containers images volumes networks registries; do
    python3 "$root/Tests/Integration/canonical-json.py" \
      "$destination/$name.raw.json" "$destination/$name.json"
    rm "$destination/$name.raw.json"
  done
}

restore_keychain() {
  if [ "$keychain_configured" -eq 1 ]; then
    python3 "$root/Tests/Integration/keychain-fixture.py" \
      restore "$keychain_snapshot" "$keychain"
    keychain_configured=0
  fi
}

cleanup() {
  status=$?
  set +e
  if [ -n "$test_pid" ] && kill -0 "$test_pid" >/dev/null 2>&1; then
    kill "$test_pid" >/dev/null 2>&1
    wait "$test_pid" >/dev/null 2>&1
  fi
  restore_keychain
  keychain_status=$?
  /usr/local/bin/container system stop >/dev/null 2>&1
  if [ "$original_status" = "running" ]; then
    /usr/local/bin/container system start --disable-kernel-install --timeout 120 \
      >/dev/null 2>&1
  fi
  if [ -n "$registry_pid" ]; then
    kill "$registry_pid" >/dev/null 2>&1
    wait "$registry_pid" >/dev/null 2>&1
  fi
  if [ "$test_finished" -eq 1 ] && [ "$status" -eq 0 ] && [ "$keychain_status" -eq 0 ]; then
    rm -rf "$fixture"
  else
    echo "Gate 7 failure evidence retained at $run_root" >&2
  fi
  if [ "$status" -eq 0 ] && [ "$keychain_status" -ne 0 ]; then
    exit "$keychain_status"
  fi
  exit "$status"
}
trap cleanup EXIT INT TERM

if [ ! -x /usr/local/bin/container ]; then
  echo "Apple container CLI 1.1.0 is required" >&2
  exit 1
fi

mkdir -p "$run_root" "$logs" "$registry" "$evidence/real-before" "$evidence/real-after"
chmod 700 "$run_root"
snapshot_runtime_identity "$evidence/identity-before"
original_status=$(plutil -extract status raw "$evidence/identity-before/status.json")

if [ "$original_status" != "running" ]; then
  /usr/local/bin/container system start --disable-kernel-install --timeout 120 >/dev/null
fi
snapshot_real_inventory "$evidence/real-before"
/usr/local/bin/container system stop >/dev/null

cp -cR "$source_root" "$app_root"
rm -rf \
  "$app_root/apiserver" \
  "$app_root/containers" \
  "$app_root/networks" \
  "$app_root/volumes" \
  "$app_root/builder"
mkdir -p "$app_root/containers" "$app_root/builder"
mkdir -p "$context"
printf '%s\n' 'FROM alpine:3.22' 'CMD ["sleep", "300"]' \
  > "$context/Dockerfile"

registry_secret=$(openssl rand -hex 32)
mkfifo "$registry_secret_fifo"
chmod 600 "$registry_secret_fifo"

(printf '%s' "$registry_secret" \
  | python3 "$root/Tests/Integration/local-registry-fixture.py" \
      "$registry" "$port_file" "$registry_account" -) \
  > "$run_root/registry.log" 2>&1 &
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

keychain_password=$(openssl rand -hex 24)
export CAPSULE_TEMP_KEYCHAIN_PASSWORD=$keychain_password
python3 "$root/Tests/Integration/keychain-fixture.py" \
  configure "$keychain_snapshot" "$keychain"
keychain_configured=1
unset CAPSULE_TEMP_KEYCHAIN_PASSWORD

cd "$root"
(printf '%s' "$registry_secret" > "$registry_secret_fifo") &
CAPSULE_GATE7_REAL_INTEGRATION=1 \
  CAPSULE_GATE7_ROOT="$run_root" \
  CAPSULE_GATE7_RUN_ID="$run_id" \
  CAPSULE_GATE7_REGISTRY_PORT="$registry_port" \
  CAPSULE_GATE7_REGISTRY_ACCOUNT="$registry_account" \
  CAPSULE_GATE7_REGISTRY_SECRET_PATH="$registry_secret_fifo" \
  CAPSULE_GATE7_KEYCHAIN_SIGNAL_PATH="$keychain_signal" \
  CAPSULE_GATE7_KEYCHAIN_ACK_PATH="$keychain_ack" \
  swift test --filter AppleContainerGate7RealIntegrationTests \
  > "$evidence/test.log" 2>&1 &
test_pid=$!
authorized=0
while kill -0 "$test_pid" >/dev/null 2>&1; do
  if [ "$authorized" -eq 0 ] \
    && [ -f "$keychain_signal" ]; then
    /usr/bin/security delete-internet-password \
      -a "$registry_account" \
      -s "$run_id.localhost:$registry_port" \
      -d com.apple.container.registry \
      "$keychain" >/dev/null
    printf '%s' "$registry_secret" \
      | python3 "$root/Tests/Integration/keychain-fixture.py" authorize \
          "$run_id.localhost:$registry_port" "$registry_account"
    touch "$keychain_ack"
    unset keychain_password
    authorized=1
  fi
  sleep 0.1
done
test_status=0
wait "$test_pid" || test_status=$?
test_pid=
if [ "$test_status" -ne 0 ]; then
  cat "$evidence/test.log" >&2
  exit 1
fi
cat "$evidence/test.log"

if printf '%s' "$registry_secret" \
  | grep -R -F -f - "$run_root/metadata.json" "$evidence/test.log" >/dev/null 2>&1; then
  echo "Registry secret leaked into persistent or fixture evidence" >&2
  exit 1
fi
unset registry_secret

restore_keychain

/usr/local/bin/container system start --disable-kernel-install --timeout 120 >/dev/null
snapshot_real_inventory "$evidence/real-after"
if [ "$original_status" != "running" ]; then
  /usr/local/bin/container system stop >/dev/null
fi

snapshot_runtime_identity "$evidence/identity-after"
diff -ru "$evidence/real-before" "$evidence/real-after"
diff -ru "$evidence/identity-before" "$evidence/identity-after"
test "$(plutil -extract status raw "$evidence/identity-after/status.json")" = "$original_status"

if find "$app_root/containers" "$app_root/volumes" "$app_root/networks" \
  -mindepth 1 -name "*$run_id*" -print -quit 2>/dev/null \
  | grep . >/dev/null 2>&1; then
  echo "Run-scoped fixture residue remains in isolated app-root" >&2
  exit 1
fi
if [ ! -s "$registry/inventory.json" ]; then
  echo "Loopback registry fixture did not record activity" >&2
  exit 1
fi

test_finished=1
echo "PASS gate7-real-protected-inventory-unchanged"
echo "PASS gate7-real-service-state-restored"
echo "PASS gate7-real-keychain-default-search-list-restored"
echo "PASS gate7-real-zero-run-scoped-residue"
echo "PASS gate7-real-controlled-integration"
