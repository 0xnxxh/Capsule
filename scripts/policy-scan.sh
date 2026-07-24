#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
cd "$root"

if rg -n "NSWindow|NSHosting|private API" Sources; then
  echo "prohibited broad AppKit or private API reference found" >&2
  exit 1
fi

appkit_hits=$(rg -l "import AppKit|NSViewRepresentable|NSApplicationDelegate" Sources || true)
if [ -n "$appkit_hits" ]; then
  unexpected=$(printf '%s\n' "$appkit_hits" | rg -v \
    "Sources/CapsuleApp/(TerminalView|TerminalSystemHandoff|CapsuleApp)\.swift" || true)
  if [ -n "$unexpected" ]; then
    printf '%s\n' "$unexpected" >&2
    echo "AppKit use escaped the approved Terminal bridge files" >&2
    exit 1
  fi
fi

if rg -n "SecItem|kSecClass|Security\.framework|ssh-agent|SSH_AUTH_SOCK" Sources Package.swift; then
  echo "prohibited Keychain or ssh-agent dependency found" >&2
  exit 1
fi

if rg -n "SFTP|Embedded Terminal" Sources; then
  echo "future-gate UI or implementation found in product source" >&2
  exit 1
fi

mutation_hits=$(rg -l \
  "docker (container )?(start|stop|restart|rm|remove|kill|exec|run|create|pull|push)|docker image (rm|remove|pull|push|tag|prune)|docker compose (up|down|start|stop|restart|rm|run|exec|pull|push|build|logs)" \
  Sources || true)
if [ -n "$mutation_hits" ]; then
  unexpected=$(printf '%s\n' "$mutation_hits" | rg -v \
    "Sources/CapsuleCore/RemoteDockerMutationAdapter\.swift" || true)
  if [ -n "$unexpected" ]; then
    printf '%s\n' "$unexpected" >&2
    echo "Docker mutation escaped the typed adapter path" >&2
    exit 1
  fi
fi

if rg -n \
  "DOCKER_HOST|tcp://|sudo docker|chmod .*docker\.sock|usermod .*docker" \
  Sources; then
  echo "Prohibited Docker transport or permission workaround found" >&2
  exit 1
fi

if rg -n "EXECUTION-SECRET-CANARY|ONE-TIME-PASSPHRASE-CANARY|SECRET-CANARY" \
  Sources Resources; then
  echo "Gate 1 execution secret canary found in product source or resources" >&2
  exit 1
fi

if git grep -n "BEGIN OPENSSH PRIVATE KEY" -- Sources Tests Resources Package.swift Package.resolved; then
  echo "private key material found in tracked product files" >&2
  exit 1
fi

if ! rg -q 'sparkle-project/Sparkle", exact: "2\.9\.3"' Package.swift \
  || ! rg -q 'https://github\.com/0xnxxh/Capsule/releases/latest/download/appcast\.xml' Resources/Info.plist \
  || rg -q 'SPARKLE_PUBLIC_KEY_PLACEHOLDER' Resources/Info.plist; then
  echo "Sparkle dependency, feed, or public key contract is invalid" >&2
  exit 1
fi

if git ls-files --error-unmatch sparkle_private_key >/dev/null 2>&1; then
  echo "Sparkle private key must not be tracked" >&2
  exit 1
fi

if {
  git diff --no-ext-diff --unified=0 -- . ':(exclude)scripts/policy-scan.sh'
  git diff --cached --no-ext-diff --unified=0 -- \
    . ':(exclude)scripts/policy-scan.sh'
} \
  | rg -n '^\+[^+].*(BEGIN OPENSSH PRIVATE KEY|AKIA[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9_]{20,})'; then
  echo "likely secret material found in git diff" >&2
  exit 1
fi

echo "PASS source-policy-scan"
echo "PASS git-diff-secret-scan"
