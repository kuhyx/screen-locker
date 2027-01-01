#!/bin/bash
# Builds the PC side in Dart into one folder:
#   FOLDER/screen_locker             every mode: the checks, the sync, the servers
#   FOLDER/gate/screen_locker_gate   the lock window
#   FOLDER/web                       the status page
# Usage: scripts/build_pc.sh FOLDER
set -euo pipefail
out="$(realpath -m "${1:?usage: scripts/build_pc.sh FOLDER}")"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

(cd packages/screen_locker_pc && dart pub get --enforce-lockfile)
(cd packages/screen_locker_gate && flutter pub get --enforce-lockfile &&
    flutter build linux --release)
bash scripts/build_web.sh

# The new folder comes whole, by a rename: a timer may start the lock now.
mkdir -p "$(dirname "$out")"
new="$(mktemp -d "$(dirname "$out")/.screen_locker.XXXXXX")"
trap 'rm -rf "$new"' EXIT
(cd packages/screen_locker_pc &&
    dart compile exe bin/screen_locker.dart -o "$new/screen_locker")
cp -R packages/screen_locker_gate/build/linux/x64/release/bundle "$new/gate"
cp -R packages/screen_locker_web/build/web "$new/web"
"$new/screen_locker" --help > /dev/null
# install.sh skips the next build when this is the same.
if [[ -z "$(git status --porcelain -- packages)" ]]; then
    git rev-parse HEAD:packages > "$new/source_tree"
fi
[[ -x "$new/gate/screen_locker_gate" ]] || {
    echo "build_pc: the build left no lock window" >&2
    exit 1
}
chmod 755 "$new"
rm -rf "$out.old"
if [[ -e "$out" ]]; then mv "$out" "$out.old"; fi
mv "$new" "$out"
rm -rf "$out.old"
trap - EXIT
echo "build_pc: $out is the PC side of $(git rev-parse --short HEAD)"
