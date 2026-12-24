"""The day a gate first paid out, found once per state of its ledger.

``earned_time.maturity`` checks the signature of every row on each call. The
status page asks it for each day up to the end of next week, so one request
read the whole history 33 times: 2 s on a laptop, which is the time the i3
block waits, and the block called a healthy server stale (2026-12-24).

The answer is kept only for the exact bytes it was read from, ledger and key
both. Any change to either file is a full new check of every signature.
"""

from __future__ import annotations

from datetime import date
import hashlib
import logging
from typing import TYPE_CHECKING, Final

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path

    import earned_time

_logger: Final = logging.getLogger(__name__)

# Ledger path and earner -> the content the answer is for, and the answer.
_known: Final[
    dict[tuple[Path, earned_time.Earner], tuple[tuple[str, str], date | None]]
] = {}


def _content(ledger: Path, key_file: Path) -> tuple[str, str] | None:
    """What is in both files, as hashes; ``None`` when either is unreadable."""
    if not ledger.exists():
        # Normal for a gate this PC does not run; maturity says what it means.
        return None
    try:
        return (
            hashlib.sha256(ledger.read_bytes()).hexdigest(),
            hashlib.sha256(key_file.read_bytes()).hexdigest(),
        )
    except OSError as exc:
        _logger.warning("First credit of %s is not kept: %s", ledger, exc)
        return None


def first_credit(
    maturity: Callable[..., earned_time.Maturity],
    earner: earned_time.Earner,
    ledger: Path,
    key_file: Path,
    day: date,
) -> date | None:
    """``earner``'s first verified credit, when it is no later than ``day``.

    Args:
        maturity: ``earned_time.maturity``, looked up by the caller.
        earner: A ledger-backed earner with a matcher.
        ledger: The gate's ledger file.
        key_file: The shared signing key.
        day: Credits after it do not count.

    Returns:
        The day, or ``None``: never paid out by ``day``, or not checkable. The
        second is never kept, so the next call reads and warns again.
    """
    content = _content(ledger, key_file)
    if content is None:
        return maturity(earner, ledger, key_file, day).first_credit
    kept = _known.get((ledger, earner))
    if kept is None or kept[0] != content:
        # Every credit there is: the first one is the same for each later day.
        verdict = maturity(earner, ledger, key_file, date.max)
        if not verdict.checked:
            return None
        kept = (content, verdict.first_credit)
        _known[ledger, earner] = kept
    first = kept[1]
    return first if first is not None and first <= day else None
