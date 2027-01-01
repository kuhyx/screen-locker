#!/bin/bash
# Which screen_locker the services of this PC run: the Dart one (the unit files
# name it) or the Python one, the way back. Both use the same files.
# Usage: scripts/pc_side.sh dart|python|status
# A lock that is on the screen now stays; the next start takes the other one.
set -euo pipefail

readonly UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
readonly PROGRAM="$HOME/.local/lib/screen_locker/screen_locker"
readonly REPO="$HOME/src/screen-locker"
readonly PY=/usr/bin/python3
# They run all day, so they have to start again.
readonly SERVERS=(screen-locker-web workout-poke runnerup-watch)

declare -rA COMMANDS=(
    [workout-locker]="$PY -m screen_locker.screen_lock --production"
    [workout-sync]="$PY -m screen_locker.screen_lock --sync-only"
    [earner-bonus]="$PY -m screen_locker.screen_lock --apply-bonuses"
    [screen-locker-web]="$PY -m screen_locker._web_server"
    [workout-poke]="$PY -m screen_locker.poke_server"
    [runnerup-watch]="$REPO/scripts/runnerup_watch.sh"
)

status() {
    local unit
    for unit in "${!COMMANDS[@]}"; do
        # What systemd would start, not what the files should say.
        if [[ "$(systemctl --user show -p ExecStart "$unit.service")" == *"$PROGRAM"* ]]; then
            echo "$unit: dart"
        else
            echo "$unit: python"
        fi
    done | sort
}

apply() {
    systemctl --user daemon-reload
    systemctl --user try-restart "${SERVERS[@]/%/.service}"
    status
}

case "${1:-}" in
    python)
        "$PY" -c 'import screen_locker.screen_lock, screen_locker.poke_server' || {
            echo "pc_side: $PY has no screen_locker: run install.sh" >&2
            exit 1
        }
        for unit in "${!COMMANDS[@]}"; do
            folder="$UNITS/$unit.service.d"
            mkdir -p "$folder"
            {
                printf '[Service]\nExecStart=\nExecStart=%s\n' "${COMMANDS[$unit]}"
                if [[ "$unit" == workout-sync ]]; then
                    printf "ExecStartPost=\nExecStartPost=/bin/sh -c 'cd %s && exec %s -m scripts.post_sync_checks --quiet'\n" \
                        "$REPO" "$PY"
                fi
            } > "$folder/python.conf"
        done
        apply
        ;;
    dart)
        "$PROGRAM" --help > /dev/null || {
            echo "pc_side: no program in ${PROGRAM%/*}: run install.sh" >&2
            exit 1
        }
        for unit in "${!COMMANDS[@]}"; do
            rm -f "$UNITS/$unit.service.d/python.conf"
            rmdir --ignore-fail-on-non-empty "$UNITS/$unit.service.d" 2> /dev/null || true
        done
        apply
        ;;
    status) status ;;
    *)
        echo "usage: scripts/pc_side.sh dart|python|status" >&2
        exit 2
        ;;
esac
