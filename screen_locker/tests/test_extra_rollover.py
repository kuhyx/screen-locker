"""An extra workout moves to the next day and is granted there."""

from __future__ import annotations

from datetime import UTC, date, datetime
import json
from typing import TYPE_CHECKING, Any
from unittest.mock import patch

import earned_time
import pytest

from screen_locker import _earned, _extra_settle
from screen_locker._compliance_predicates import has_logged_today
from screen_locker._extra_settle import gained_day, settle_extras
from screen_locker._log_mixin import write_signed_entry
from screen_locker._shutdown_target import day_credit_count
from screen_locker._weekly_check import (
    count_day_credits,
    count_weekly_workouts,
    load_credited_log,
    roll_extras,
)
from screen_locker._workout_ledger import ledger_path

if TYPE_CHECKING:
    from pathlib import Path

    from screen_locker.screen_lock import ScreenLocker

DAYS = [f"2027-01-{n:02d}" for n in range(11, 18)]  # Mon..Sun


def _run(name: str) -> dict[str, Any]:
    return {
        "timestamp": "2027-01-11T10:00:00+00:00",
        "workout_id": name,
        "workout_data": {"type": "runnerup_verified", "source": name},
    }


def _strong(kind: str) -> dict[str, Any]:
    return {"workout_id": kind, "workout_data": {"type": kind}}


def _where(logs: dict[str, list[dict[str, Any]]]) -> dict[str, list[str]]:
    return {d: [e["workout_id"] for e in v] for d, v in roll_extras(logs).items()}


def test_the_extra_moves_to_the_next_day() -> None:
    assert _where({DAYS[0]: [_run("a"), _run("b")]}) == {
        DAYS[0]: ["a"],
        DAYS[1]: ["b"],
    }


def test_a_workout_on_the_covered_day_pushes_the_extra_on() -> None:
    logs = {DAYS[0]: [_run("a"), _run("b")], DAYS[1]: [_run("c")]}
    assert _where(logs) == {DAYS[0]: ["a"], DAYS[1]: ["c"], DAYS[2]: ["b"]}


def test_two_extras_take_two_days_and_a_gap_is_left_alone() -> None:
    logs = {DAYS[0]: [_run("a"), _run("b"), _run("c")], DAYS[5]: [_run("d")]}
    assert _where(logs) == {
        DAYS[0]: ["a"],
        DAYS[1]: ["b"],
        DAYS[2]: ["c"],
        DAYS[5]: ["d"],
    }


def test_one_stronglifts_session_logged_twice_is_not_an_extra() -> None:
    both = [_strong("phone_verified"), _strong("pc_workout_verified")]
    assert list(_where({DAYS[0]: both})) == [DAYS[0]]
    moved = roll_extras({DAYS[0]: [_run("a"), *both]})
    assert len(moved[DAYS[1]]) == 2
    assert count_day_credits(DAYS[1], moved[DAYS[1]]) == 1


def test_a_skip_marker_does_not_block_or_move() -> None:
    skip = _strong("relaxed_day_skip")
    logs = {DAYS[0]: [_run("a"), _run("b")], DAYS[1]: [skip]}
    assert _where(logs)[DAYS[1]] == ["relaxed_day_skip", "b"]


def test_days_before_the_rollover_and_bad_keys_are_untouched() -> None:
    logs = {"2026-12-21": [_run("a"), _run("b")], "junk": [_run("c")]}
    assert _where(logs) == {"2026-12-21": ["a", "b"], "junk": ["c"]}


def _write(log: Path, day: str, name: str) -> dict[str, str]:
    data = {"type": "runnerup_verified", "source": name, "workout_id": name}
    write_signed_entry(log, day, data)
    return data


def test_every_reader_grants_the_next_day(tmp_path: Path) -> None:
    log = tmp_path / "log.json"
    _write(log, DAYS[0], "a")
    assert not has_logged_today(log, today=DAYS[1])
    _write(log, DAYS[0], "b")
    assert has_logged_today(log, today=DAYS[1])
    assert not has_logged_today(log, today=DAYS[2])
    assert [day_credit_count(log, date.fromisoformat(d)) for d in DAYS[:3]] == [1, 1, 0]
    monday, tuesday = (datetime(2027, 1, n, 12, tzinfo=UTC) for n in (11, 12))
    assert count_weekly_workouts(log, today=monday) == 1
    assert count_weekly_workouts(log, today=tuesday) == 2
    # The file itself keeps both on the day they were done.
    assert list(json.loads(log.read_text())) == [DAYS[0]]
    assert list(load_credited_log(log)) == DAYS[:2]


def test_gained_day(tmp_path: Path) -> None:
    log = tmp_path / "log.json"
    first = _write(log, DAYS[0], "a")
    assert gained_day(log, first) == DAYS[0]
    assert gained_day(log, _write(log, DAYS[0], "b")) == DAYS[1]
    # Tuesday was covered: working out there gains Wednesday.
    assert gained_day(log, _write(log, DAYS[1], "c")) == DAYS[2]
    assert gained_day(log, {"type": "runnerup_verified"}) is None


@pytest.fixture
def key(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    path = tmp_path / "hmac.key"
    path.write_bytes(b"secret")
    monkeypatch.setattr(_earned, "HMAC_KEY_FILE", path)
    monkeypatch.setattr(_earned, "LEDGER_HOME", tmp_path / "home")
    return path


def _units(key: Path, day: str) -> int | None:
    return earned_time.credit_units(
        earned_time.WORKOUT, ledger_path(), key, date.fromisoformat(day)
    )


def test_the_ledger_pays_the_day_it_moved_to(tmp_path: Path, key: Path) -> None:
    log = tmp_path / "log.json"
    noon = datetime(2027, 1, 11, 12).astimezone().timestamp()
    for name in ("a", "b"):
        write_signed_entry(
            log,
            DAYS[0],
            {"type": "runnerup_verified", "workout_id": name, "completed_at": noon},
        )
    assert [_units(key, d) for d in DAYS[:3]] == [1, 1, 0]
    write_signed_entry(
        log,
        DAYS[1],
        {"type": "runnerup_verified", "workout_id": "c", "completed_at": noon + 86400},
    )
    assert [_units(key, d) for d in DAYS[:4]] == [1, 1, 1, 0]
    assert settle_extras(json.loads(log.read_text())) == ()


def test_an_unwritable_ledger_is_logged(
    tmp_path: Path, key: Path, caplog: pytest.LogCaptureFixture
) -> None:
    log = tmp_path / "log.json"
    _write(log, DAYS[0], "a")
    logs = {DAYS[0]: [_run("a"), _run("b")]}
    key.unlink()
    assert settle_extras(logs) == ()
    assert "NOT updated" in caplog.text
    key.write_bytes(b"secret")
    ledger_path().write_text("{}")
    assert settle_extras(logs) == ()


@pytest.mark.parametrize(("today", "paid"), [(DAYS[0], False), (DAYS[1], True)])
def test_the_live_credit_pays_only_the_day_it_lands_on(
    bare_locker: ScreenLocker, tmp_path: Path, today: str, *, paid: bool
) -> None:
    locker = bare_locker
    locker.log_file = tmp_path / "log.json"
    first = _write(locker.log_file, DAYS[0], "a")
    data = {"type": "runnerup_verified", "source": "b", "workout_id": "b"}
    prior = write_signed_entry(locker.log_file, DAYS[0], data).prior_entries
    assert prior[0]["workout_data"] == first
    locker.workout_data = data
    with (
        patch("screen_locker._workout_credit.today_str", return_value=today),
        patch("screen_locker._credit_notify.send_notification") as toast,
        patch.object(locker, "_read_shutdown_config", return_value=(1200, 1200, 300)),
        patch.object(
            locker, "_adjust_shutdown_time_later", return_value=True
        ) as first_pay,
        patch.object(locker, "_adjust_shutdown_time_by") as further_pay,
    ):
        credit = locker._apply_credit_for_written_entry(prior)
    assert credit.shutdown_adjusted is paid
    assert first_pay.called is paid
    further_pay.assert_not_called()
    assert credit.moved_to == (None if paid else DAYS[1])
    moved = [c for c in toast.call_args_list if DAYS[1] in c.args[1]]
    assert len(moved) == (0 if paid else 1)


@pytest.fixture
def bare_locker() -> ScreenLocker:
    from screen_locker.screen_lock import ScreenLocker

    return object.__new__(ScreenLocker)


def test_settle_without_a_ledger_does_nothing(key: Path) -> None:
    assert _extra_settle.settle_extras({DAYS[0]: [_run("a")]}) == ()
