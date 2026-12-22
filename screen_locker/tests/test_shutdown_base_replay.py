"""Tests for the daily reset replaying today's already-earned shutdown credit.

Guards the 2026-09-13 failure: a manual workout logged at 00:02 earned its
hours against the previous day's config, the 09:15 base reset wiped them, and
the bar sat at 21:00 with a counted workout on disk. The reset must now write
``base + what today's log has earned``, counted by the same credit rule as the
weekly total so a synced duplicate of one workout earns once.
"""

from __future__ import annotations

import json
from typing import TYPE_CHECKING, Any
from unittest.mock import MagicMock

import pytest

from screen_locker._day import today_str
from screen_locker._shutdown_base import (
    base_minutes,
    reset_to_base_if_new_day,
    today_credit_count,
)
from screen_locker._weekly_check import (
    count_day_credits,
    credit_key,
    day_workout_index,
)
from screen_locker._workout_credit import earned_shutdown_bonus_minutes

if TYPE_CHECKING:
    from pathlib import Path

_DAY = "2026-09-13"


def _manual(workout_id: str, *, sync_record_id: str | None = None) -> dict[str, Any]:
    """Build a manual_workout entry, optionally stamped as a synced copy."""
    data: dict[str, Any] = {"type": "manual_workout", "source": "football 11v11"}
    if sync_record_id is not None:
        data["sync_record_id"] = sync_record_id
    return {
        "timestamp": f"{_DAY}T07:40:06+00:00",
        "workout_data": data,
        "workout_id": workout_id,
    }


def _real_2026_09_13() -> list[dict[str, Any]]:
    """The two entries log.json held for 2026-09-13: one football, twice."""
    return [
        _manual("manual:2026-09-12T14:30"),
        _manual("manual:2026-09-13T14:30", sync_record_id="manual:2026-09-12T14:30"),
    ]


def _write_log(log_file: Path, day: str, entries: list[dict[str, Any]]) -> Path:
    """Write a log.json holding the given entries under one day and return its path."""
    log_file.write_text(json.dumps({day: entries}))
    return log_file


@pytest.mark.usefixtures("pre_ladder")
class TestEarnedShutdownBonusMinutes:
    """First credit is worth 2h, every further one 1h."""

    def test_no_credits_earn_nothing(self) -> None:
        """Zero credits earn zero minutes."""
        assert not earned_shutdown_bonus_minutes(0)

    def test_negative_is_treated_as_nothing(self) -> None:
        """A negative credit count earns zero minutes instead of a negative bonus."""
        assert not earned_shutdown_bonus_minutes(-1)

    def test_first_credit_is_two_hours(self) -> None:
        """The first credit is worth 120 minutes."""
        assert earned_shutdown_bonus_minutes(1) == 120

    def test_further_credits_add_one_hour_each(self) -> None:
        """Each credit after the first adds 60 minutes, so three earn 240."""
        assert earned_shutdown_bonus_minutes(3) == 240


class TestSyncedCopySharesCredit:
    """A sync re-ingesting an entry already on the day is the same workout."""

    def test_real_day_counts_one_credit(self) -> None:
        """The real 2026-09-13 log, a workout plus its synced copy, counts as one credit."""
        assert count_day_credits(_DAY, _real_2026_09_13()) == 1

    def test_copy_and_original_share_a_key(self) -> None:
        """A synced copy and its original produce the same credit key."""
        entries = _real_2026_09_13()
        index = day_workout_index(entries)
        assert credit_key(_DAY, 0, entries[0], index) == credit_key(
            _DAY, 1, entries[1], index
        )

    def test_sync_id_naming_an_absent_entry_stays_separate(self) -> None:
        """A synced manual whose source is NOT on this day is its own workout."""
        entries = [
            _manual("manual:2026-09-13T08:00"),
            _manual(
                "manual:2026-09-13T18:00", sync_record_id="manual:2026-09-13T18:00"
            ),
        ]
        assert count_day_credits(_DAY, entries) == 2

    def test_two_genuine_manual_workouts_still_both_count(self) -> None:
        """Two distinct manual workouts on one day each count as a credit."""
        entries = [
            _manual("manual:2026-09-13T08:00"),
            _manual("manual:2026-09-13T18:00"),
        ]
        assert count_day_credits(_DAY, entries) == 2

    def test_without_sibling_index_keys_by_position(self) -> None:
        """Without a sibling index the credit key falls back to the entry's position."""
        copy = _real_2026_09_13()[1]
        assert credit_key(_DAY, 3, copy) == ("manual_workout", f"{_DAY}#3")

    def test_day_workout_index_skips_entries_without_an_id(self) -> None:
        """Entries lacking a workout id are left out of the day index."""
        entries = [{"workout_data": {"type": "x"}}, _manual("manual:2026-09-13T08:00")]
        assert day_workout_index(entries) == {"manual:2026-09-13T08:00": 1}

    def test_day_workout_index_keeps_the_first_position_of_a_repeated_id(self) -> None:
        """A repeated workout id maps to the position of its first occurrence."""
        entries = [
            _manual("manual:2026-09-13T08:00"),
            _manual("manual:2026-09-13T08:00"),
        ]
        assert day_workout_index(entries) == {"manual:2026-09-13T08:00": 0}

    def test_non_string_sync_id_is_ignored(self) -> None:
        """A non-string sync_record_id is ignored, so the entry keeps its positional key."""
        entry = _manual("manual:2026-09-13T08:00")
        entry["workout_data"]["sync_record_id"] = 42
        assert credit_key(_DAY, 0, entry, {"42": 5}) == ("manual_workout", f"{_DAY}#0")


@pytest.mark.usefixtures("pre_ladder")
class TestTodayCreditCount:
    """The log -> credit count the reset hands to the registry."""

    def test_real_day_counts_one_workout_worth_two_hours(self, tmp_path: Path) -> None:
        """The real 2026-09-13 log yields one credit worth 120 minutes."""
        log = _write_log(tmp_path / "log.json", _DAY, _real_2026_09_13())
        assert today_credit_count(log, _DAY) == 1
        assert earned_shutdown_bonus_minutes(today_credit_count(log, _DAY)) == 120

    def test_day_absent_from_log_counts_nothing(self, tmp_path: Path) -> None:
        """A log with no entry for today yields zero credits."""
        log = _write_log(tmp_path / "log.json", "2026-09-12", _real_2026_09_13())
        assert not today_credit_count(log, _DAY)

    def test_non_dict_entries_are_ignored(self, tmp_path: Path) -> None:
        """Garbage non-dict entries are skipped while valid ones still count."""
        log = tmp_path / "log.json"
        log.write_text(
            json.dumps({_DAY: ["garbage", _manual("manual:2026-09-13T08:00")]})
        )
        assert today_credit_count(log, _DAY) == 1


@pytest.mark.usefixtures("pre_ladder")
class TestResetReplaysTodaysCredit:
    """reset_to_base_if_new_day writes base + earned, capped at the ceiling."""

    def _mixin(self) -> MagicMock:
        mixin = MagicMock()
        mixin._read_shutdown_config.return_value = (20, 20, 300)
        mixin._write_shutdown_config.return_value = True
        return mixin

    def _state(self, tmp_path: Path) -> Path:
        state = tmp_path / "state.json"
        state.write_text(json.dumps({"last_reset_date": "2000-01-01"}))
        return state

    def test_writes_base_plus_todays_earned_hours(self, tmp_path: Path) -> None:
        """The 2026-09-13 case: base + one football (2h), not the bare base."""
        log = _write_log(tmp_path / "log.json", today_str(), _real_2026_09_13())
        mixin = self._mixin()
        assert (
            reset_to_base_if_new_day(self._state(tmp_path), mixin, log_file=log) is True
        )
        mixin._write_shutdown_config.assert_called_once_with(
            base_minutes() + 120, base_minutes() + 120, 300, restore=True
        )

    def test_without_log_file_writes_plain_base(self, tmp_path: Path) -> None:
        """With no log file the reset writes the bare base hour."""
        mixin = self._mixin()
        assert reset_to_base_if_new_day(self._state(tmp_path), mixin) is True
        base = base_minutes()
        mixin._write_shutdown_config.assert_called_once_with(
            base, base, 300, restore=True
        )

    def test_empty_day_writes_plain_base(self, tmp_path: Path) -> None:
        """A log with nothing for today makes the reset write the bare base hour."""
        log = _write_log(tmp_path / "log.json", "2000-01-01", _real_2026_09_13())
        mixin = self._mixin()
        assert (
            reset_to_base_if_new_day(self._state(tmp_path), mixin, log_file=log) is True
        )
        base = base_minutes()
        mixin._write_shutdown_config.assert_called_once_with(
            base, base, 300, restore=True
        )

    def test_extra_workouts_do_not_raise_the_day_they_were_done(
        self, tmp_path: Path
    ) -> None:
        """Three extras move to the next days: the reset pays the first only."""
        entries = [
            *_real_2026_09_13(),
            _manual("manual:2026-09-13T12:00"),
            _manual("manual:2026-09-13T18:00"),
            _manual("manual:2026-09-13T20:00"),
        ]
        log = _write_log(tmp_path / "log.json", today_str(), entries)
        mixin = self._mixin()
        assert reset_to_base_if_new_day(self._state(tmp_path), mixin, log_file=log)
        alone = self._mixin()
        one = _write_log(tmp_path / "one.json", today_str(), _real_2026_09_13())
        assert reset_to_base_if_new_day(tmp_path / "s2.json", alone, log_file=one)
        assert (
            mixin._write_shutdown_config.call_args
            == alone._write_shutdown_config.call_args
        )

    def test_state_file_records_only_the_date(self, tmp_path: Path) -> None:
        """Tomorrow's reset must start from the constant, not from today's total."""
        log = _write_log(tmp_path / "log.json", today_str(), _real_2026_09_13())
        state = self._state(tmp_path)
        reset_to_base_if_new_day(state, self._mixin(), log_file=log)
        assert json.loads(state.read_text()) == {"last_reset_date": today_str()}
