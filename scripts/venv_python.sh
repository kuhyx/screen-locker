#!/bin/bash
# venv_python.sh ARGS...: run the first Python that has gatelock and tkinter: the repo's .venv, then `python3`
# (CI installs the packages there), then the system's (a worktree without a .venv: `python3` alone may be a
# newer one that has none of the packages).
set -euo pipefail
root="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.."
readonly HAS='import sys; from importlib.util import find_spec as f; sys.exit(not (f("gatelock") and f("tkinter")))'
for python in "$root/.venv/bin/python" python3 /usr/bin/python3; do
	command -v "$python" >/dev/null && "$python" -c "$HAS" && exec "$python" "$@"
done
echo "venv_python.sh: no Python here has gatelock and tkinter: run the repo's setup" >&2
exit 1
