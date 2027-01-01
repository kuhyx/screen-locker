#!/bin/bash
# Both versions of the lock on hidden X servers. See tool/verify_nested.dart.
# Needs: Xvfb, xdotool, setxkbmap, ImageMagick, faketime, unshare, and what the
# Python lock needs. With BUILT set it takes that build and makes none.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
if [[ -z "${BUILT:-}" ]]; then
    folder="$(mktemp -d)"
    trap 'rm -rf "$folder"' EXIT
    BUILT="$folder/screen_locker"
    ../../scripts/build_pc.sh "$BUILT"
fi
dart run tool/verify_nested.dart "$BUILT" "$@"
