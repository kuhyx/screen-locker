"""A second run of a day that is long enough on its own is its own workout."""

from __future__ import annotations

from typing import TYPE_CHECKING, Any

import pytest

from screen_locker._log_io import load_workout_log
from screen_locker._runnerup_backfill import RunnerUpBackfillMixin
from screen_locker._weekly_check import load_credited_log

if TYPE_CHECKING:
    from pathlib import Path

DAY = "2026-12-22"


def _run(end: float | None, km: float, minutes: float = 10) -> dict[str, Any]:
    return {
        "activity_id": str(end),
        "ended_at": end,
        "track_distance_m": km * 1000,
        "moving_seconds": minutes * 60,
        "sport": 0,
    }


def _fill(log: Path, runs: list[dict[str, Any]], day: str = DAY) -> bool:
    return RunnerUpBackfillMixin._try_fill_day(day, runs, log, None)


def _km(log: Path, day: str = DAY) -> list[float]:
    return [e["workout_data"]["distance_km"] for e in load_workout_log(log)[day]]


def test_a_second_full_run_moves_to_the_next_day_once(tmp_path: Path) -> None:
    log = tmp_path / "log.json"
    assert _fill(log, [_run(100.0, 3.7)])
    both = [_run(100.0, 3.7), _run(900.5, 3.85)]
    assert _fill(log, both)
    assert not _fill(log, both)
    assert _km(log) == [3.7, 3.85]
    assert load_workout_log(log)[DAY][1]["workout_id"] == f"runnerup_verified:{DAY}#900"
    credited = load_credited_log(log)
    assert [len(credited[d]) for d in (DAY, "2026-12-23")] == [1, 1]


def test_both_runs_arriving_together_or_out_of_order(tmp_path: Path) -> None:
    together, late = tmp_path / "a.json", tmp_path / "b.json"
    first, second = _run(100.0, 3.7), _run(900.0, 4.0)
    assert _fill(together, [first, second])
    assert _km(together) == [3.7, 4.0]
    assert _fill(late, [second])
    assert _fill(late, [first, second])
    assert _km(late) == [4.0, 3.7]


@pytest.mark.parametrize(
    ("runs", "want"),
    [
        ([_run(1.0, 2.0), _run(2.0, 2.0), _run(3.0, 2.0)], [6.0]),
        ([_run(1.0, 4.0), _run(2.0, 1.0)], [5.0]),
        ([_run(1.0, 1.0), _run(2.0, 4.0)], [5.0]),
        ([_run(None, 4.0), _run(None, 4.0)], [4.0]),
    ],
)
def test_short_runs_only_add_up(
    tmp_path: Path, runs: list[dict[str, Any]], want: list[float]
) -> None:
    log = tmp_path / "log.json"
    assert _fill(log, runs)
    assert _km(log) == want


def test_days_before_the_rule_keep_one_entry(tmp_path: Path) -> None:
    log = tmp_path / "log.json"
    day = "2026-12-21"
    assert _fill(log, [_run(1.0, 4.0), _run(2.0, 4.0)], day)
    assert _km(log, day) == [8.0]
