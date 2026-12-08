"""Whether the phone's run uploads can reach this PC at all.

The workout app sends every recorded walk and run as a TCX file to the PC's
dufs server (``/RunnerUp``); ``runnerup-watch`` credits it the moment it lands.
When dufs is down the phone just keeps the run queued and retries, and the PC
sees nothing -- so a finished walk earns nothing and nobody is told.

2026-12-08: dufs.service was stopped at 07:42 (SIGTERM, cause unknown) and a
69-minute walk at 18:13 earned nothing until it was found by hand at 19:41.
This module turns that silence into an answer the sync can shout about.
"""

from __future__ import annotations

from dataclasses import dataclass
import logging
import shutil
import subprocess

_logger = logging.getLogger(__name__)

# The system (not --user) unit serving the phone's upload inbox.
RUN_INBOX_UNIT = "dufs.service"

_TIMEOUT_SECONDS = 10


@dataclass(frozen=True)
class InboxState:
    """What systemd says about the run inbox server."""

    up: bool
    reason: str


def run_inbox_state() -> InboxState:
    """Ask systemd whether the run inbox server is running.

    "Could not ask" is reported as down: a check that did not run must never
    read as a check that passed.

    Returns:
        The state, with a ``reason`` a human can act on.
    """
    binary = shutil.which("systemctl")
    if binary is None:
        return InboxState(
            up=False,
            reason=f"systemctl not found -- could not check {RUN_INBOX_UNIT}",
        )
    try:
        proc = subprocess.run(
            [binary, "is-active", RUN_INBOX_UNIT],
            capture_output=True,
            text=True,
            timeout=_TIMEOUT_SECONDS,
            check=False,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        _logger.exception("Could not ask systemd about %s", RUN_INBOX_UNIT)
        return InboxState(
            up=False, reason=f"could not check {RUN_INBOX_UNIT}: {exc}"
        )
    status = proc.stdout.strip() or "unknown"
    if status == "active":
        return InboxState(up=True, reason=f"{RUN_INBOX_UNIT} is active")
    return InboxState(
        up=False,
        reason=(
            f"{RUN_INBOX_UNIT} is {status} -- walks and runs recorded on the "
            "phone cannot upload, so they earn nothing until it is started: "
            f"sudo systemctl start {RUN_INBOX_UNIT}"
        ),
    )
