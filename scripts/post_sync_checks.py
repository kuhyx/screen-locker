#!/usr/bin/env python3
"""Run every post-sync health check; fail if any of them failed.

``workout-sync.service`` used to list each check as its own
``ExecStartPost=``. systemd stops at the first one that fails, so a disarmed
locker hid a dead upload inbox (and the other way round). This runs all of
them, every time, and exits 1 if any failed.

Usage:
    python3 scripts/post_sync_checks.py [--quiet]
"""

from __future__ import annotations

import logging
import sys

from scripts import check_enforcement_armed, check_run_inbox

_logger = logging.getLogger(__name__)

CHECKS = (
    ("enforcement armed", check_enforcement_armed.main),
    ("run inbox", check_run_inbox.main),
)


def main(argv: list[str] | None = None) -> int:
    """Run each check with ``argv``; return 1 if any failed."""
    failed = []
    for name, check in CHECKS:
        try:
            code = check(argv)
        except Exception:
            # One crashing check must not skip the others.
            _logger.exception("Post-sync check %r crashed", name)
            code = 1
        if code:
            failed.append(name)
    if failed:
        _logger.error("Post-sync checks failed: %s", ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    sys.exit(main(sys.argv[1:]))
