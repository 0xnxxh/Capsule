#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SPARKLE_DIR="$ROOT_DIR/.build/artifacts/sparkle/Sparkle"

if [[ ! -x "$SPARKLE_DIR/bin/generate_appcast" ]]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-beta.app/Contents/Developer}"
  "$(xcrun --find swift)" package resolve >/dev/null
fi

if [[ ! -x "$SPARKLE_DIR/bin/generate_appcast" ]]; then
  echo "Sparkle release tools are unavailable at $SPARKLE_DIR" >&2
  exit 1
fi

echo "$SPARKLE_DIR"
