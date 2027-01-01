#!/bin/bash
# own_world.sh OWN REAL PROGRAM...: runs PROGRAM where the home REAL is read only
# and where the system files of the lock are those of the folder OWN.
# It becomes the program, so a signal to this process reaches it.
set -euo pipefail
own="$1" real="$2"
shift 2
mount --rbind "$real" "$real"
mount -o remount,ro,bind "$real"
mount --bind "$own/shutdown.conf" /etc/shutdown-schedule.conf
mount --bind "$own/hmac.key" /etc/workout-locker/hmac.key
mount --bind "$own/sudo" /usr/bin/sudo
exec "$@"
