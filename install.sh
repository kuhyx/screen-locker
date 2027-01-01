#!/bin/bash
# ============================================================================
# Screen Locker installer: workout-to-unlock gate.
#
# Usage: bash install.sh
#
# Why this file exists
# --------------------
# It didn't, and that is exactly how the locker silently stopped working.
#
# Commit 9b420a9 (2026-06-22) removed `WorkingDirectory=/opt/screen-locker` and
# `Environment=PYTHONPATH=/opt/screen-locker` from workout-locker.service, on
# the correct-in-principle grounds that "screen_locker is now pip-installed".
# But nothing *guaranteed* that install: there was no installer, `/opt/screen-
# locker` no longer exists, and the package is absent from every Python
# version's user site-packages. So the unit lost its fallback path and gained a
# hard dependency on a manual step nobody re-ran.
#
# Result: workout-locker.service crash-looped with ModuleNotFoundError
# ~1977 times in a single boot while remaining `enabled`, and never started
# successfully. A locker that cannot start is a locker that does not lock.
#
# The fix is this script, not a reminder: run it and the install is real,
# editable (so `git pull` here reaches the running service), and verified
# against the *production* interpreter rather than a dev venv.
#
# What it does:
#   1. Checks system deps (setxkbmap, needed for the VT-disable)
#   2. pip-installs this package editable into system Python's USER
#      site-packages -- the service runs /usr/bin/python3 directly, not a venv
#   3. Installs + enables the systemd user units
#   4. Verifies the production interpreter can actually import the module,
#      and FAILS if it cannot (a warning here would just recreate the bug)
# ============================================================================

set -euo pipefail

# Split declare/assign so the command-substitution exit code is not masked.
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
readonly SCRIPT_DIR
readonly REPO_DIR="$SCRIPT_DIR"
readonly SYSTEMD_USER_DIR="$HOME/.config/systemd/user"
readonly PROD_PYTHON="/usr/bin/python3"
# The units run the Dart program here; Python stays as the way back
# (scripts/pc_side.sh) and for the apps that still import it.
readonly PC_DIR="$HOME/.local/lib/screen_locker"
# The shared lock backend, developed in lockstep with this repo.
readonly GATELOCK_DIR="$HOME/src/utils/gatelock"

echo "=== Screen Locker Installer ==="

# 1. System dependencies ------------------------------------------------------
echo "[1/4] Checking system dependencies..."
if ! command -v setxkbmap &>/dev/null; then
    echo "  installing xorg-setxkbmap (required to disable VT switching)..."
    sudo pacman -S --needed --noconfirm xorg-setxkbmap
else
    echo "  setxkbmap present."
fi

# 2. Install the package ------------------------------------------------------
# --break-system-packages is required on Arch (PEP 668). Editable so a later
# `git pull` in THIS clone updates the running service with no reinstall. That
# is also why the clone must live somewhere durable (~/src/screen-locker), never a
# scratch directory: a non-editable snapshot would freeze at this commit and
# silently stop tracking the repo.
echo "[2/4] Installing screen_locker into user site-packages (editable)..."
"$PROD_PYTHON" -m pip install --user --break-system-packages -e "$REPO_DIR"

# Re-assert an editable gatelock, deliberately AFTER the line above.
#
# pyproject.toml pins `gatelock @ git+https://.../@gatelock-v0.2.1`, so the
# install above resolves that pin and overwrites any local editable gatelock
# with a frozen wheel built from the tag. That silently reverts every
# unreleased change in ~/src/utils/gatelock and breaks the other lockers that
# depend on them -- observed: it removed `ScrollableSurface` and took
# diet_guard down with it.
#
# gatelock is a sibling in the utils monorepo and is developed in lockstep with
# the four lockers, so the local clone must win. Ordering is the fix: install
# it last.
#
# But only while the clone is at least the pinned release. On 2026-11-27 the
# clone sat at 0.16.0 behind the 0.16.2 pin, and re-asserting it kept the
# stall-watch fix out of the running lock. A stale clone gets the pin instead
# (forced: pip keeps an editable install that merely shares the name).
readonly PIN_GATE=("$PROD_PYTHON" "$SCRIPT_DIR/scripts/gatelock_pin.py")
if [[ -d "$GATELOCK_DIR" ]] &&
    "${PIN_GATE[@]}" clone-ok "$REPO_DIR/pyproject.toml" "$GATELOCK_DIR"; then
    echo "  re-asserting editable gatelock from $GATELOCK_DIR..."
    "$PROD_PYTHON" -m pip install --user --break-system-packages \
        --no-deps -e "$GATELOCK_DIR"
elif [[ -d "$GATELOCK_DIR" ]]; then
    gatelock_spec="$("${PIN_GATE[@]}" spec "$REPO_DIR/pyproject.toml")"
    echo "  WARNING: $GATELOCK_DIR is older than the pin; installing" >&2
    echo "           $gatelock_spec" >&2
    "$PROD_PYTHON" -m pip install --user --break-system-packages \
        --no-deps --force-reinstall --quiet "$gatelock_spec"
else
    echo "  WARNING: $GATELOCK_DIR not found; leaving the pinned gatelock" >&2
    echo "           wheel in place. Local gatelock changes will NOT be" >&2
    echo "           picked up by the running service." >&2
fi

# 3. systemd units ------------------------------------------------------------
# This step installs *and enables* every unit in the repo, which would clobber
# the systemd mask symlinks. Respect the disarm marker; ./arm.sh --rearm undoes.
# shellcheck source=scripts/disarm_guard.sh
source "$SCRIPT_DIR/scripts/disarm_guard.sh"
refuse_if_disarmed

# Before the units: they name this program, and a unit without its program is a
# lock that does not lock. A failed build stops here and leaves the old one.
echo "[3/4] Building the PC side into $PC_DIR..."
source_tree="$(git -C "$REPO_DIR" rev-parse HEAD:packages)"
if [[ "$(cat "$PC_DIR/source_tree" 2>/dev/null || true)" == "$source_tree" &&
    -z "$(git -C "$REPO_DIR" status --porcelain -- packages)" ]]; then
    echo "  packages/ has not changed since the last build; skipped."
else
    bash "$SCRIPT_DIR/scripts/build_pc.sh" "$PC_DIR"
fi

echo "[3/4] Installing systemd user units..."
mkdir -p "$SYSTEMD_USER_DIR"
shopt -s nullglob
for unit in "$SCRIPT_DIR"/*.service "$SCRIPT_DIR"/*.timer; do
    install -m 644 "$unit" "$SYSTEMD_USER_DIR/$(basename "$unit")"
    echo "  installed $(basename "$unit")"
done
shopt -u nullglob
# Made from the list of the gates, so it is no file of this repo.
"$PC_DIR/screen_locker" path-unit > "$SYSTEMD_USER_DIR/earner-bonus.path"
# The old RunnerUp app was off the phone by 2026-11-19, so its timer is gone.
if [[ -e "$SYSTEMD_USER_DIR/runnerup-retire.timer" ]]; then
    systemctl --user disable --now runnerup-retire.timer
    rm -f "$SYSTEMD_USER_DIR"/runnerup-retire.{timer,service}
fi
systemctl --user daemon-reload
for timer in "$SCRIPT_DIR"/*.timer; do
    [[ -e "$timer" ]] || continue
    systemctl --user enable --now "$(basename "$timer")"
    echo "  enabled $(basename "$timer")"
done
systemctl --user enable --now earner-bonus.path
# The status server has no timer: without this line a second PC had the unit but
# never ran it, so its bar said "status server down" and the gaming budget
# failed closed. restart, not start: a rerun must serve the code just installed.
systemctl --user enable screen-locker-web.service
systemctl --user restart screen-locker-web.service
echo "  enabled screen-locker-web.service"

# 4. Verify the PRODUCTION import path ---------------------------------------
# This gates rather than warns. An installer that reports success while the
# service still cannot import the module is precisely the failure mode above,
# and a warning would be read as noise.
echo "[4/4] Verifying the production interpreter can import screen_locker..."
if ! (cd /tmp && "$PROD_PYTHON" -c "import screen_locker" 2>/dev/null); then
    echo "ERROR: $PROD_PYTHON cannot import screen_locker after install." >&2
    echo "       The systemd service uses this interpreter, so it would" >&2
    echo "       crash-loop with ModuleNotFoundError. Refusing to report" >&2
    echo "       success." >&2
    exit 1
fi
if ! (cd /tmp && "$PROD_PYTHON" -c "import gatelock" 2>/dev/null); then
    echo "ERROR: $PROD_PYTHON cannot import gatelock (the shared lock" >&2
    echo "       backend). Install it editable from ~/src/utils/gatelock." >&2
    exit 1
fi
# Fail closed on an old gatelock wherever it came from: a deploy that reports
# healthy while the lock runs code older than the pin ships nothing.
if ! "${PIN_GATE[@]}" installed-ok "$REPO_DIR/pyproject.toml"; then
    echo "ERROR: the gatelock $PROD_PYTHON imports is older than the pin." >&2
    exit 1
fi
if [[ -d "$GATELOCK_DIR" ]] &&
    "${PIN_GATE[@]}" clone-ok "$REPO_DIR/pyproject.toml" "$GATELOCK_DIR" >/dev/null 2>&1; then
    gatelock_path="$(cd /tmp && "$PROD_PYTHON" -c \
        "import gatelock; print(gatelock.__file__)")"
    if [[ "$gatelock_path" != "$GATELOCK_DIR"* ]]; then
        echo "ERROR: gatelock resolves to $gatelock_path, not the local" >&2
        echo "       clone at $GATELOCK_DIR. The pinned wheel won, so local" >&2
        echo "       gatelock changes would not reach the service." >&2
        exit 1
    fi
    echo "  ok: gatelock resolves to the local editable clone"
fi
echo "  ok: screen_locker and gatelock both import under $PROD_PYTHON"

# One-shot, idempotent: the old sick_history.json's dates move into the shared
# sickdays pool and the file is removed once they read back. Rerunning (or a
# machine that never had the file) is a no-op. A failure keeps the file and
# is retried by the next install; it does not block the locker itself.
echo "Migrating the legacy sick history into the sickdays pool..."
if ! "$PROD_PYTHON" "$REPO_DIR/scripts/migrate_sick_history.py"; then
    echo "  WARNING: sick-history migration failed (file kept); rerun" >&2
    echo "           $REPO_DIR/scripts/migrate_sick_history.py" >&2
fi

echo
echo "=== Done ==="
echo "The locker is live. Check when it next fires with:"
echo "  systemctl --user list-timers | grep -i workout"
