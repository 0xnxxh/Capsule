#!/bin/sh
set -eu

test -r /run/capsule/password
test -r /run/capsule/authorized_keys

password=$(cat /run/capsule/password)
for user in root capsule denied oldversion unsupported malformed nocompose slow \
  resultloss refreshfail postmalformed; do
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

prepare_fixture_image() {
  rootfs=/tmp/capsule-rootfs
  rm -rf "$rootfs"
  mkdir -p "$rootfs/bin" "$rootfs/lib"
  cp /bin/busybox "$rootfs/bin/busybox"
  ln -s busybox "$rootfs/bin/sh"
  ln -s busybox "$rootfs/bin/sleep"
  ln -s busybox "$rootfs/bin/printf"
  ln -s busybox "$rootfs/bin/awk"
  loader=$(find /lib -maxdepth 1 -name 'ld-musl-*.so.1' | head -n 1)
  cp "$loader" "$rootfs/lib/$(basename "$loader")"
  tar -C "$rootfs" -cf /opt/capsule/rootfs.tar .
  rm -rf "$rootfs"
}

run_id=${CAPSULE_DOCKER_RUN_ID:-}
case "$run_id" in
  ''|*[!a-z0-9-]*) echo "invalid CAPSULE_DOCKER_RUN_ID" >&2; exit 2 ;;
esac
printf '%s\n' "$run_id" > /run/capsule-docker-run-id
chmod 644 /run/capsule-docker-run-id
prepare_fixture_image

if [ "${CAPSULE_DOCKER_START_DAEMON:-yes}" = "yes" ]; then
  dockerd \
    --host=unix:///var/run/docker.sock \
    --storage-driver=vfs > /var/log/capsule-dockerd.log 2>&1 &
  wait_for_docker
  /opt/capsule/fixture-control seed
  touch /run/capsule-docker-ready
fi

exec /usr/sbin/sshd -D -e \
  -o PasswordAuthentication=yes \
  -o PubkeyAuthentication=yes \
  -o KbdInteractiveAuthentication=no \
  -o PermitRootLogin=yes \
  -o UsePAM=no \
  -o LogLevel=ERROR
