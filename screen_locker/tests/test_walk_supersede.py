"""A planned manual walk gives way to the GPS walk that actually happened.

2026-12-06: the 11-30 and 12-04 manual walks filled the week's two manual
slots although both were then walked with GPS, and each counted twice
(credit and diet-guard kcal). The 12-04 one ran 23:44-00:43, credited 12-05.
"""

from __future__ import annotations

from datetime import datetime
import json
from typing import TYPE_CHECKING, Any
from unittest.mock import patch

import pytest

from screen_locker import _walk_supersede_settle
from screen_locker._credit_slot import CreditSlot, credit_slot
from screen_locker._log_io import load_workout_log
from screen_locker._log_mixin import write_signed_entry
from screen_locker._manual_workout_types import count_in_window
from screen_locker._sync_tombstones import tombstone_records
from screen_locker._walk_supersede import (
    drop_superseded,
    drop_superseded_day,
    is_manual_walk,
    manual_record_id,
    superseded_manual_ids,
    walked_days,
)
from screen_locker._walk_supersede_settle import remove_ledger_rows, settle_superseded
from screen_locker._workout_ledger import ledger_path

if TYPE_CHECKING:
    from pathlib import Path


def _walk(day: str, start: str = "18:30", activity: str = "walking") -> dict[str, Any]:
    return {
        "workout_id": f"manual:{day}T{start}",
        "workout_data": {
            "type": "manual_workout",
            "sport": "other",
            "activity_type": activity,
            "start_time": start,
        },
    }


def _gps(day: str, end: str | None = None, minutes: float = 40.0) -> dict[str, Any]:
    data: dict[str, Any] = {"type": "runnerup_verified", "duration_minutes": minutes}
    if end is not None:
        data["completed_at"] = datetime.fromisoformat(end).astimezone().timestamp()
    return {"workout_id": f"runnerup_verified:{day}", "workout_data": data}


def _write_log(path: Path, log: dict[str, list[dict[str, Any]]]) -> None:
    path.write_text(json.dumps(log))


class TestRule:
    """Which manual entries a GPS walk supersedes."""

    def test_only_manual_walks_are_walks(self) -> None:
        assert is_manual_walk({"type": "manual_workout", "activity_type": "Walked"})
        assert not is_manual_walk({"type": "manual_workout", "activity_type": "padel"})
        assert not is_manual_walk({"type": "runnerup_verified"})
        assert not is_manual_walk(None)

    def test_same_day_gps_walk_supersedes(self) -> None:
        log = {"2026-11-30": [_walk("2026-11-30"), _gps("2026-11-30")]}
        assert superseded_manual_ids(log) == {
            "manual:2026-11-30T18:30": "runnerup_verified:2026-11-30"
        }
        assert drop_superseded(log) == {"2026-11-30": [_gps("2026-11-30")]}

    def test_walk_across_midnight_supersedes_the_day_it_started(self) -> None:
        gps = _gps("2026-12-05", end="2026-12-05T00:43", minutes=59.2)
        log = {"2026-12-04": [_walk("2026-12-04")], "2026-12-05": [gps]}
        assert walked_days(log) == {
            "2026-12-05": "runnerup_verified:2026-12-05",
            "2026-12-04": "runnerup_verified:2026-12-05",
        }
        assert drop_superseded(log) == {"2026-12-05": [gps]}

    def test_next_day_walk_that_started_that_day_leaves_the_manual(self) -> None:
        """11-10's manual stays: the 11-11 walk ran 01:33-02:10."""
        gps = _gps("2026-11-11", end="2026-11-11T02:10", minutes=37.0)
        log = {"2026-11-10": [_walk("2026-11-10")], "2026-11-11": [gps]}
        assert superseded_manual_ids(log) == {}

    def test_start_two_days_back_is_ignored(self) -> None:
        gps = _gps("2026-12-05", end="2026-12-05T00:10", minutes=60 * 30)
        assert walked_days({"2026-12-05": [gps]}) == {
            "2026-12-05": "runnerup_verified:2026-12-05"
        }

    def test_unusable_stamp_covers_only_its_own_day(self) -> None:
        gps = _gps("2026-12-05")
        gps["workout_data"]["completed_at"] = "soon"
        assert set(walked_days({"2026-12-05": [gps]})) == {"2026-12-05"}

    def test_numeric_string_stamp_still_reaches_back(self) -> None:
        gps = _gps("2026-12-05", end="2026-12-05T00:43", minutes=59.0)
        data = gps["workout_data"]
        data["completed_at"] = str(data["completed_at"])
        assert set(walked_days({"2026-12-05": [gps]})) == {"2026-12-04", "2026-12-05"}

    @pytest.mark.parametrize("bad", [None, True, [1]])
    def test_missing_or_odd_stamp_covers_only_its_own_day(self, bad: object) -> None:
        gps = _gps("2026-12-05")
        gps["workout_data"]["completed_at"] = bad
        assert set(walked_days({"2026-12-05": [gps]})) == {"2026-12-05"}

    def test_date_shaped_non_date_key_covers_only_itself(self) -> None:
        assert set(walked_days({"2026-13-45": [_gps("2026-13-45")]})) == {"2026-13-45"}

    def test_other_sports_and_gps_free_days_stay(self) -> None:
        padel = _walk("2026-11-30", activity="padel")
        log = {
            "2026-11-30": [padel, _gps("2026-11-30")],
            "2026-11-29": [_walk("2026-11-29")],
        }
        assert drop_superseded(log) == log

    def test_ids_fall_back_to_the_derived_shape(self) -> None:
        walk = _walk("2026-11-30")
        del walk["workout_id"]
        gps = _gps("2026-11-30")
        del gps["workout_id"]
        assert manual_record_id("2026-11-30", walk) == "manual:2026-11-30T18:30"
        assert manual_record_id("d", {"workout_data": None}) == "manual:dT"
        assert superseded_manual_ids({"2026-11-30": [walk, gps]}) == {
            "manual:2026-11-30T18:30": "runnerup_verified:2026-11-30"
        }

    def test_one_day_view_under_a_placeholder_label(self) -> None:
        assert drop_superseded_day([_walk("x"), _gps("x")]) == [_gps("x")]


class TestReaders:
    """The loader hides superseded walks; the writer and budget follow."""

    def test_loader_hides_unless_asked(self, tmp_path: Path) -> None:
        log_file = tmp_path / "log.json"
        _write_log(log_file, {"2026-11-30": [_walk("2026-11-30"), _gps("2026-11-30")]})
        assert len(load_workout_log(log_file)["2026-11-30"]) == 1
        full = load_workout_log(log_file, include_superseded=True)
        assert len(full["2026-11-30"]) == 2

    def test_budget_slot_comes_back(self, tmp_path: Path) -> None:
        log_file = tmp_path / "log.json"
        _write_log(
            log_file,
            {
                "2026-11-30": [_walk("2026-11-30"), _gps("2026-11-30")],
                "2026-12-04": [_walk("2026-12-04")],
            },
        )
        assert count_in_window(log_file, 7, today="2026-12-06") == 1

    def test_gps_after_manual_earns_no_second_credit(self) -> None:
        assert credit_slot([_walk("d")], _gps("d")["workout_data"]) is (
            CreditSlot.OCCUPIED
        )

    def test_manual_after_gps_earns_nothing(self) -> None:
        assert credit_slot([_gps("d")], _walk("d")["workout_data"]) is (
            CreditSlot.OCCUPIED
        )

    def test_writer_keeps_the_hidden_entry_on_disk(self, tmp_path: Path) -> None:
        log_file = tmp_path / "log.json"
        _write_log(log_file, {"2026-11-30": [_walk("2026-11-30")]})
        with patch.object(_walk_supersede_settle, "_device_id", return_value="pc"):
            result = write_signed_entry(
                log_file, "2026-11-30", _gps("2026-11-30")["workout_data"]
            )
        assert result.appended
        assert len(result.prior_entries) == 1
        on_disk = json.loads(log_file.read_text())["2026-11-30"]
        assert [e["workout_data"]["type"] for e in on_disk] == [
            "manual_workout",
            "runnerup_verified",
        ]
        assert "manual:2026-11-30T18:30" in tombstone_records()


class TestSettle:
    """Tombstones for the phone, and the signed ledger row removed."""

    def _ledger(self, ids: list[str]) -> Path:
        path = ledger_path()
        path.parent.mkdir(parents=True, exist_ok=True)
        rows = [{"kind": "credit", "entry_id": i, "hmac": "x"} for i in ids]
        path.write_text(json.dumps({"entries": [*rows, "junk"]}))
        return path

    def test_settles_once(self) -> None:
        path = self._ledger(["manual:2026-11-30T18:30", "runnerup_verified:2026-11-30"])
        log = {"2026-11-30": [_walk("2026-11-30"), _gps("2026-11-30")]}
        with patch.object(_walk_supersede_settle, "_device_id", return_value="pc"):
            first = settle_superseded(log)
            again = settle_superseded(log)
        assert first.tombstoned == ("manual:2026-11-30T18:30",)
        assert first.ledger_rows_removed == ("manual:2026-11-30T18:30",)
        assert again == _walk_supersede_settle.SettleResult((), ())
        rows = json.loads(path.read_text())["entries"]
        assert [r["entry_id"] for r in rows if isinstance(r, dict)] == [
            "runnerup_verified:2026-11-30"
        ]

    def test_nothing_to_settle(self) -> None:
        assert settle_superseded({}) == _walk_supersede_settle.SettleResult((), ())
        assert remove_ledger_rows({"manual:x"}) == ()

    def test_no_device_id_skips_tombstones_loudly(self, caplog: Any) -> None:
        log = {"d": [_walk("d"), _gps("d")]}
        with patch.object(
            _walk_supersede_settle, "device_identity", side_effect=OSError("gone")
        ):
            assert settle_superseded(log).tombstoned == ()
        assert "NOT tombstoned" in caplog.text

    def test_real_device_id_is_used(self) -> None:
        assert _walk_supersede_settle._device_id()

    def test_tombstone_write_failure_is_loud(self, caplog: Any) -> None:
        log = {"d": [_walk("d"), _gps("d")]}
        with (
            patch.object(_walk_supersede_settle, "_device_id", return_value="pc"),
            patch.object(
                _walk_supersede_settle, "add_tombstone", side_effect=OSError("ro")
            ),
        ):
            assert settle_superseded(log).tombstoned == ()
        assert "still counts it" in caplog.text

    def test_malformed_ledger_is_left_alone(self) -> None:
        path = ledger_path()
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"rows": []}))
        assert remove_ledger_rows({"manual:x"}) == ()

    def test_unreadable_ledger_is_loud(self, caplog: Any) -> None:
        path = ledger_path()
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("{not json")
        assert remove_ledger_rows({"manual:x"}) == ()
        assert "NOT updated" in caplog.text

    def test_row_not_in_ledger(self) -> None:
        self._ledger(["runnerup_verified:2026-11-30"])
        assert remove_ledger_rows({"manual:x"}) == ()
