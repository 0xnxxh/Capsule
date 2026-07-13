#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
mode=${1:-}

usage() {
  cat <<'EOF'
usage: scripts/test-integration.sh <mode>

Controlled modes:
  --ssh                     SSH, trust, probe, and Remote Command
  --terminal                Interactive SSH Terminal resilience
  --docker                  Docker 24/27 and Compose 2.24/2.32
  --benchmark               20-Host SSH refresh benchmark
  --apple-runtime           Apple runtime update fixture parity
  --local-runtime-core      Local system/container/image matrix
  --local-runtime-resources Local volume/network/registry matrix
  --local-runtime-ui        Packaged Local Runtime UI parity
  --all-remote              SSH, Command, Terminal, and Docker matrix

Every mode uses controlled fixtures and may change local Apple container service state
temporarily. Read docs/qa/00-verification.md before running.
EOF
}

case "$mode" in
  --help|-h)
    usage
    exit 0
    ;;
  --local-runtime-core)
    exec "$root/scripts/integration/local-runtime-core.sh"
    ;;
  --local-runtime-resources)
    exec "$root/scripts/integration/local-runtime-resources.sh"
    ;;
  --local-runtime-ui)
    exec "$root/scripts/integration/local-runtime-ui.sh"
    ;;
  --ssh|--terminal|--docker|--benchmark|--apple-runtime|--all-remote)
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

fixture=$(mktemp -d "${TMPDIR:-/tmp}/capsule-integration.XXXXXX")
run_id=$$
docker_run_id=g4-$run_id

snapshot_apple_runtime() {
  destination=$1
  mkdir -p "$destination"
  container system version --format json > "$destination/version.json"
  status_code=0
  container system status --format json > "$destination/status.json" || status_code=$?
  if [ "$status_code" -ne 0 ] && [ "$status_code" -ne 1 ]; then
    echo "Apple container status snapshot failed with $status_code" >&2
    exit 1
  fi
  printf '%s\n' "$status_code" > "$destination/status-code"
  /usr/sbin/pkgutil --pkg-info-plist com.apple.container-installer \
    > "$destination/receipt.plist"
  stat -f '%d:%i:%z:%m' /usr/local/bin/container > "$destination/binary.identity"
}

if [ "$mode" = "--apple-runtime" ]; then
  trap 'rm -rf "$fixture"' EXIT INT TERM
  if ! command -v container >/dev/null 2>&1; then
    echo "Apple container CLI is required for read-only parity evidence" >&2
    exit 1
  fi
  before="$fixture/real-before"
  after="$fixture/real-after"
  fixture_root="$fixture/apple-runtime"
  mkdir -p "$fixture_root"
  snapshot_apple_runtime "$before"
  swift build --product CapsuleAppleRuntimeFixture >/dev/null
  fixture_binary="$(swift build --show-bin-path)/CapsuleAppleRuntimeFixture"
  CAPSULE_APPLE_RUNTIME_INTEGRATION=1 \
  CAPSULE_APPLE_RUNTIME_ROOT="$fixture_root" \
  CAPSULE_APPLE_RUNTIME_FIXTURE_BINARY="$fixture_binary" \
    swift test --filter AppleRuntimeUpdateIntegrationTests
  snapshot_apple_runtime "$after"
  diff -ru "$before" "$after"
  if find "$fixture_root" -mindepth 1 -print -quit | grep . >/dev/null 2>&1; then
    echo "Apple runtime fixture residue remains" >&2
    exit 1
  fi
  echo "PASS apple-runtime-real-state-unchanged"
  echo "PASS apple-runtime-integration"
  exit 0
fi

ssh_container=capsule-product-ssh-test-$run_id
blackhole_container=capsule-product-ssh-blackhole-$run_id
rejected_pty_container=capsule-product-ssh-rejected-pty-$run_id
image=capsule-ssh-test:$run_id
docker_24_container=capsule-product-docker-24-$run_id
docker_24_stopped_container=capsule-product-docker-24-stopped-$run_id
docker_27_container=capsule-product-docker-27-$run_id
docker_27_stopped_container=capsule-product-docker-27-stopped-$run_id
docker_24_image=capsule-docker-test-24:$run_id
docker_27_image=capsule-docker-test-27:$run_id
port=22223
blackhole_port=22225
unavailable_port=22226
rejected_pty_port=22227
docker_port_base=$((30000 + run_id % 8000))
docker_24_port=$docker_port_base
docker_24_stopped_port=$((docker_port_base + 1))
docker_27_port=$((docker_port_base + 2))
docker_27_stopped_port=$((docker_port_base + 3))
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
  cleanup_container "$docker_24_container"
  cleanup_container "$docker_24_stopped_container"
  cleanup_container "$docker_27_container"
  cleanup_container "$docker_27_stopped_container"
  container image delete --force "$image" >/dev/null 2>&1 || true
  container image delete --force "$docker_24_image" >/dev/null 2>&1 || true
  container image delete --force "$docker_27_image" >/dev/null 2>&1 || true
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
  container system start --disable-kernel-install --timeout 120 >/dev/null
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

wait_for_port() {
  fixture_name=$1
  fixture_port=$2
  attempt=0
  consecutive=0
  while [ "$consecutive" -lt 5 ]; do
    attempt=$((attempt + 1))
    if nc -z 127.0.0.1 "$fixture_port" >/dev/null 2>&1; then
      consecutive=$((consecutive + 1))
    else
      consecutive=0
    fi
    if [ "$attempt" -ge 300 ]; then
      container logs "$fixture_name" >&2 || true
      echo "Apple container fixture $fixture_name did not become ready" >&2
      exit 1
    fi
    sleep 0.1
  done
}

wait_for_docker_fixture() {
  fixture_name=$1
  fixture_port=$2
  wait_for_port "$fixture_name" "$fixture_port"
  attempt=0
  until container exec "$fixture_name" docker info >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 300 ]; then
      container logs "$fixture_name" >&2 || true
      container exec "$fixture_name" \
        tail -n 100 /var/log/capsule-dockerd.log >&2 || true
      echo "Docker fixture $fixture_name lost daemon readiness" >&2
      exit 1
    fi
    sleep 0.1
  done
}

run_docker_lane() {
  lane=$1
  docker_version=$2
  compose_version=$3
  compose_sha256=$4
  docker_image=$5
  docker_container=$6
  stopped_container=$7
  docker_port=$8
  stopped_port=$9

  container build \
    --build-arg "DOCKER_VERSION=$docker_version" \
    --build-arg "COMPOSE_VERSION=$compose_version" \
    --build-arg "COMPOSE_SHA256=$compose_sha256" \
    --file "$root/Tests/Integration/docker-test-host/Containerfile" \
    --tag "$docker_image" \
    --progress plain \
    "$root/Tests/Integration/docker-test-host" >/dev/null

  cleanup_container "$docker_container"
  container run --detach \
    --name "$docker_container" \
    --cap-add ALL \
    --env "CAPSULE_DOCKER_RUN_ID=$docker_run_id" \
    --publish "127.0.0.1:${docker_port}:22" \
    --mount "type=bind,source=$fixture/container-input,target=/run/capsule,readonly" \
    "$docker_image" >/dev/null

  cleanup_container "$stopped_container"
  container run --detach \
    --name "$stopped_container" \
    --cap-add ALL \
    --env CAPSULE_DOCKER_START_DAEMON=no \
    --env "CAPSULE_DOCKER_RUN_ID=$docker_run_id" \
    --publish "127.0.0.1:${stopped_port}:22" \
    --mount "type=bind,source=$fixture/container-input,target=/run/capsule,readonly" \
    "$docker_image" >/dev/null

  wait_for_port "$docker_container" "$docker_port"
  wait_for_port "$stopped_container" "$stopped_port"
  attempt=0
  until container exec "$docker_container" \
    test -f /run/capsule-docker-ready >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 300 ]; then
      container logs "$docker_container" >&2 || true
      container exec "$docker_container" \
        tail -n 100 /var/log/capsule-dockerd.log >&2 || true
      echo "Docker fixture $docker_container was not seeded" >&2
      exit 1
    fi
    sleep 0.1
  done
  wait_for_port "$docker_container" "$docker_port"
  wait_for_port "$stopped_container" "$stopped_port"
  container exec "$docker_container" docker info >/dev/null
  actual_compose=$(container exec "$docker_container" docker compose version --short)
  if [ "$actual_compose" != "$compose_version" ]; then
    echo "expected Compose $compose_version, got $actual_compose" >&2
    exit 1
  fi
  capability_evidence="$fixture/state/docker-capability-$lane.txt"
  {
    container exec "$docker_container" docker --version
    container exec "$docker_container" docker version --format '{{json .Server}}'
    container exec "$docker_container" docker compose version --format json
    for command in \
      'docker container start --help' \
      'docker container stop --help' \
      'docker container restart --help' \
      'docker container kill --help' \
      'docker container rm --help' \
      'docker container exec --help' \
      'docker image pull --help' \
      'docker image tag --help' \
      'docker image rm --help' \
      'docker image prune --help' \
      'docker compose pull --help' \
      'docker compose up --help' \
      'docker compose down --help' \
      'docker compose start --help' \
      'docker compose stop --help' \
      'docker compose restart --help' \
      'docker compose logs --help'
    do
      printf '\n## %s\n' "$command"
      container exec "$docker_container" sh -c "$command"
    done
  } > "$capability_evidence"
  test -s "$capability_evidence"
  prefix=$(container exec "$docker_container" /opt/capsule/fixture-control prefix)
  if [ "$prefix" != "capsule-$docker_run_id" ]; then
    echo "Docker fixture prefix mismatch: $prefix" >&2
    exit 1
  fi
  if ! container exec "$docker_container" /opt/capsule/fixture-control inventory \
    | grep -F "$prefix" >/dev/null; then
    echo "Docker fixture has no run-scoped inventory" >&2
    exit 1
  fi

  CAPSULE_DOCKER_LANE=$lane \
  CAPSULE_DOCKER_RUN_ID=$docker_run_id \
  CAPSULE_DOCKER_SSH_PORT=$docker_port \
  CAPSULE_DOCKER_STOPPED_SSH_PORT=$stopped_port \
  CAPSULE_DOCKER_EXPECTED_VERSION=$docker_version \
  CAPSULE_COMPOSE_EXPECTED_VERSION=$compose_version \
    run_test RemoteDockerIntegrationTests
  CAPSULE_DOCKER_LANE=$lane \
  CAPSULE_DOCKER_RUN_ID=$docker_run_id \
  CAPSULE_DOCKER_SSH_PORT=$docker_port \
  CAPSULE_DOCKER_STOPPED_SSH_PORT=$stopped_port \
  CAPSULE_DOCKER_EXPECTED_VERSION=$docker_version \
  CAPSULE_COMPOSE_EXPECTED_VERSION=$compose_version \
    run_test RemoteDockerAppIntegrationTests
  for mutation_test in \
    testCancellationReportsUnknownAndRefreshesTruth \
    testComposeMutationParityLogsAndVolumeLoss \
    testContainerMutationParityAndPostRefreshTruth \
    testImageMutationParityAndPruneImpact \
    testPostRefreshFailureAndMalformedOutputStayUnconfirmed \
    testTimeoutAndLargeOutputAreUnknownWithSafeRefresh
  do
    container exec "$docker_container" /opt/capsule/fixture-control reset
    wait_for_docker_fixture "$docker_container" "$docker_port"
    CAPSULE_DOCKER_LANE=$lane \
    CAPSULE_DOCKER_RUN_ID=$docker_run_id \
    CAPSULE_DOCKER_SSH_PORT=$docker_port \
    CAPSULE_DOCKER_STOPPED_SSH_PORT=$stopped_port \
    CAPSULE_DOCKER_EXPECTED_VERSION=$docker_version \
    CAPSULE_COMPOSE_EXPECTED_VERSION=$compose_version \
      run_test "RemoteDockerMutationIntegrationTests/$mutation_test"
  done
  container exec "$docker_container" /opt/capsule/fixture-control cleanup
  container exec "$docker_container" /opt/capsule/fixture-control assert-empty

  cleanup_container "$docker_container"
  cleanup_container "$stopped_container"
}

run_docker_matrix() {
  run_docker_lane \
    docker-24-compose-2.24 \
    24.0.9 \
    2.24.7 \
    86fa6982c55e1bb741ac71ebbbb78c715224eeb46a820364ec6075cf87047d53 \
    "$docker_24_image" \
    "$docker_24_container" \
    "$docker_24_stopped_container" \
    "$docker_24_port" \
    "$docker_24_stopped_port"
  run_docker_lane \
    docker-27-compose-2.32 \
    27.5.1 \
    2.32.4 \
    0c4591cf3b1ed039adcd803dbbeddf757375fc08c11245b0154135f838495a2f \
    "$docker_27_image" \
    "$docker_27_container" \
    "$docker_27_stopped_container" \
    "$docker_27_port" \
    "$docker_27_stopped_port"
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
elif [ "$mode" = "--docker" ]; then
  run_docker_matrix
elif [ "$mode" = "--terminal" ]; then
  run_test SSHTerminalIntegrationTests/testPTYRoundTripResizeUTF8ControlExitAndCleanup
  run_test SSHTerminalIntegrationTests/testTrustAuthenticationTransportAndCancellationCleanup
  run_test SSHTerminalIntegrationTests/testUnsavedProtectedKeyPassphraseResumesSameRequest
  run_test SSHTerminalResilienceIntegrationTests/testHandshakeTimeoutCoversBlackholeAndCleansUp
  run_test SSHTerminalResilienceIntegrationTests/testLargeOutputBackpressureAndCleanup
  run_test SSHTerminalResilienceIntegrationTests/testInactivityWatchdogFailsAndCleansUp
  run_test SSHTerminalResilienceIntegrationTests/testPTYRejectionNeverPublishesActiveSession
  run_test SSHTerminalResilienceIntegrationTests/testControlledNetworkDisconnectIsDistinctAndCleansUp
elif [ "$mode" = "--ssh" ]; then
  run_test SSHIntegrationTests/testAuthenticationMatrixAndCaptureKnownHost
  run_test SSHIntegrationTests/testTimeoutAndCancellationAreExplicit
  run_test RemoteCommandIntegrationTests/testStructuredOutputNonZeroAuthenticationTrustAndLimit
  run_test RemoteCommandIntegrationTests/testUnsavedProtectedKeyPassphraseExecutesAndCleansUp
  run_test RemoteCommandIntegrationTests/testTimeoutAndActiveCancellationCleanup
  run_test RemoteCommandIntegrationTests/testConfirmedControlledAptUpdateSuccessNonZeroAndCancellation
  run_test SSHIntegrationTests/testChangedHostIsBlockedAndLastKnownSnapshotSurvives
elif [ "$mode" = "--all-remote" ]; then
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
  run_docker_matrix
  start_host
  run_test SSHIntegrationTests/testChangedHostIsBlockedAndLastKnownSnapshotSurvives
else
  usage >&2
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
