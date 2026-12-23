"""Tests for taking the runs and walks another PC checked into log.json."""

from __future__ import annotations

import json
import logging
from typing import TYPE_CHECKING
from unittest.mock import patch

from crdt_sync import Hlc, Record
import pytest

from screen_locker._run_sync import (
    build_run_entry,
    ingest_run_records,
    validate_run,
)
from screen_locker._sync_mixin import SyncMixin
from screen_locker._sync_records import _is_run_payload, _run_records
from screen_locker._weekly_check import load_credited_log
from screen_locker._workout_sync import pull_all_run_records

if TYPE_CHECKING:
    from pathlib import Path

_DAY = "2026-12-22"
_TODAY = "2026-12-23"
_FIRST_ID = f"runnerup_verified:{_DAY}"
_EXTRA_ID = f"runnerup_verified:{_DAY}#1797971643"


def _run(**overrides: object) -> dict:
    """A payload as the checking PC publishes it (workout_data, kind, date)."""
    payload: dict = {
        "kind": "runnerup_verified",
        "type": "runnerup_verified",
        "date": _DAY,
        "source": "Auto-scanned: Running: 5.8 km in 36 min",
        "distance_km": 5.8,
        "duration_minutes": 36.2,
        "completed_at": 1797965000.0,
    }
    payload.update(overrides)
    return payload


def _both() -> list[tuple[str, dict]]:
    """The day's first run, then its extra one, as the pull returns them."""
    extra = _run(completed_at=1797971643.0, workout_id=_EXTRA_ID, activity="walking")
    return [(_FIRST_ID, _run()), (_EXTRA_ID, extra)]


@pytest.fixture(autouse=True)
def _fixed_today() -> object:
    """Every test runs on 2026-12-23, the day after the two runs."""
    with (
        patch("screen_locker._run_sync.today_str", return_value=_TODAY),
        patch("screen_locker._sync_mixin.today_str", return_value=_TODAY),
    ):
        yield


class TestValidateRun:
    """This PC holds the numbers against its own bar again."""

    def test_accepts_a_run_that_is_long_enough_in_distance(self) -> None:
        """3.5 km in ten minutes counts by its distance."""
        ok, detail = validate_run(_run(distance_km=3.5, duration_minutes=10))
        assert ok
        assert "3.5 km" in detail

    def test_accepts_a_walk_that_is_long_enough_in_time(self) -> None:
        """Two kilometres in forty minutes count by the moving time."""
        assert validate_run(_run(distance_km=2, duration_minutes=40))[0]

    def test_rejects_a_run_under_both_bars(self) -> None:
        """One kilometre in ten minutes does not count."""
        ok, detail = validate_run(_run(distance_km=1, duration_minutes=10))
        assert not ok
        assert "under this PC's bar" in detail

    @pytest.mark.parametrize("field", ["distance_km", "duration_minutes"])
    @pytest.mark.parametrize("value", [None, "5.8", True])
    def test_rejects_a_record_with_no_number(self, field: str, value: object) -> None:
        """A missing number, a text or a bool cannot be checked."""
        ok, detail = validate_run(_run(**{field: value}))
        assert not ok
        assert "no distance_km and duration_minutes" in detail


class TestBuildRunEntry:
    """The entry is the one the checking PC wrote, marked as synced."""

    def test_the_first_run_of_a_day_carries_no_id_of_its_own(self) -> None:
        """The backfill tells the first run from an extra one by that."""
        entry = build_run_entry(_FIRST_ID, _DAY, _run())
        assert "workout_id" not in entry
        assert entry["type"] == "runnerup_verified"
        assert entry["origin"] == "sync"
        assert entry["distance_km"] == 5.8
        assert "kind" not in entry
        assert "date" not in entry

    def test_an_extra_run_keeps_its_record_id(self) -> None:
        """The extra run is filed under the id both PCs share."""
        entry = build_run_entry(_EXTRA_ID, _DAY, _both()[1][1])
        assert entry["workout_id"] == _EXTRA_ID
        assert entry["activity"] == "walking"


class TestIngestRunRecords:
    """Runs land under their own day, once, in the checking PC's order."""

    def test_the_extra_run_counts_for_the_next_day(self, tmp_path: Path) -> None:
        """The Yoga case: after the sync, today has its workout."""
        log = tmp_path / "log.json"
        assert ingest_run_records(log, _both()) == [_FIRST_ID, _EXTRA_ID]
        credited = load_credited_log(log)
        assert [e["workout_id"] for e in credited[_DAY]] == [_FIRST_ID]
        assert [e["workout_id"] for e in credited[_TODAY]] == [_EXTRA_ID]

    def test_a_second_sync_adds_nothing(self, tmp_path: Path) -> None:
        """The 15-minute timer sees every record again."""
        log = tmp_path / "log.json"
        ingest_run_records(log, _both())
        seen: list[dict] = []
        assert not ingest_run_records(
            log, _both(), on_ingested=lambda entry, _prior: seen.append(entry)
        )
        assert not seen

    def test_an_own_run_is_not_filed_twice(self, tmp_path: Path) -> None:
        """The record of the PC's own entry comes back through the pull."""
        log = tmp_path / "log.json"
        own = {"workout_data": {"type": "runnerup_verified", "distance_km": 5.8}}
        log.write_text(json.dumps({_DAY: [own]}))
        assert not ingest_run_records(log, [(_FIRST_ID, _run())])
        assert len(json.loads(log.read_text())[_DAY]) == 1

    def test_the_callback_gets_the_prior_entries(self, tmp_path: Path) -> None:
        """The extra run's callback sees the first run as the day's prior entry."""
        seen: list[tuple[dict, list[dict]]] = []
        ingest_run_records(
            tmp_path / "log.json",
            _both(),
            on_ingested=lambda entry, prior: seen.append((entry, prior)),
        )
        assert [len(prior) for _entry, prior in seen] == [0, 1]

    @pytest.mark.parametrize("bad", [None, 7, "22.12.2026", "2026-12-24"])
    def test_a_record_with_no_usable_date_is_skipped_and_said(
        self, tmp_path: Path, caplog: pytest.LogCaptureFixture, bad: object
    ) -> None:
        """No date, a bad one, or one after today: nothing is filed."""
        with caplog.at_level(logging.WARNING):
            assert not ingest_run_records(
                tmp_path / "log.json", [(_FIRST_ID, _run(date=bad))]
            )
        assert _FIRST_ID in caplog.text

    def test_a_record_under_the_bar_is_skipped_and_said(
        self, tmp_path: Path, caplog: pytest.LogCaptureFixture
    ) -> None:
        """A record from before the numbers existed does not count here."""
        old = _run()
        del old["distance_km"]
        with caplog.at_level(logging.WARNING):
            assert not ingest_run_records(tmp_path / "log.json", [(_FIRST_ID, old)])
        assert "does NOT count here" in caplog.text


class TestPullAllRunRecords:
    """Runs come from every device log, oldest first."""

    def test_no_sync_client_gives_nothing_and_says_so(
        self, caplog: pytest.LogCaptureFixture
    ) -> None:
        """A PC with no session pulls no runs, at warning."""
        with (
            patch("screen_locker._workout_sync.sync_client", return_value=None),
            caplog.at_level(logging.WARNING),
        ):
            assert pull_all_run_records() == []
        assert "will NOT count on this PC" in caplog.text

    def test_the_records_come_in_the_order_they_were_written(self) -> None:
        """The extra run is listed first in the store but was written second."""
        first, extra = _both()
        merged = {
            extra[0]: (extra[1], Hlc.new_tick("pc", wall_time_ms=2000)),
            first[0]: (first[1], Hlc.new_tick("pc", wall_time_ms=1000)),
        }
        with (
            patch("screen_locker._workout_sync.sync_client", return_value=object()),
            patch(
                "screen_locker._workout_sync._merge_device_records",
                return_value=merged,
            ),
        ):
            assert pull_all_run_records() == [first, extra]

    def test_only_checked_runs_are_taken_from_a_device_log(self) -> None:
        """A session and a manual workout in the same log are not runs."""
        hlc = Hlc.new_tick("pc", wall_time_ms=1000)
        log = {
            rid: Record(id=rid, fields={"payload": (payload, hlc)}).to_dict()
            for rid, payload in (
                (_FIRST_ID, _run()),
                ("session", {"exercises": [], "date": _DAY}),
                ("manual", {"kind": "manual_workout", "date": _DAY}),
            )
        }
        assert list(_run_records(json.dumps(log))) == [_FIRST_ID]
        assert not _is_run_payload("runnerup_verified")


class _Host(SyncMixin):
    """The mixin with the two neighbours it calls replaced by recorders."""

    def __init__(self, log_file: Path) -> None:
        self.log_file = log_file
        self.workout_data: dict = {}
        self.paid: list[str] = []
        self.logged_at_scan: list[str] = []

    def _credit_ingested_workout(self, entry: dict, prior_entries: list[dict]) -> None:
        self.paid.append(str(entry.get("workout_id", _FIRST_ID)))
        assert isinstance(prior_entries, list)

    def _scan_and_fill_week_runnerup(self, log_file: Path, on_ingested: object) -> int:
        assert on_ingested is not None
        self.logged_at_scan = sorted(json.loads(log_file.read_text()))
        return 0


class TestSyncMixinRuns:
    """The sync pass and the startup take the synced runs before the scan."""

    def test_only_the_run_that_counts_for_today_is_paid(self, tmp_path: Path) -> None:
        """The first run was paid on its day by the PC that checked it."""
        host = _Host(tmp_path / "log.json")
        with patch(
            "screen_locker._sync_mixin.pull_all_run_records", return_value=_both()
        ):
            host._auto_fill_week_runnerup_bonus()
        assert host.paid == [_EXTRA_ID]
        assert host.logged_at_scan == [_DAY]
        assert host.workout_data == {}
