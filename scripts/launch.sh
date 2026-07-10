#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}
app="$root/build/Hostlight.app"

if [ ! -x "$app/Contents/MacOS/Hostlight" ]; then
  "$root/scripts/package-app.sh" >/dev/null
fi

if [ "${1:-}" = "--verify" ]; then
  data_dir=$(mktemp -d "${TMPDIR:-/tmp}/hostlight-launch.XXXXXX")
  log_file="$data_dir/launch.log"
  cleanup() {
    if [ -n "${pid:-}" ]; then
      kill "$pid" >/dev/null 2>&1 || true
      wait "$pid" >/dev/null 2>&1 || true
    fi
    rm -rf "$data_dir"
  }
  trap cleanup EXIT INT TERM
  HOSTLIGHT_DATA_DIR="$data_dir/data" "$app/Contents/MacOS/Hostlight" >"$log_file" 2>&1 &
  pid=$!
  sleep 3
  if ! kill -0 "$pid" >/dev/null 2>&1; then
    sed -n '1,160p' "$log_file" >&2
    exit 1
  fi
  echo "PASS app-launch"
  exit 0
fi

if [ -n "${HOSTLIGHT_DATA_DIR:-}" ]; then
  open -n --env "HOSTLIGHT_DATA_DIR=$HOSTLIGHT_DATA_DIR" "$app"
else
  open -n "$app"
fi
