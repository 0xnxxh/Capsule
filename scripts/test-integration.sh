#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
fixture=$(mktemp -d "${TMPDIR:-/tmp}/hostlight-integration.XXXXXX")
container=hostlight-product-ssh-test
blackhole_container=hostlight-product-ssh-blackhole
image=hostlight-ssh-test:local
port=22223
blackhole_port=22225

cleanup() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  docker rm -f "$blackhole_container" >/dev/null 2>&1 || true
  rm -rf "$fixture"
}
trap cleanup EXIT INT TERM

password=$(openssl rand -hex 24)
passphrase=$(openssl rand -hex 24)
printf '%s' "$password" > "$fixture/password"
printf '%s' "$passphrase" > "$fixture/passphrase"
chmod 600 "$fixture/password" "$fixture/passphrase"
ssh-keygen -q -t ed25519 -N '' -f "$fixture/id_ed25519" >/dev/null
ssh-keygen -q -t ed25519 -N "$passphrase" -f "$fixture/id_ed25519_protected" >/dev/null
cat "$fixture/id_ed25519.pub" "$fixture/id_ed25519_protected.pub" > "$fixture/authorized_keys"
chmod 600 "$fixture/authorized_keys"
mkdir -p "$fixture/state"

docker build -q -t "$image" "$root/Tests/Integration/ssh-test-host" >/dev/null

start_host() {
  docker rm -f "$container" >/dev/null 2>&1 || true
  docker run -d --rm \
    --name "$container" \
    -p "127.0.0.1:${port}:22" \
    -v "$fixture/password:/run/hostlight/password:ro" \
    -v "$fixture/authorized_keys:/run/hostlight/authorized_keys:ro" \
    "$image" >/dev/null
  docker rm -f "$blackhole_container" >/dev/null 2>&1 || true
  docker run -d --rm \
    --name "$blackhole_container" \
    -p "127.0.0.1:${blackhole_port}:22" \
    --entrypoint sh \
    "$image" -c "socat TCP-LISTEN:22,fork,reuseaddr EXEC:'sleep 30'" >/dev/null
  attempt=0
  until nc -z 127.0.0.1 "$port" >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    test "$attempt" -lt 50
    sleep 0.1
  done
}

run_test() {
  filter=$1
  HOSTLIGHT_SSH_HOST=127.0.0.1 \
  HOSTLIGHT_SSH_PORT=$port \
  HOSTLIGHT_SSH_BLACKHOLE_PORT=$blackhole_port \
  HOSTLIGHT_SSH_PASSWORD_PATH="$fixture/password" \
  HOSTLIGHT_SSH_KEY_PATH="$fixture/id_ed25519" \
  HOSTLIGHT_SSH_PROTECTED_KEY_PATH="$fixture/id_ed25519_protected" \
  HOSTLIGHT_SSH_PASSPHRASE_PATH="$fixture/passphrase" \
  HOSTLIGHT_INTEGRATION_STATE_DIR="$fixture/state" \
    swift test --filter "$filter"
}

cd "$root"
start_host
run_test SSHIntegrationTests/testAuthenticationMatrixAndCaptureKnownHost
run_test SSHIntegrationTests/testTimeoutAndCancellationAreExplicit
start_host
run_test SSHIntegrationTests/testChangedHostIsBlockedAndLastKnownSnapshotSurvives

if rg -l -F "$password" "$fixture/state" >/dev/null 2>&1; then
  echo "generated integration password leaked into business state" >&2
  exit 1
fi
if rg -l -F "$passphrase" "$fixture/state" >/dev/null 2>&1; then
  echo "generated integration passphrase leaked into business state" >&2
  exit 1
fi
if rg -l -F "BEGIN OPENSSH PRIVATE KEY" "$fixture/state" >/dev/null 2>&1; then
  echo "generated integration private key leaked into business state" >&2
  exit 1
fi
echo "PASS product-runtime-secret-isolation"
