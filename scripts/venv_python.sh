#!/bin/bash
# venv_python.sh ARGS...: the repo's .venv Python, which has gatelock. A worktree without a .venv takes the
# system's: `python3` alone may be a newer one that has none of the packages.
set -euo pipefail
python="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.venv/bin/python"
[[ -x "$python" ]] || python=/usr/bin/python3
exec "$python" "$@"
