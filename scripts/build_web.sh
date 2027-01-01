#!/bin/bash
# Builds the status page (packages/screen_locker_web) into its build/web, which
# the status server serves, and writes the commit there as version.txt. The
# server answers /version with it. Without a stamp it answers 404, so a build
# that stopped half-way never looks live.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../packages/screen_locker_web"
out=build/web

# Read first: no git, no build.
commit="$(git rev-parse --short HEAD)"
# An old stamp must not name a build that fails below.
rm -f "$out/version.txt"

flutter pub get --enforce-lockfile
# The PC may be offline, so the page loads its engine from the same server.
flutter build web --release --no-web-resources-cdn --no-source-maps --no-wasm-dry-run

[[ -s "$out/index.html" && -s "$out/main.dart.js" ]] || {
    echo "build_web: the build left no page in $PWD/$out" >&2
    exit 1
}
printf '%s\n' "$commit" > "$out/version.txt"
echo "build_web: $PWD/$out is the page of $commit"
