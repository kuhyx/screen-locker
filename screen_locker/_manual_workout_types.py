"""Manual-workout sports, the draft record, and budget accounting.

Split out of :mod:`screen_locker._manual_workout` to keep every file under the
250-line cap. Everything here is re-exported from there, so callers and their
patch targets are unchanged.

The budget is what stops a manual entry from being an unlimited escape hatch:
manual workouts are self-reported, so only a few count per CALENDAR WEEK
(Monday..Sunday: a new week starts with a fresh weekly budget) and per rolling
30 days.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import UTC, date, datetime, timedelta
import logging
from typing import TYPE_CHECKING

from screen_locker._constants import (
    MANUAL_WORKOUT_BUDGET_PER_7_DAYS,
    MANUAL_WORKOUT_BUDGET_PER_30_DAYS,
)
from screen_locker._day import today_str
from screen_locker._log_io import load_workout_log
from screen_locker._weekly_check import credit_key, day_workout_index

if TYPE_CHECKING:
    from pathlib import Path

_logger = logging.getLogger(__name__)

MANUAL_WORKOUT_TYPE = "manual_workout"

SPORT_TABLE_TENNIS = "table_tennis"
SPORT_OTHER = "other"
SPORT_CHOICES: tuple[str, ...] = (SPORT_TABLE_TENNIS, SPORT_OTHER)
SPORT_LABELS: dict[str, str] = {
    SPORT_TABLE_TENNIS: "Table tennis",
    SPORT_OTHER: "Other",
}
# What the form paints for each sport (textgate); SPORT_LABELS stays the
# radio value and the data, never painted.
SPORT_GLYPHS: dict[str, str] = {
    SPORT_TABLE_TENNIS: "◍",
    SPORT_OTHER: "✱",
}


def _today_iso() -> str:
    """Return today's LOCAL date as ``YYYY-MM-DD`` (see ``screen_locker._day``)."""
    return today_str()


def _parse_iso(date_str: str) -> datetime | None:
    """Parse ``YYYY-MM-DD`` into a UTC datetime, or return None."""
    try:
        return datetime.strptime(date_str, "%Y-%m-%d").replace(tzinfo=UTC)
    except ValueError as exc:
        _logger.warning(
            "Workout log has an unparsable date key %r (%s) — that day is "
            "IGNORED when counting the manual-workout budget",
            date_str,
            exc,
        )
        return None


def manual_credit_dates(log_file: Path) -> list[str]:
    """Return the ``YYYY-MM-DD`` of every manual-workout CREDIT in the log.

    One element per workout, decided by
    :func:`screen_locker._weekly_check.credit_key` -- the single rule every
    counter shares -- so a synced copy of a workout already logged here is the
    same credit, not a second budget slot (2026-09-13: a manual rekeyed to its
    local day, then pulled back in under a fresh workout_id, consumed two
    slots while the weekly count correctly saw one). Dates that do not parse
    are warned about by :func:`_parse_iso` and left out.
    """
    dates: list[str] = []
    for date_str, entries in load_workout_log(log_file).items():
        if _parse_iso(date_str) is None:
            continue
        siblings = day_workout_index(entries)
        keys = {
            key
            for index, entry in enumerate(entries)
            if (key := credit_key(date_str, index, entry, siblings)) is not None
            and key[0] == MANUAL_WORKOUT_TYPE
        }
        dates.extend([date_str] * len(keys))
    return dates


def count_in_window(
    log_file: Path,
    days: int,
    *,
    today: str | None = None,
) -> int:
    """Return how many manual-workout CREDITS fall in the trailing ``days`` window.

    Counted per workout, not per day: each logged manual workout consumes its
    own budget slot, matching how each one also earns its own weekly-count
    and shutdown credit (see ``screen_locker._weekly_check.COUNTED_WORKOUT_TYPES``
    and ``screen_locker._workout_credit``) -- the budget is the sole limiter on
    how many you can log, not a once-per-day collapse. See
    :func:`manual_credit_dates` for what "one workout" means.

    The window is the ``days`` days ending at ``today`` (inclusive); entries
    dated after today are NOT in it. Whether a new entry fits is a different
    question, answered per workout date by ``_manual_future``.
    """
    day = today or _today_iso()
    today_dt = _parse_iso(day)
    if today_dt is None:
        return 0
    cutoff = today_dt - timedelta(days=days)
    return sum(
        1
        for date_str in manual_credit_dates(log_file)
        if (parsed := _parse_iso(date_str)) is not None and cutoff < parsed <= today_dt
    )


def week_start(day: date) -> date:
    """Return the Monday of the calendar week holding ``day``."""
    return day - timedelta(days=day.weekday())


def count_in_calendar_week(
    log_file: Path,
    *,
    today: str | None = None,
) -> int:
    """Return how many manual-workout CREDITS fall in this calendar week so far.

    The weekly budget is the Monday..Sunday week, NOT a trailing 7 days: on a
    Monday it is back to zero however busy last week was (2026-12-21: a
    trailing window still showed 2/2 on the Monday after two weekend
    workouts). Counted per workout like :func:`count_in_window`; entries dated
    after ``today`` are not in it (``_manual_future`` answers whether a new
    entry on a given date fits).
    """
    today_dt = _parse_iso(today or _today_iso())
    if today_dt is None:
        return 0
    monday = week_start(today_dt.date())
    return sum(
        1
        for date_str in manual_credit_dates(log_file)
        if (parsed := _parse_iso(date_str)) is not None
        and monday <= parsed.date() <= today_dt.date()
    )


def is_budget_exhausted(
    log_file: Path,
    *,
    today: str | None = None,
) -> bool:
    """Return True if the calendar week or the 30-day window is at its budget."""
    return (
        count_in_calendar_week(log_file, today=today)
        >= MANUAL_WORKOUT_BUDGET_PER_7_DAYS
        or count_in_window(log_file, 30, today=today)
        >= MANUAL_WORKOUT_BUDGET_PER_30_DAYS
    )


def budget_summary(
    log_file: Path,
    *,
    today: str | None = None,
) -> str:
    """One-line UI summary of the manual-workout budget: glyph and numbers.

    ``≡ used/weekly budget · used/30-day budget`` (textgate; was
    ``Manual: 0/2w · 0/10m``). The weekly (Monday..Sunday) figure comes first.
    """
    week = count_in_calendar_week(log_file, today=today)
    month = count_in_window(log_file, 30, today=today)
    return (
        f"≡ {week}/{MANUAL_WORKOUT_BUDGET_PER_7_DAYS} · "
        f"{month}/{MANUAL_WORKOUT_BUDGET_PER_30_DAYS}"
    )


@dataclass
class ManualWorkoutDraft:
    """User-supplied evidence fields for a manual (unverified) workout.

    Fields shared by every sport come first (required unless noted).
    Sport-specific fields follow, grouped by which ``sport`` they apply to —
    only the group matching ``sport`` is validated/persisted.
    """

    sport: str
    start_time: str  # "HH:MM"
    end_time: str  # "HH:MM"
    location_name: str
    transport_method: str
    cost: str
    rpe: int
    went_well: str
    to_improve: str
    overall_feeling: str
    reservation_phone: str = ""
    techniques_practiced: str = ""
    warm_up_minutes: str = ""
    pain_or_injury: str = "none"
    # SPORT_TABLE_TENNIS fields
    matches_won: int = 0
    matches_lost: int = 0
    sets_won: int = 0
    sets_lost: int = 0
    racket: str = ""
    balls: str = ""
    # SPORT_OTHER fields
    activity_type_other: str = ""
    activity_details: str = ""
    equipment: str = ""
