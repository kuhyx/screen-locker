"""An extra workout's side effects: which day it counts for, and its ledger row.

``_weekly_check.roll_extras`` decides, on every read, which day each workout
counts for. Two things cannot derive that and are handled here:

* the live credit, which must know whether the workout just logged raised
  today's count or a later day's (:func:`gained_day`);
* the signed workout ledger other programs read by ``completed_at``
  (:func:`settle_extras`): a moved workout's row is rewritten to one minute
  past midnight of the day it counts for.
"""

from __future__ import annotations

from datetime import date, datetime, time
import logging
from typing import TYPE_CHECKING, Any

import earned_time

from screen_locker import _earned
from screen_locker._bonus_lock import bonus_lock
from screen_locker._log_io import load_workout_log
from screen_locker._walk_supersede import drop_superseded
from screen_locker._weekly_check import (
    EXTRA_ROLLOVER_FROM,
    count_day_credits,
    roll_extras,
)
from screen_locker._workout_ledger import (
    atomic_write,
    credit_row,
    existing_rows,
    ledger_path,
)

if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence
    from pathlib import Path

_logger = logging.getLogger(__name__)

# Past midnight, so the row can never touch the previous day's window.
_LANDING_TIME = time(0, 1)


def gained_day(log_file: Path, workout_data: Mapping[str, Any]) -> str | None:
    """The day whose workout count the just-written ``workout_data`` raised.

    Not always the day the workout itself sits on: a workout on a day an
    earlier extra had covered stays there and pushes the extra on, so the day
    gained is the one that extra lands on. ``None`` when the log does not hold
    the entry or it raised nothing.
    """
    logs = load_workout_log(log_file)
    without: dict[str, list[dict[str, Any]]] = {}
    found = False
    for day, entries in logs.items():
        without[day] = [e for e in entries if e.get("workout_data") != workout_data]
        found = found or len(without[day]) != len(entries)
    if not found:
        _logger.warning(
            "The workout just credited is not in %s; assuming it counts for "
            "the day it was logged",
            log_file,
        )
        return None
    before = roll_extras(without)
    for day, entries in sorted(roll_extras(logs).items()):
        if count_day_credits(day, entries) > count_day_credits(
            day, before.get(day, [])
        ):
            return day
    return None


def landed_row(row: dict[str, Any], day: str) -> dict[str, Any]:
    """``row`` (unsigned) as the credit of ``day``, the day its workout moved to."""
    landing = datetime.combine(date.fromisoformat(day), _LANDING_TIME).astimezone()
    detail = {
        **row["detail"],
        "completed_at": str(landing.timestamp()),
        "moved_from": row["day"],
    }
    return {**row, "day": day, "detail": detail}


def ledger_rows(
    logs: Mapping[str, Sequence[dict[str, Any]]],
) -> dict[str, dict[str, Any]]:
    """``entry_id`` -> the unsigned row of every slot since the rollover began.

    ``logs`` holds each workout on the day it was done; the rows carry the day
    it counts for.
    """
    landing = {
        id(entry): day
        for day, entries in roll_extras(logs).items()
        for entry in entries
    }
    rows: dict[str, dict[str, Any]] = {}
    for day, entries in logs.items():
        if day < EXTRA_ROLLOVER_FROM:
            continue
        for index, entry in enumerate(entries):
            row = credit_row(day, entries, index)
            if row is None or row["entry_id"] in rows:
                continue
            lands = landing[id(entry)]
            rows[row["entry_id"]] = row if lands == day else landed_row(row, lands)
    return rows


def settle_extras(
    logs: Mapping[str, Sequence[dict[str, Any]]], path: Path | None = None
) -> tuple[str, ...]:
    """Re-date the ledger rows whose workout now counts for another day.

    Only rows already in the ledger are touched; returns their ids. Never
    raises: ``log.json`` stays the truth, a failure is logged and the next
    logged workout retries.
    """
    target = path or ledger_path()
    wanted = ledger_rows(drop_superseded(logs))
    if not wanted or not target.exists():
        return ()
    changed: list[str] = []
    try:
        key = _earned.HMAC_KEY_FILE.read_bytes().strip()
        with bonus_lock(target):
            rows = existing_rows(target)
            if rows is None:
                return ()
            for position, row in enumerate(rows):
                want = (
                    wanted.get(row.get("entry_id")) if isinstance(row, dict) else None
                )
                if want is None or row.get("day") == want["day"]:
                    continue
                want["hmac"] = earned_time.entry_signature(want, key)
                rows[position] = want
                changed.append(str(want["entry_id"]))
            if changed:
                atomic_write(target, rows)
    except (OSError, ValueError) as exc:
        _logger.warning(
            "Workout ledger %s NOT updated (%s) -- an extra workout still "
            "pays the day it was done there, not the day it moved to",
            target,
            exc,
        )
        return ()
    if changed:
        _logger.info("Workout ledger: moved extra workout(s) %s", ", ".join(changed))
    return tuple(changed)
