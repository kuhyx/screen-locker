#!/bin/bash
# The full checks, run each night on this PC (no GitHub Actions). Every check
# runs even when an earlier one is red; the exit status names the red ones.
# The venv is scripts/ci_mirror.sh's, built from requirements.txt alone.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# Tests must never reach the real desktop (they can change its keyboard options).
unset DISPLAY WAYLAND_DISPLAY XAUTHORITY
failed=()

# exit 75 means the build queue is busy: ask again until the command has run.
check() {
	local name="$1" rc
	shift
	echo "== $name"
	while :; do
		rc=0
		"$@" || rc=$?
		((rc == 75)) || break
	done
	((rc == 0)) || failed+=("$name")
}

command -v Xvfb >/dev/null || {
	echo "RED: Xvfb is missing (the popup check needs its own display)" >&2
	exit 1
}
scripts/ci_mirror.sh venv
export PATH="$PWD/.ci-mirror-venv/bin:$PATH"
[[ -d web/node_modules ]] || pnpm --dir web install --frozen-lockfile

check "pre-commit" env SKIP=dependency-freshness scripts/ci_mirror.sh precommit
check "pytest" python -m pytest -n 4 -p no:sugar -q
check "lock popup safety" python -m scripts.verify_lock_popup_safety
check "flutter tests and coverage" env FLUTTER_TEST_CONCURRENCY=2 scripts/check_flutter_coverage.sh
check "web vitest" pnpm --dir web run test

if ((${#failed[@]})); then
	printf 'RED: %s\n' "${failed[*]}" >&2
	exit 1
fi
echo "all checks green"
