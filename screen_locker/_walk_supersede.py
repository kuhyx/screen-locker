"""A planned manual walk gives way to the GPS walk that actually happened.

kuhy logs a walk ahead of time on the manual form (``manual_workout``, sport
``other``, an activity like "walking") and then walks it with the workout app
recording, which the PC credits as ``runnerup_verified``. Both counted: two
credits and two sessions of diet-guard exercise kcal for one walk, and the
manual held one of the two weekly manual slots (2026-12-06: the 11-30 and
12-04 walks filled the week's budget, both later recorded with GPS).

The rule (kuhy, 2026-12-06): a manual walk filed under day D is *superseded*
when a RunnerUp credit covers D -- filed under D, or filed under the next day
but started on D (the 12-04 walk ran 23:44-00:43 and is credited to 12-05,
the day it ended). Every manual walk such a credit covers gives way: a day's
RunnerUp credit is already the sum of all its legs. Only walks: a manual
padel or table-tennis session is a different workout, whatever ran that day.
A walk too short to earn its RunnerUp credit writes no entry, so the manual
keeps counting.

Derived, never stored: the signed ``log.json`` keeps both entries, and
:func:`screen_locker._log_io.load_workout_log` hides the superseded one from
every reader -- the budget, the weekly count, the shutdown derivation, the
sync push, and diet-guard's kcal. Writers and the "already logged?" checks
read with ``include_superseded=True`` so a hidden entry is neither rewritten
away nor ingested twice. ``_walk_supersede_settle`` mirrors the decision into
the two stores that cannot derive it (the sync tombstones and the signed
workout ledger).

Stdlib only, like ``_log_io``, which imports it.
"""

from __future__ import annotations

from collections.abc import Mapping
from datetime import UTC, date, datetime, timedelta
import logging
import re
from typing import TYPE_CHECKING, Any

if TYPE_CHECKING:
    from collections.abc import Iterable, Sequence

MANUAL_TYPE = "manual_workout"
RUNNERUP_TYPE = "runnerup_verified"
# Matches every activity kuhy has typed for one: "walking", "Walked for over
# 100 minutes", "walked from theatre to home".
_WALK_WORD = "walk"
# A log day key; the live credit check labels its one day with a placeholder.
_ISO_DAY = re.compile(r"\d{4}-\d{2}-\d{2}")

_logger = logging.getLogger(__name__)


def is_manual_walk(data: object) -> bool:
    """Whether a ``workout_data`` is a manual workout whose activity is a walk."""
    if not isinstance(data, Mapping) or data.get("type") != MANUAL_TYPE:
        return False
    return _WALK_WORD in str(data.get("activity_type", "")).lower()


def manual_record_id(day: str, entry: Mapping[str, Any]) -> str:
    """The sync id of a manual entry: its ``workout_id``, else derived from it.

    Same shape ``_manual_workout.manual_sync_record_id`` mints, inlined so this
    module stays importable from ``_log_io`` without a cycle.
    """
    stored = entry.get("workout_id")
    if isinstance(stored, str) and stored:
        return stored
    data = entry.get("workout_data")
    start = data.get("start_time", "") if isinstance(data, Mapping) else ""
    return f"manual:{day}T{start}"


def _start_day(day: str, data: Mapping[str, Any]) -> str | None:
    """The local day a RunnerUp credit's activity started, or None if unknown.

    ``completed_at`` minus ``duration_minutes`` (moving time, so never earlier
    than the real start). Only a day before ``day`` is interesting: the entry
    already covers its own day. Older credits carry no ``completed_at``
    (or no ``duration_minutes``): they cover only the day they are filed under.
    """
    end = _as_number(data.get("completed_at"), "completed_at")
    minutes = _as_number(data.get("duration_minutes"), "duration_minutes")
    if end is None or minutes is None:
        return None
    started = datetime.fromtimestamp(end - minutes * 60, tz=UTC).astimezone()
    start = started.date().isoformat()
    return start if start < day else None


def _as_number(value: object, field: str) -> float | None:
    """``value`` as a float; None when absent or not a number."""
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, int | float):
        return float(value)
    if isinstance(value, str):
        try:
            return float(value)
        except ValueError:
            _logger.warning(
                "RunnerUp %s %r is not a number; the credit covers only the "
                "day it is filed under",
                field,
                value,
            )
            return None
    return None


def _gps_id(day: str, entry: Mapping[str, Any]) -> str:
    """The RunnerUp credit's id, for the reason a manual gave way."""
    stored = entry.get("workout_id")
    return stored if isinstance(stored, str) and stored else f"{RUNNERUP_TYPE}:{day}"


def walked_days(log: Mapping[str, Sequence[Mapping[str, Any]]]) -> dict[str, str]:
    """``day -> RunnerUp credit id`` for every day a GPS walk or run covers.

    A credit filed under ``day`` covers it; one that started the previous
    local day covers that day too. Day keys need not be real dates (the live
    credit check passes one day under a placeholder label); a key that is not
    one simply covers itself.
    """
    covered: dict[str, str] = {}
    for day, entries in log.items():
        for entry in entries:
            data = entry.get("workout_data")
            if not isinstance(data, Mapping) or data.get("type") != RUNNERUP_TYPE:
                continue
            gps = _gps_id(day, entry)
            covered.setdefault(day, gps)
            start = _start_day(day, data) if _is_iso_day(day) else None
            if start is not None and _is_previous_day(start, day):
                covered.setdefault(start, gps)
    return covered


def _is_iso_day(value: str) -> bool:
    """Whether a log day key is a real date (not the live check's placeholder)."""
    if not _ISO_DAY.fullmatch(value):
        return False
    try:
        date.fromisoformat(value)
    except ValueError:
        _logger.warning(
            "Log day %r is shaped like a date but is not one; its GPS walk "
            "covers only that key",
            value,
        )
        return False
    return True


def _is_previous_day(start: str, day: str) -> bool:
    """Only the day right before: a "walk" spanning two midnights is bad data."""
    return date.fromisoformat(start) == date.fromisoformat(day) - timedelta(days=1)


def superseded_manual_ids(
    log: Mapping[str, Sequence[Mapping[str, Any]]],
) -> dict[str, str]:
    """``manual record id -> RunnerUp credit id`` for every superseded walk."""
    covered = walked_days(log)
    found: dict[str, str] = {}
    for day, entries in log.items():
        gps = covered.get(day)
        if gps is None:
            continue
        for entry in entries:
            if is_manual_walk(entry.get("workout_data")):
                found[manual_record_id(day, entry)] = gps
    return found


def drop_superseded[E: Mapping[str, Any]](
    log: Mapping[str, Sequence[E]],
) -> dict[str, list[E]]:
    """``log`` without its superseded manual walks; a day left empty is dropped.

    Days are copied into new lists, so the caller's log is never mutated.
    """
    covered = walked_days(log)
    kept: dict[str, list[E]] = {}
    for day, entries in log.items():
        if day not in covered:
            kept[day] = list(entries)
            continue
        survivors = [e for e in entries if not is_manual_walk(e.get("workout_data"))]
        if survivors:
            kept[day] = survivors
    return kept


def drop_superseded_day[E: Mapping[str, Any]](
    entries: Iterable[E], day: str = "day"
) -> list[E]:
    """One day's entries without the manual walks its own GPS walk replaces."""
    return drop_superseded({day: list(entries)}).get(day, [])
