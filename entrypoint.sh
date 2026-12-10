#!/bin/bash
# Creates the host user (same name/uid/gid/home/shell) and drops privileges.
set -e
: "${HOST_USER:?}" "${HOST_UID:?}" "${HOST_GID:?}" "${HOST_HOME:?}"
HOST_SHELL=${HOST_SHELL:-/bin/bash}
[ -x "$HOST_SHELL" ] || HOST_SHELL=/bin/bash

getent group "$HOST_GID" >/dev/null || groupadd -g "$HOST_GID" "$HOST_USER" 2>/dev/null \
  || groupadd -g "$HOST_GID" "aid$HOST_GID"
# Free the uid/name if the base image already uses them
existing=$(getent passwd "$HOST_UID" | cut -d: -f1 || true)
[ -n "$existing" ] && [ "$existing" != "$HOST_USER" ] && { userdel "$existing" 2>/dev/null || true; }
if getent passwd "$HOST_USER" >/dev/null; then
  usermod -u "$HOST_UID" -g "$HOST_GID" -d "$HOST_HOME" -s "$HOST_SHELL" "$HOST_USER"
else
  useradd -M -d "$HOST_HOME" -u "$HOST_UID" -g "$HOST_GID" -s "$HOST_SHELL" "$HOST_USER"
fi
echo "$HOST_USER ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/host-user
chmod 0440 /etc/sudoers.d/host-user

# Docker creates $HOME and the parents of nested mounts (~/.cache, ~/.config, ...)
# as root. Hand those to the user so tools can write next to the mounts. Only
# directories on the container's own filesystem are touched, never host mounts.
mkdir -p "$HOST_HOME"
rootdev=$(stat -c %d /)
while read -r mp; do
  d=$mp
  while [ "$d" = "$HOST_HOME" ] || [ "${d#"$HOST_HOME"/}" != "$d" ]; do
    if [ "$(stat -c %d:%u "$d")" = "$rootdev:0" ] && ! mountpoint -q "$d"; then
      chown "$HOST_UID:$HOST_GID" "$d"
    fi
    d=$(dirname "$d")
  done
done < <(awk '{print $5}' /proc/self/mountinfo; echo "$HOST_HOME")

export HOME="$HOST_HOME" USER="$HOST_USER" LOGNAME="$HOST_USER" SHELL="$HOST_SHELL"
exec setpriv --reuid="$HOST_UID" --regid="$HOST_GID" --init-groups "$@"
