#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="Capsule"
BUNDLE_ID="io.capsule.app"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/build/Capsule.app"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true
"$ROOT_DIR/scripts/package-app.sh" >/dev/null

open_app() {
  if [[ -n "${CAPSULE_DATA_DIR:-}" ]]; then
    /usr/bin/open -n --env "CAPSULE_DATA_DIR=$CAPSULE_DATA_DIR" "$APP_BUNDLE"
  else
    /usr/bin/open -n "$APP_BUNDLE"
  fi
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BUNDLE/Contents/MacOS/Capsule"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 3
    pgrep -x "$APP_NAME" >/dev/null
    echo "PASS app-bundle-launch"
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
