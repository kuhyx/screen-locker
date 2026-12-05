"""A RunnerUp run belongs to the local day it ENDED, not the day it started.

Regression for 2026-12-05: a run from 23:35 to 00:43 was exported as
``RunnerUp_2026-12-04-23-35-57_Running.tcx`` and filed under the 4th by its
file name, after that evening's shutdown had passed -- it paid +0h, and the
5th never got its workout bonus.
"""

from __future__ import annotations

from contextlib import closing
from datetime import UTC, date, datetime, time, timedelta
import json
import logging
import sqlite3
from typing import TYPE_CHECKING
from unittest.mock import patch

import pytest

from screen_locker._log_io import load_workout_log
from screen_locker.tests._activity_helpers import Verifier

if TYPE_CHECKING:
    from pathlib import Path

_NS = "http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"
START_DAY = "2026-10-10"
END_DAY = "2026-10-11"
# 23:35 local on START_DAY, whatever zone the suite runs in.
_BEGIN = datetime.combine(date.fromisoformat(END_DAY), time.min).astimezone() - (
    timedelta(minutes=25)
)
_MOVING_MIN = 60
_END = (_BEGIN + timedelta(minutes=_MOVING_MIN)).timestamp()


def _midnight_run() -> str:
    """A 6 km, 60-minute run from 23:35 to 00:35 local, sampled every 5 s."""
    total = _MOVING_MIN * 60
    points = "".join(
        f"<Trackpoint><Time>{(_BEGIN + timedelta(seconds=s)).isoformat()}</Time>"
        f"<DistanceMeters>{s * 6000 / total:.1f}</DistanceMeters></Trackpoint>"
        for s in range(0, total + 1, 5)
    )
    return (
        f'<TrainingCenterDatabase xmlns="{_NS}"><Activities>'
        f'<Activity Sport="Running"><Id>{_BEGIN.isoformat()}</Id><Lap>'
        f"<TotalTimeSeconds>{total}</TotalTimeSeconds>"
        "<DistanceMeters>6000</DistanceMeters>"
        f"<Track>{points}</Track></Lap></Activity></Activities>"
        "</TrainingCenterDatabase>"
    )


@pytest.fixture(name="verifier")
def verifier_fixture(tmp_path: Path) -> Verifier:
    """A Verifier whose drop directory holds the run, named by its START."""
    stamp = _BEGIN.strftime("%Y-%m-%d-%H-%M-%S")
    (tmp_path / f"RunnerUp_{stamp}_Running.tcx").write_text(_midnight_run())
    return Verifier(tmp_path)


def _verify_on(verifier: Verifier, day: str) -> tuple[str, str] | None:
    with patch("screen_locker._runnerup_verification.today_str", return_value=day):
        return verifier._verify_runnerup_via_files()


class TestLiveCheck:
    """The lock-time check sees the run on the day it finished."""

    def test_verified_on_the_end_day(self, verifier: Verifier) -> None:
        """At 00:50 the run that just ended is today's workout."""
        result = _verify_on(verifier, END_DAY)
        assert result is not None
        assert result[0] == "verified"

    def test_not_the_start_days(self, verifier: Verifier) -> None:
        """The start day has no activity that ended on it."""
        assert _verify_on(verifier, START_DAY) is None


class TestBackfill:
    """The scan files the run under its end day, once."""

    def test_filed_under_the_end_day(self, verifier: Verifier, tmp_path: Path) -> None:
        """The start day gets nothing; the end day gets the credit."""
        log_file = tmp_path / "log.json"
        log_file.write_text("{}")
        with patch("screen_locker._log_mixin.compute_entry_hmac", return_value="sig"):
            assert not verifier._try_fill_runnerup_for_date(START_DAY, log_file)
            assert verifier._try_fill_runnerup_for_date(END_DAY, log_file)
        log = load_workout_log(log_file)
        assert list(log) == [END_DAY]
        assert log[END_DAY][0]["workout_data"]["completed_at"] == _END

    def test_credit_under_start_day_is_not_repeated(
        self,
        verifier: Verifier,
        tmp_path: Path,
        caplog: pytest.LogCaptureFixture,
    ) -> None:
        """A run filed under its start day before the fix earns no second credit."""
        log_file = tmp_path / "log.json"
        old = {"type": "runnerup_verified", "completed_at": str(_END)}
        log_file.write_text(json.dumps({START_DAY: [{"workout_data": old}]}))
        with (
            patch("screen_locker._log_mixin.compute_entry_hmac", return_value="sig"),
            caplog.at_level(logging.WARNING),
        ):
            assert not verifier._try_fill_runnerup_for_date(END_DAY, log_file)
        assert END_DAY not in load_workout_log(log_file)
        assert f"already credited under {START_DAY}" in caplog.text


def _local_midnight_today() -> float:
    """Unix time of the start of today, local."""
    today = datetime.now(tz=UTC).astimezone().date()
    return datetime.combine(today, time.min).astimezone().timestamp()


class TestRootDb:
    """The root-DB fallback places a run by start + recorded time too."""

    def _db(self, tmp_path: Path, start: float, seconds: float) -> str:
        db_path = str(tmp_path / "runnerup.db")
        with closing(sqlite3.connect(db_path)) as conn, conn:
            conn.execute(
                "CREATE TABLE activity (start_time REAL, distance REAL, "
                "time REAL, type INTEGER, deleted INTEGER)"
            )
            conn.execute(
                "INSERT INTO activity VALUES (?, ?, ?, ?, ?)",
                (start, 6000.0, seconds, 0, 0),
            )
        return db_path

    def test_run_ending_after_midnight_is_todays(
        self, verifier: Verifier, tmp_path: Path
    ) -> None:
        """Started 23:30 yesterday, an hour recorded: today's."""
        midnight = _local_midnight_today()
        result = verifier._query_todays_run(self._db(tmp_path, midnight - 1800, 3600))
        assert result is not None
        assert result["distance_m"] == 6000.0

    def test_run_ending_before_midnight_is_not(
        self, verifier: Verifier, tmp_path: Path
    ) -> None:
        """Started 22:00 yesterday, an hour recorded: yesterday's."""
        midnight = _local_midnight_today()
        assert (
            verifier._query_todays_run(self._db(tmp_path, midnight - 7200, 3600))
            is None
        )


def test_non_numeric_completed_at_is_ignored_with_a_warning(
    caplog: pytest.LogCaptureFixture,
) -> None:
    """A garbled ``completed_at`` is no credit, and the log says why."""
    from screen_locker._runnerup_backfill import _as_stamp

    with caplog.at_level(logging.WARNING):
        assert _as_stamp("not-a-time") is None
    assert "non-numeric completed_at" in caplog.text
    assert _as_stamp("12.5") == 12.5
    assert _as_stamp(True) is None
