"""Ingesting GPS runs and walks that another PC checked into ``log.json``.

A run is credited from its TCX export by the PC that can read the export (the
WebDAV drop directory, or a phone on adb). That PC publishes the credit as a
``kind="runnerup_verified"`` record (:mod:`screen_locker._manual_push`), but no
reader took it: a second PC with no export source kept asking for a workout the
first one had already counted (2026-12-23, the Yoga showed its prompt while the
main PC said ``workout_logged_today``).

Mirrors :mod:`screen_locker._session_sync`: the numbers in the record are held
against this PC's own bar again, then the entry is HMAC-signed with this PC's
key and appended under the run's own date and its own ``workout_id``. A record
this PC published itself is already in the log under that id, so it is a no-op.
"""

from __future__ import annotations

from datetime import date
import logging
from typing import TYPE_CHECKING

from screen_locker._activity_day import distance_qualifies, moving_qualifies
from screen_locker._day import today_str
from screen_locker._log_mixin import write_signed_entry
from screen_locker._walk_supersede import RUNNERUP_TYPE

if TYPE_CHECKING:
    from collections.abc import Callable, Iterable, Mapping
    from pathlib import Path

    OnIngestedCallback = Callable[[dict, "list[dict]"], None]

_logger = logging.getLogger(__name__)

# What the checking PC wrote and every reader of the log may use.
_COPIED_FIELDS = (
    "source",
    "distance_km",
    "duration_minutes",
    "completed_at",
    "activity",
)
# Says where the entry came from, so the signed log does not claim this PC
# read the export itself.
ORIGIN_FIELD = "origin"
ORIGIN_SYNC = "sync"


def _number(raw: object) -> float | None:
    """A float from an int or a float; ``None`` for anything else."""
    if isinstance(raw, bool) or not isinstance(raw, int | float):
        return None
    return float(raw)


def validate_run(payload: Mapping[str, object]) -> tuple[bool, str]:
    """Hold a synced run against this PC's own bar: distance OR moving time.

    The same rule as :attr:`screen_locker._activity_day.ActivityDay.qualifies`.
    A record with no numbers (two entries from before 2026-07-13 carry only a
    text) cannot be checked, so it does not count here.

    Returns ``(ok, reason)``; ``reason`` always reads like a sentence.
    """
    distance = _number(payload.get("distance_km"))
    minutes = _number(payload.get("duration_minutes"))
    if distance is None or minutes is None:
        return False, "it has no distance_km and duration_minutes to check"
    if not (distance_qualifies(distance) or moving_qualifies(minutes)):
        return False, f"{distance:g} km in {minutes:g} min is under this PC's bar"
    return True, f"{distance:g} km in {minutes:g} min"


def _run_date(record_id: str, payload: Mapping[str, object]) -> str | None:
    """The day the record is filed under; ``None`` (warned) when unusable."""
    raw = payload.get("date")
    try:
        day = date.fromisoformat(raw).isoformat() if isinstance(raw, str) else None
    except ValueError as exc:
        _logger.warning("Synced run %s has a bad date %r (%s)", record_id, raw, exc)
        return None
    if day is None or day > today_str():
        _logger.warning(
            "Skipping synced run %s: its date %r is missing or after today, so "
            "it cannot be filed and does NOT count here.",
            record_id,
            raw,
        )
        return None
    return day


def build_run_entry(
    record_id: str, day: str, payload: Mapping[str, object]
) -> dict[str, object]:
    """Build the ``workout_data`` for a run another PC checked.

    The day's first run keeps the derived id (``runnerup_verified:{day}``) and
    so carries no ``workout_id`` of its own, exactly as the checking PC wrote
    it: ``_runnerup_backfill._logged_first_end`` tells the first run from an
    extra one by that.
    """
    entry: dict[str, object] = {"type": RUNNERUP_TYPE}
    entry.update({key: payload[key] for key in _COPIED_FIELDS if key in payload})
    entry[ORIGIN_FIELD] = ORIGIN_SYNC
    if record_id != f"{RUNNERUP_TYPE}:{day}":
        entry["workout_id"] = record_id
    return entry


def ingest_run_records(
    log_file: Path,
    records: Iterable[tuple[str, Mapping[str, object]]],
    *,
    on_ingested: OnIngestedCallback | None = None,
) -> list[str]:
    """Ingest runs and walks another PC checked into ``log.json``.

    ``records`` must come oldest first (``pull_all_run_records`` sorts them),
    so a day's first run is written before its extra one, as on the PC that
    checked them. Idempotent: the write chokepoint dedups by ``workout_id``.

    ``on_ingested(entry, prior_entries)`` fires for each newly appended run.

    Returns the record ids actually ingested.
    """
    ingested: list[str] = []
    for record_id, payload in records:
        day = _run_date(record_id, payload)
        if day is None:
            continue
        ok, detail = validate_run(payload)
        if not ok:
            _logger.warning(
                "Skipping synced run %s dated %s: %s — it does NOT count here.",
                record_id,
                day,
                detail,
            )
            continue
        entry = build_run_entry(record_id, day, payload)
        result = write_signed_entry(log_file, day, entry)
        if not result.appended:
            continue
        ingested.append(record_id)
        if on_ingested is not None:
            on_ingested(entry, result.prior_entries)
    return ingested
