#!/bin/sh
set -eu

test -r /run/capsule/password
test -r /run/capsule/authorized_keys

printf 'capsule:%s\n' "$(cat /run/capsule/password)" | chpasswd
printf 'root:%s\n' "$(cat /run/capsule/password)" | chpasswd
install -m 600 -o capsule -g capsule /run/capsule/authorized_keys /home/capsule/.ssh/authorized_keys
ssh-keygen -A >/dev/null

set -- -D -e \
  -o PasswordAuthentication=yes \
  -o PubkeyAuthentication=yes \
  -o KbdInteractiveAuthentication=no \
  -o PermitRootLogin=yes \
  -o UsePAM=no \
  -o LogLevel=ERROR

if [ "${CAPSULE_SSH_PERMIT_TTY:-yes}" = "no" ]; then
  set -- "$@" -o PermitTTY=no
fi

exec /usr/sbin/sshd "$@"
