#!/bin/sh
set -eu

test -r /run/capsule/password
test -r /run/capsule/authorized_keys

password=$(cat /run/capsule/password)
for user in root capsule denied oldversion unsupported malformed nocompose slow; do
  printf '%s:%s\n' "$user" "$password" | chpasswd
  home=$(getent passwd "$user" | cut -d: -f6)
  install -d -m 700 -o "$user" -g "$user" "$home/.ssh"
  install -m 600 -o "$user" -g "$user" \
    /run/capsule/authorized_keys "$home/.ssh/authorized_keys"
done
unset password
ssh-keygen -A >/dev/null

wait_for_docker() {
  attempt=0
  until docker info >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    if [ "$attempt" -ge 300 ]; then
      tail -n 100 /var/log/capsule-dockerd.log >&2 || true
      return 1
    fi
    sleep 0.1
  done
}

import_fixture_image() {
  rootfs=/tmp/capsule-rootfs
  rm -rf "$rootfs"
  mkdir -p "$rootfs/bin" "$rootfs/lib"
  cp /bin/busybox "$rootfs/bin/busybox"
  ln -s busybox "$rootfs/bin/sh"
  loader=$(find /lib -maxdepth 1 -name 'ld-musl-*.so.1' | head -n 1)
  cp "$loader" "$rootfs/lib/$(basename "$loader")"
  tar -C "$rootfs" -cf - . | docker import - capsule-fixture:1 >/dev/null
  rm -rf "$rootfs"
}

seed_fixture() {
  import_fixture_image
  docker run -d --name capsule-running \
    --publish 127.0.0.1:18081:8081 \
    capsule-fixture:1 sh -c 'while true; do sleep 3600; done' >/dev/null
  docker create --name capsule-stopped \
    capsule-fixture:1 sh -c 'exit 0' >/dev/null

  docker run -d --name capsule-log capsule-fixture:1 sh -c \
    'echo capsule-log-stdout; echo capsule-log-stderr >&2' >/dev/null
  docker wait capsule-log >/dev/null
  docker run -d --name capsule-large-log capsule-fixture:1 sh -c \
    "/bin/busybox awk 'BEGIN { for (j = 0; j < 1024; j++) line = line \"x\"; for (i = 0; i < 10000; i++) print line }'" >/dev/null
  docker wait capsule-large-log >/dev/null

  mkdir -p /opt/capsule-compose
  cat > /opt/capsule-compose/compose.yaml <<'EOF'
name: capsule-demo
services:
  web:
    image: capsule-fixture:1
    command: ["sh", "-c", "while true; do sleep 3600; done"]
    ports:
      - "127.0.0.1:18080:8080"
  worker:
    image: capsule-fixture:1
    command: ["sh", "-c", "while true; do sleep 3600; done"]
EOF
  docker compose --project-name capsule-demo \
    --file /opt/capsule-compose/compose.yaml up --detach >/dev/null
}

if [ "${CAPSULE_DOCKER_START_DAEMON:-yes}" = "yes" ]; then
  dockerd \
    --host=unix:///var/run/docker.sock \
    --storage-driver=vfs > /var/log/capsule-dockerd.log 2>&1 &
  wait_for_docker
  seed_fixture
  touch /run/capsule-docker-ready
fi

exec /usr/sbin/sshd -D -e \
  -o PasswordAuthentication=yes \
  -o PubkeyAuthentication=yes \
  -o KbdInteractiveAuthentication=no \
  -o PermitRootLogin=yes \
  -o UsePAM=no \
  -o LogLevel=ERROR
