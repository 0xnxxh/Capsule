#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
app="$root/build/Capsule.app"
mode=${1:-run}
app_name=Capsule
bundle_id=io.capsule.app

rebuild_app() {
  pkill -x "$app_name" >/dev/null 2>&1 || true
  "$root/scripts/package-app.sh" >/dev/null
}

ensure_app() {
  if [ ! -x "$app/Contents/MacOS/Capsule" ]; then
    "$root/scripts/package-app.sh" >/dev/null
  fi
}

open_app() {
  if [ -n "${CAPSULE_DATA_DIR:-}" ]; then
    open -n --env "CAPSULE_DATA_DIR=$CAPSULE_DATA_DIR" "$app"
  else
    open -n "$app"
  fi
}

verify_launch() {
  ensure_app
  data_dir=$(mktemp -d "${TMPDIR:-/tmp}/capsule-launch.XXXXXX")
  log_file="$data_dir/launch.log"
  pid=
  cleanup() {
    if [ -n "$pid" ]; then
      kill "$pid" >/dev/null 2>&1 || true
      wait "$pid" >/dev/null 2>&1 || true
    fi
    rm -rf "$data_dir"
  }
  trap cleanup EXIT INT TERM
  CAPSULE_DATA_DIR="$data_dir/data" "$app/Contents/MacOS/Capsule" >"$log_file" 2>&1 &
  pid=$!
  sleep 3
  if ! kill -0 "$pid" >/dev/null 2>&1; then
    sed -n '1,160p' "$log_file" >&2
    exit 1
  fi
  echo "PASS app-launch"
}

case "$mode" in
  run)
    ensure_app
    open_app
    ;;
  --rebuild|rebuild)
    rebuild_app
    open_app
    ;;
  --debug|debug)
    rebuild_app
    lldb -- "$app/Contents/MacOS/Capsule"
    ;;
  --logs|logs)
    rebuild_app
    open_app
    /usr/bin/log stream --info --style compact \
      --predicate "process == \"$app_name\""
    ;;
  --telemetry|telemetry)
    rebuild_app
    open_app
    /usr/bin/log stream --info --style compact \
      --predicate "subsystem == \"$bundle_id\""
    ;;
  --verify|verify)
    verify_launch
    ;;
  --help|-h)
    echo "usage: scripts/launch.sh [run|--rebuild|--debug|--logs|--telemetry|--verify]"
    ;;
  *)
    echo "usage: scripts/launch.sh [run|--rebuild|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
