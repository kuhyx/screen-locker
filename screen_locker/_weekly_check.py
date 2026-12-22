"""Weekly workout count and day-of-week mode detection for the screen locker.

On Tue/Wed/Thu (relaxed days) the lock is optional: the user can skip
without any penalty, or voluntarily import a Stronglift workout which
will count toward the weekly minimum.

On Fri/Sat/Sun/Mon (enforced days) the lock fires unless the user has
already logged at least WEEKLY_WORKOUT_MINIMUM verified workouts in the
current ISO week (Mon-Sun).
"""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from datetime import UTC, date, datetime, timedelta
import logging
from typing import TYPE_CHECKING, Any

import freedays

from screen_locker._log_io import load_workout_log
from screen_locker._workday_penalty import workday_penalty_today

if TYPE_CHECKING:
    from collections.abc import Sequence
    from pathlib import Path

_logger = logging.getLogger(__name__)

WEEKLY_WORKOUT_MINIMUM: int = 5

# Tue/Wed/Thu: the shared workday set every gate app reads (freedays).
_RELAXED_WEEKDAYS: frozenset[int] = freedays.WORKDAYS

# A StrongLifts session performed on the PC itself (the Linux build of
# workout_app). Machine-checked exactly like ``phone_verified`` -- same
# WorkoutSession payload, same set/rep validation -- but named separately
# because there is no phone involved: writing "phone_verified" into an
# HMAC-signed log for a workout done on the desktop would make the log lie
# about its own provenance.
PC_WORKOUT_TYPE: str = "pc_workout_verified"

# VERIFIED workouts are machine-checked (a real StrongLifts session or a real
# RunnerUp run). They count toward the weekly total INDIVIDUALLY — multiple
# per day are allowed — because they can't be faked.
VERIFIED_WORKOUT_TYPES: frozenset[str] = frozenset(
    {"phone_verified", "runnerup_verified", PC_WORKOUT_TYPE},
)
# The single self-reported type. It counts toward the weekly total
# INDIVIDUALLY, same as a verified workout — the manual-workout rate budget
# (see screen_locker._manual_workout) is the anti-gaming limiter, not a
# once-per-day collapse here.
MANUAL_WORKOUT_TYPE: str = "manual_workout"
# Types that count toward the weekly minimum *and* are eligible for the base
# shutdown-time bonus (see screen_lock._try_adjust_shutdown_for_workout).
# Exported (no leading underscore) so other modules share this single source
# of truth instead of duplicating the type check.
COUNTED_WORKOUT_TYPES: frozenset[str] = VERIFIED_WORKOUT_TYPES | {MANUAL_WORKOUT_TYPE}

# The two ingestion paths for ONE StrongLifts session. The phone sync writes
# ``phone_verified``; the PC session sync writes ``pc_workout_verified``. Both
# are built from the same WorkoutSession payload, so a session done once is
# recorded twice whenever both paths run -- and ``workout_id`` is
# ``"<type>:<date>"``, so the two copies get different IDs and neither dedups
# the other away. They must therefore share ONE credit slot per day.
#
# Getting this wrong is not theoretical: on 2026-08-29 the double count pushed
# two consecutive ISO weeks to 5/5 when the real totals were 4 and 3, and
# ``has_weekly_minimum`` waived enforcement for both. Nothing reported a
# problem, because 5/5 is exactly what a compliant week looks like.
STRONGLIFTS_INGESTION_TYPES: frozenset[str] = frozenset(
    {"phone_verified", PC_WORKOUT_TYPE},
)

# Marks a relaxed day (Tue/Wed/Thu) as dismissed via "Skip — No Penalty" for
# the rest of the calendar day. Deliberately NOT in COUNTED_WORKOUT_TYPES —
# it's a UI-dismissal marker, not a workout, same treatment as heat_skip.
RELAXED_DAY_SKIP_TYPE: str = "relaxed_day_skip"

# From this day on, a day counts ONE workout and every further one moves to the
# next day without a workout of its own (see roll_extras). Earlier days keep
# the old rule (extras stacked on their own day), so no past week changes.
EXTRA_ROLLOVER_FROM: str = "2026-12-22"


def is_relaxed_day(*, today: datetime | None = None) -> bool:
    """Return True if today is a relaxed day (Tue, Wed, or Thu).

    False when a missed wake-alarm ring on a prior stick-day cost today its
    leniency -- see :func:`screen_locker._workday_penalty.workday_penalty_today`.

    Args:
        today: Override for the current local datetime (for testing).

    Returns:
        True when the current weekday is Tuesday, Wednesday, or Thursday and
        no penalty is in force.
    """
    dt = today if today is not None else datetime.now(tz=UTC).astimezone()
    if dt.weekday() not in _RELAXED_WEEKDAYS:
        return False
    return not workday_penalty_today(dt)


def credit_key(
    date_str: str,
    entry_index: int,
    entry: Mapping[str, Any],
    sibling_index: Mapping[str, int] | None = None,
) -> tuple[str, str] | None:
    """Return the credit slot a log entry occupies, or None if it earns none.

    This is THE rule for "does this entry earn a workout credit, and is it the
    same credit as another entry". Every counter in the package must go through
    it rather than re-deriving the rule, because a second copy of the rule that
    drifts from this one is precisely the bug this function was written to fix.

    Args:
        date_str: The ``YYYY-MM-DD`` key the entry is filed under.
        entry_index: Position of the entry within that date's list, used to
            keep independently-earned credits distinct.
        entry: The log entry.
        sibling_index: ``workout_id`` → position for every entry filed under
            the same day (see :func:`day_workout_index`). A synced copy names
            the entry it was pulled from in ``sync_record_id``; when that entry
            is already here, the copy is the same workout and shares its slot.

    Returns:
        A hashable key shared by entries that represent the same workout, or
        ``None`` when the entry earns no credit at all (a ``relaxed_day_skip``
        marker, a heat skip, an unknown type).
    """
    workout_data = entry.get("workout_data")
    wtype = workout_data.get("type", "") if isinstance(workout_data, Mapping) else ""
    if wtype not in COUNTED_WORKOUT_TYPES:
        return None
    if wtype in STRONGLIFTS_INGESTION_TYPES:
        # One session, however many paths ingested it.
        return ("stronglifts", date_str)
    # Verified runs and manual workouts are genuinely separate sessions, so
    # several on one day all count -- the manual-workout rate budget (see
    # screen_locker._manual_workout) is the anti-gaming limiter, not a collapse.
    # The one exception is a sync re-ingesting an entry that is already on
    # this day under a different workout_id (2026-09-13: a manual workout
    # rekeyed to its local day, then pulled back in stamped with that day).
    sync_id = (
        workout_data.get("sync_record_id")
        if isinstance(workout_data, Mapping)
        else None
    )
    if sibling_index and isinstance(sync_id, str) and sync_id in sibling_index:
        entry_index = sibling_index[sync_id]
    return (wtype, f"{date_str}#{entry_index}")


def day_workout_index(entries: Iterable[Mapping[str, Any]]) -> dict[str, int]:
    """Map each ``workout_id`` on one day to the position of its first entry.

    Built once per day and handed to :func:`credit_key`, so a synced copy can
    resolve its ``sync_record_id`` to the slot of the entry it duplicates.
    """
    index: dict[str, int] = {}
    for position, entry in enumerate(entries):
        wid = entry.get("workout_id")
        if wid is not None:
            index.setdefault(str(wid), position)
    return index


def count_day_credits(date_str: str, entries: Iterable[Mapping[str, Any]]) -> int:
    """Count the distinct workout credits earned on one day.

    Args:
        date_str: The ``YYYY-MM-DD`` key the entries are filed under.
        entries: That date's log entries.

    Returns:
        The number of distinct credits, after collapsing the two StrongLifts
        ingestion paths (and any synced copy of an entry already present)
        onto one slot.
    """
    day_entries = list(entries)
    sibling_index = day_workout_index(day_entries)
    keys = {
        key
        for index, entry in enumerate(day_entries)
        if (key := credit_key(date_str, index, entry, sibling_index)) is not None
    }
    return len(keys)


def _split_first_slot(
    day: str, entries: Sequence[dict[str, Any]]
) -> tuple[list[dict[str, Any]], list[list[dict[str, Any]]]]:
    """``day``'s entries that stay, and the entries of each further credit slot.

    Entries that earn no credit (a skip marker) always stay. A slot's entries
    (the two StrongLifts copies of one session) move together.
    """
    siblings = day_workout_index(entries)
    stay: list[dict[str, Any]] = []
    slots: dict[tuple[str, str], list[dict[str, Any]]] = {}
    for index, entry in enumerate(entries):
        key = credit_key(day, index, entry, siblings)
        if key is None or key == next(iter(slots), key):
            stay.append(entry)
        if key is not None:
            slots.setdefault(key, []).append(entry)
    return stay, list(slots.values())[1:]


def roll_extras(
    logs: Mapping[str, Sequence[dict[str, Any]]],
) -> dict[str, list[dict[str, Any]]]:
    """``logs`` with every extra workout moved to the day it counts for.

    kuhy, 2026-12-22: a second workout on a day that already has one moves to
    the next day and is granted there. A day's own first workout always stays;
    extras wait, oldest first, for the next day without one, so working out on
    a day an extra had already covered pushes that extra one day further.

    Derived, never stored: ``log.json`` keeps each entry on the day it was
    done, which is what the manual budget, the phone sync and the kcal readers
    need. Entries are passed through unmodified, so their HMAC still verifies.
    """
    rolled: dict[str, list[dict[str, Any]]] = {}
    pending: dict[str, Sequence[dict[str, Any]]] = {}
    for day, entries in logs.items():
        if day < EXTRA_ROLLOVER_FROM or not _is_day(day):
            rolled[day] = list(entries)
        else:
            pending[day] = entries
    waiting: list[list[dict[str, Any]]] = []
    day = min(pending, default="")
    while pending or waiting:
        if not waiting and day not in pending:
            day = min(pending)
        own = pending.pop(day, [])
        stay, extras = _split_first_slot(day, own)
        if waiting and count_day_credits(day, own) == 0:
            stay = [*stay, *waiting.pop(0)]
        waiting.extend(extras)
        rolled[day] = stay
        day = (date.fromisoformat(day) + timedelta(days=1)).isoformat()
    return rolled


def _is_day(value: str) -> bool:
    """Whether a log key is a real date; a bad key is left where it is."""
    try:
        return date.fromisoformat(value).isoformat() == value
    except ValueError as exc:
        _logger.warning("Workout log key %r is not a date (%s); not rolled", value, exc)
        return False


def load_credited_log(log_file: Path) -> dict[str, list[dict[str, Any]]]:
    """The log as it COUNTS: :func:`roll_extras` over ``load_workout_log``.

    Every "does this day have a workout / how many" reader uses this. What was
    DONE on a day (budget, sync, kcal) stays with ``load_workout_log``.
    """
    return roll_extras(load_workout_log(log_file))


def count_weekly_workouts(
    log_file: Path,
    *,
    today: datetime | None = None,
) -> int:
    """Count distinct workout credits in the current ISO week.

    Credits are decided by :func:`credit_key`: verified runs and manual
    workouts count individually, an extra one on the day it moved to
    (:func:`roll_extras`), while the
    two StrongLifts ingestion paths share one slot per day so a single session
    recorded twice is credited once. Manual workouts are rate-limited
    separately by the manual-workout budget
    (:mod:`screen_locker._manual_workout`), not by a collapse here. Feeds both
    the weekly lock minimum (:func:`has_weekly_minimum`) and the weekly streak.

    Args:
        log_file: Path to ``log.json``.
        today: Override for the current local datetime (for testing).

    Returns:
        The weekly workout count (Mon-Sun, up to and including today).
    """
    dt = today if today is not None else datetime.now(tz=UTC).astimezone()
    week_start = (dt - timedelta(days=dt.weekday())).date()
    today_date = dt.date()

    count = 0
    for date_str, entries in load_credited_log(log_file).items():
        try:
            entry_date = (
                datetime.strptime(date_str, "%Y-%m-%d").replace(tzinfo=UTC).date()
            )
        except ValueError as exc:
            _logger.warning(
                "Workout log has an unparsable date key %r (%s) — its workouts "
                "are NOT counted toward this week's total",
                date_str,
                exc,
            )
            continue
        if entry_date < week_start or entry_date > today_date:
            continue
        count += count_day_credits(date_str, entries)
    return count


def has_weekly_minimum(
    log_file: Path,
    *,
    today: datetime | None = None,
) -> bool:
    """Return True if the weekly workout minimum has already been reached.

    Args:
        log_file: Path to ``log.json``.
        today: Override for the current local datetime (for testing).

    Returns:
        True when ``count_weekly_workouts`` >= ``WEEKLY_WORKOUT_MINIMUM``.
    """
    return count_weekly_workouts(log_file, today=today) >= WEEKLY_WORKOUT_MINIMUM
