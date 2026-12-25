"""Read the morning-session carrot the wake-alarm service signed for today.

The reader itself is ``gatelock.morning_session``, shared with leetcode-guard
and book-guard; this module only binds screen-locker's path and retry budget,
which the test suite redirects. The policy lives in wake-alarm: the only
decision anywhere is *HMAC ok, dated today, now < exempt_until*.

Outside Warsaw wake-alarm also signs ``workout_exempt_until`` (17:30), meant for
this lock alone; the other gates read ``exempt_until`` (11:00) and never see it.
"""

from __future__ import annotations

from datetime import UTC, datetime
import json
import logging
import time
from typing import TYPE_CHECKING

from gatelock.log_integrity import verify_entry_hmac
from gatelock.morning_session import (
    MORNING_RETRY_SECONDS as _SHARED_RETRY_SECONDS,
)
from gatelock.morning_session import (
    MorningSkip,
    morning_skip,
)

from screen_locker._constants import MORNING_SESSION_FILE

if TYPE_CHECKING:
    from collections.abc import Callable

__all__ = ["MorningSkip", "has_workout_skip_today", "morning_skip_today"]

_logger = logging.getLogger(__name__)

MORNING_RETRY_SECONDS: float = _SHARED_RETRY_SECONDS


def _workout_skip(now: datetime) -> MorningSkip | None:
    """The longer skip signed for the workout lock alone, while it is open."""
    if not MORNING_SESSION_FILE.exists():
        return None
    try:
        entry = json.loads(MORNING_SESSION_FILE.read_text())
    except (OSError, json.JSONDecodeError) as exc:
        _logger.warning("Cannot read %s: %s", MORNING_SESSION_FILE, exc)
        return None
    if not isinstance(entry, dict) or "workout_exempt_until" not in entry:
        return None
    if not verify_entry_hmac(entry):
        _logger.warning("Morning session HMAC failed; workout_exempt_until ignored")
        return None
    if entry.get("date") != now.date().isoformat():
        return None
    try:
        until = datetime.fromisoformat(str(entry["workout_exempt_until"]))
    except ValueError as exc:
        _logger.warning("workout_exempt_until unreadable, ignored: %s", exc)
        return None
    if until.tzinfo is None or now >= until:
        return None
    return MorningSkip(outcome=str(entry.get("outcome")), exempt_until=until)


def morning_skip_today(
    now: datetime | None = None,
    *,
    wait: bool,
    sleep: Callable[[float], None] = time.sleep,
) -> MorningSkip | None:
    """The skip the morning session earned, or None.

    With ``wait`` (the enforce path only), a file that is not today's during
    the morning window is retried so a freshly booted PC gives wake-alarm's
    catch-up run a chance to land.
    """
    skip = morning_skip(
        MORNING_SESSION_FILE,
        now,
        wait=wait,
        retry_seconds=MORNING_RETRY_SECONDS,
        sleep=sleep,
    )
    # After the shared read: it is the one that waits for a late file.
    return _workout_skip((now or datetime.now(tz=UTC)).astimezone()) or skip


def has_workout_skip_today() -> bool:
    """Whether the morning session earned a skip right now. Never waits."""
    return morning_skip_today(wait=False) is not None
