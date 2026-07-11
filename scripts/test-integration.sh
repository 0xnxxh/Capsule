#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
fixture=$(mktemp -d "${TMPDIR:-/tmp}/capsule-integration.XXXXXX")
run_id=$$
mode=${1:-}
ssh_container=capsule-product-ssh-test-$run_id
blackhole_container=capsule-product-ssh-blackhole-$run_id
rejected_pty_container=capsule-product-ssh-rejected-pty-$run_id
image=capsule-ssh-test:$run_id
port=22223
blackhole_port=22225
unavailable_port=22226
rejected_pty_port=22227
benchmark_port_start=22300
benchmark_host_count=20
started_service=0

cleanup_container() {
  container delete --force "$1" >/dev/null 2>&1 || true
}

cleanup() {
  cleanup_container "$ssh_container"
  cleanup_container "$blackhole_container"
  cleanup_container "$rejected_pty_container"
  container image delete --force "$image" >/dev/null 2>&1 || true
  if [ "$started_service" -eq 1 ]; then
    container system stop >/dev/null 2>&1 || true
  fi
  rm -rf "$fixture"
}
trap cleanup EXIT INT TERM

if ! command -v container >/dev/null 2>&1; then
  echo "Apple container CLI is required for integration tests" >&2
  exit 1
fi

if ! container system status >/dev/null 2>&1; then
  started_service=1
  container system start --enable-kernel-install --timeout 120 >/dev/null
fi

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
mkdir -p "$fixture/container-input"
cp "$fixture/password" "$fixture/authorized_keys" "$fixture/container-input/"
chmod 700 "$fixture/container-input"
chmod 600 "$fixture/container-input/password" "$fixture/container-input/authorized_keys"

container build \
  --file "$root/Tests/Integration/ssh-test-host/Containerfile" \
  --tag "$image" \
  --progress plain \
  "$root/Tests/Integration/ssh-test-host" >/dev/null

start_host() {
  cleanup_container "$ssh_container"
  set -- --detach --name "$ssh_container" --publish "127.0.0.1:${port}:22"
  benchmark_index=0
  while [ "$benchmark_index" -lt "$benchmark_host_count" ]; do
    benchmark_port=$((benchmark_port_start + benchmark_index))
    set -- "$@" --publish "127.0.0.1:${benchmark_port}:22"
    benchmark_index=$((benchmark_index + 1))
  done
  container run "$@" \
    --mount "type=bind,source=$fixture/container-input,target=/run/capsule,readonly" \
    "$image" >/dev/null

  cleanup_container "$blackhole_container"
  container run --detach \
    --name "$blackhole_container" \
    --publish "127.0.0.1:${blackhole_port}:22" \
    --entrypoint sh \
    "$image" -c "socat TCP-LISTEN:22,fork,reuseaddr EXEC:'sleep 30'" >/dev/null

  cleanup_container "$rejected_pty_container"
  container run --detach \
    --name "$rejected_pty_container" \
    --publish "127.0.0.1:${rejected_pty_port}:22" \
    --env CAPSULE_SSH_PERMIT_TTY=no \
    --mount "type=bind,source=$fixture/container-input,target=/run/capsule,readonly" \
    "$image" >/dev/null

  attempt=0
  until nc -z 127.0.0.1 "$port" >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 100 ]; then
      container logs "$ssh_container" >&2 || true
      echo "Apple container SSH fixture did not become ready" >&2
      exit 1
    fi
    sleep 0.1
  done

  attempt=0
  until nc -z 127.0.0.1 "$rejected_pty_port" >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 100 ]; then
      container logs "$rejected_pty_container" >&2 || true
      echo "Apple container rejected-PTY fixture did not become ready" >&2
      exit 1
    fi
    sleep 0.1
  done
}

run_test() {
  filter=$1
  CAPSULE_SSH_HOST=127.0.0.1 \
  CAPSULE_SSH_PORT=$port \
  CAPSULE_SSH_BENCHMARK_PORT_START=$benchmark_port_start \
  CAPSULE_SSH_BLACKHOLE_PORT=$blackhole_port \
  CAPSULE_SSH_REJECTED_PTY_PORT=$rejected_pty_port \
  CAPSULE_SSH_UNAVAILABLE_PORT=$unavailable_port \
  CAPSULE_SSH_CONTAINER_NAME=$ssh_container \
  CAPSULE_SSH_PASSWORD_PATH="$fixture/password" \
  CAPSULE_SSH_KEY_PATH="$fixture/id_ed25519" \
  CAPSULE_SSH_PROTECTED_KEY_PATH="$fixture/id_ed25519_protected" \
  CAPSULE_SSH_PASSPHRASE_PATH="$fixture/passphrase" \
  CAPSULE_INTEGRATION_STATE_DIR="$fixture/state" \
  CAPSULE_APT_CONFIRMATION=controlled-fixture-only \
    swift test --filter "$filter"
}

run_benchmark() {
  commit=$(git describe --always --dirty)
  macos=$(sw_vers -productVersion)
  architecture=$(uname -m)
  swift_version=$(swift --version | head -n 1)
  xcode_version=$(xcodebuild -version | tr '\n' ' ')
  container_version=$(container --version 2>&1 | head -n 1)
  CAPSULE_BENCHMARK_COMMIT="$commit" \
  CAPSULE_BENCHMARK_MACOS="$macos" \
  CAPSULE_BENCHMARK_ARCH="$architecture" \
  CAPSULE_BENCHMARK_SWIFT="$swift_version" \
  CAPSULE_BENCHMARK_XCODE="$xcode_version" \
  CAPSULE_BENCHMARK_CONTAINER="$container_version" \
    run_test SSHBenchmarkTests/testTwentyHostBenchmark
}

cd "$root"
start_host
if [ "$mode" = "--benchmark" ]; then
  run_benchmark
elif [ "$mode" = "--terminal" ]; then
  run_test SSHTerminalIntegrationTests/testPTYRoundTripResizeUTF8ControlExitAndCleanup
  run_test SSHTerminalIntegrationTests/testTrustAuthenticationTransportAndCancellationCleanup
  run_test SSHTerminalIntegrationTests/testUnsavedProtectedKeyPassphraseResumesSameRequest
  run_test SSHTerminalResilienceIntegrationTests/testHandshakeTimeoutCoversBlackholeAndCleansUp
  run_test SSHTerminalResilienceIntegrationTests/testLargeOutputBackpressureAndCleanup
  run_test SSHTerminalResilienceIntegrationTests/testInactivityWatchdogFailsAndCleansUp
  run_test SSHTerminalResilienceIntegrationTests/testPTYRejectionNeverPublishesActiveSession
  run_test SSHTerminalResilienceIntegrationTests/testControlledNetworkDisconnectIsDistinctAndCleansUp
elif [ -z "$mode" ]; then
  run_test SSHIntegrationTests/testAuthenticationMatrixAndCaptureKnownHost
  run_test SSHIntegrationTests/testTimeoutAndCancellationAreExplicit
  run_test RemoteCommandIntegrationTests/testStructuredOutputNonZeroAuthenticationTrustAndLimit
  run_test RemoteCommandIntegrationTests/testUnsavedProtectedKeyPassphraseExecutesAndCleansUp
  run_test RemoteCommandIntegrationTests/testTimeoutAndActiveCancellationCleanup
  run_test RemoteCommandIntegrationTests/testConfirmedControlledAptUpdateSuccessNonZeroAndCancellation
  run_test SSHTerminalIntegrationTests/testPTYRoundTripResizeUTF8ControlExitAndCleanup
  run_test SSHTerminalIntegrationTests/testTrustAuthenticationTransportAndCancellationCleanup
  run_test SSHTerminalIntegrationTests/testUnsavedProtectedKeyPassphraseResumesSameRequest
  run_test SSHTerminalResilienceIntegrationTests/testHandshakeTimeoutCoversBlackholeAndCleansUp
  run_test SSHTerminalResilienceIntegrationTests/testLargeOutputBackpressureAndCleanup
  run_test SSHTerminalResilienceIntegrationTests/testInactivityWatchdogFailsAndCleansUp
  run_test SSHTerminalResilienceIntegrationTests/testPTYRejectionNeverPublishesActiveSession
  run_test SSHTerminalResilienceIntegrationTests/testControlledNetworkDisconnectIsDistinctAndCleansUp
  start_host
  run_test SSHIntegrationTests/testChangedHostIsBlockedAndLastKnownSnapshotSurvives
else
  echo "usage: scripts/test-integration.sh [--benchmark|--terminal]" >&2
  exit 2
fi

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
