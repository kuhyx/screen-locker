#!/usr/bin/env python3
"""Fail loudly when the phone's walk/run uploads cannot reach this PC.

Runs after every ``workout-sync.service`` pass. When dufs is down it logs an
error, shows a desktop notification and exits 1, so the unit shows up in
``systemctl --user --failed``. See ``screen_locker._run_inbox`` for why.

Output goes through ``sys.stderr.write`` rather than ``print``, like the other
gate scripts here.

Usage:
    python3 scripts/check_run_inbox.py          # exit 1 if the inbox is down
    python3 scripts/check_run_inbox.py --quiet  # only report problems
"""

from __future__ import annotations

import argparse
import logging
import sys

from screen_locker._credit_notify import send_notification
from screen_locker._run_inbox import run_inbox_state

_logger = logging.getLogger(__name__)


def main(argv: list[str] | None = None) -> int:
    """Report the run inbox state; return 1 when uploads cannot land."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--quiet",
        action="store_true",
        help="print only when something is wrong",
    )
    args = parser.parse_args(argv)

    state = run_inbox_state()
    if not state.up:
        _logger.error("Run inbox DOWN: %s", state.reason)
        sys.stderr.write(f"ERROR: {state.reason}\n")
        send_notification("Walk/run uploads are blocked", state.reason)
        return 1
    if not args.quiet:
        sys.stderr.write(f"OK: {state.reason}\n")
    return 0


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO)
    sys.exit(main())
