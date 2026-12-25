"""screen_locker._morning_session — binds screen-locker's file to gatelock's reader.

The verdict rules themselves (signed, today, not expired, the boot retry) are
tested once, in gatelock.morning_session.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
import json
from typing import TYPE_CHECKING
from unittest.mock import patch

from gatelock.log_integrity import compute_entry_hmac
import pytest

from screen_locker import _morning_session
from screen_locker._morning_session import (
    MorningSkip,
    has_workout_skip_today,
    morning_skip_today,
)

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

NOW = datetime(2026, 9, 19, 9, 0).astimezone()


@pytest.fixture(autouse=True)
def _signing_key(tmp_path: Path) -> Iterator[None]:
    key = tmp_path / "hmac.key"
    key.write_bytes(b"1" * 32)
    with patch("gatelock.log_integrity.DEFAULT_HMAC_KEY_FILE", key):
        yield


def _write(date: str, exempt_until: str) -> None:
    """Sign an entry into the file the conftest redirected."""
    entry: dict[str, object] = {
        "date": date,
        "outcome": "completed",
        "exempt_until": datetime.fromisoformat(f"{date}T{exempt_until}")
        .astimezone()
        .isoformat(),
    }
    entry["hmac"] = compute_entry_hmac(entry)
    _morning_session.MORNING_SESSION_FILE.write_text(json.dumps(entry))


def test_reads_the_redirected_file() -> None:
    """The module reads the conftest-redirected file and reports the signed skip."""
    _write("2026-09-19", "11:00")
    skip = morning_skip_today(NOW, wait=False)
    assert skip == MorningSkip("completed", NOW.replace(hour=11))
    assert "no lock until 11:00" in str(skip)


def test_missing_file_is_no_skip() -> None:
    """A missing session file means no skip."""
    assert morning_skip_today(NOW, wait=False) is None


def test_has_workout_skip_today_uses_the_wall_clock() -> None:
    """has_workout_skip_today judges the entry against the real wall clock."""
    _write(datetime.now(tz=UTC).astimezone().strftime("%Y-%m-%d"), "23:59")
    assert has_workout_skip_today() is True


def test_the_retry_budget_is_screen_lockers_own() -> None:
    """The conftest zeroes it; raising it here makes the shared reader wait."""
    naps: list[float] = []
    assert morning_skip_today(NOW, wait=True, sleep=naps.append) is None
    assert not naps
    with patch.object(_morning_session, "MORNING_RETRY_SECONDS", 10.0):
        assert morning_skip_today(NOW, wait=True, sleep=naps.append) is None
    assert naps


def _write_far(until: object, *, sign: bool = True) -> None:
    """An away morning outside Warsaw: 11:00 for every gate, ``until`` for this one."""
    entry: dict[str, object] = {
        "date": "2026-09-19",
        "outcome": "away",
        "exempt_until": NOW.replace(hour=11).isoformat(),
        "workout_exempt_until": until,
    }
    entry["hmac"] = compute_entry_hmac(entry) if sign else "forged"
    _morning_session.MORNING_SESSION_FILE.write_text(json.dumps(entry))


_HALF_PAST_FIVE = NOW.replace(hour=17, minute=30)


@pytest.mark.parametrize(
    ("hour", "minute", "skips"),
    [(9, 0, True), (11, 1, True), (17, 29, True), (17, 30, False)],
)
def test_outside_warsaw_the_lock_waits_until_1730(
    hour: int, minute: int, *, skips: bool
) -> None:
    """Past 11:00 the workout lock still stands down, up to 17:30."""
    _write_far(_HALF_PAST_FIVE.isoformat())
    skip = morning_skip_today(NOW.replace(hour=hour, minute=minute), wait=False)
    assert skip == (MorningSkip("away", _HALF_PAST_FIVE) if skips else None)


@pytest.mark.parametrize("until", ["soon", None, "2026-09-19T17:30:00"])
def test_an_unusable_workout_end_falls_back_to_eleven(until: object) -> None:
    """Garbage or a naive instant grants nothing beyond the shared 11:00."""
    _write_far(until)
    skip = morning_skip_today(NOW, wait=False)
    assert skip == MorningSkip("away", NOW.replace(hour=11))
    assert morning_skip_today(NOW.replace(hour=12), wait=False) is None


def test_a_forged_or_stale_workout_end_grants_nothing() -> None:
    """The longer end needs the signature and today's date like the shared one."""
    _write_far(_HALF_PAST_FIVE.isoformat(), sign=False)
    assert morning_skip_today(NOW.replace(hour=12), wait=False) is None
    _write_far((_HALF_PAST_FIVE + timedelta(days=2)).isoformat())
    assert morning_skip_today(NOW + timedelta(days=1), wait=False) is None


def test_an_unreadable_file_grants_nothing() -> None:
    """Broken JSON is logged, never a skip."""
    _morning_session.MORNING_SESSION_FILE.write_text("{")
    assert morning_skip_today(NOW, wait=False) is None
