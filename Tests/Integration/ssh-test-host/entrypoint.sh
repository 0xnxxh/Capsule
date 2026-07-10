#!/bin/sh
set -eu

test -r /run/hostlight/password
test -r /run/hostlight/authorized_keys

printf 'hostlight:%s\n' "$(cat /run/hostlight/password)" | chpasswd
install -m 600 -o hostlight -g hostlight /run/hostlight/authorized_keys /home/hostlight/.ssh/authorized_keys
ssh-keygen -A >/dev/null

exec /usr/sbin/sshd -D -e \
  -o PasswordAuthentication=yes \
  -o PubkeyAuthentication=yes \
  -o KbdInteractiveAuthentication=no \
  -o PermitRootLogin=no \
  -o UsePAM=no \
  -o LogLevel=ERROR
