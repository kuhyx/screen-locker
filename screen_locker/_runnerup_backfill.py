"""Backfilling the workout log from RunnerUp exports already on the phone.

Split out of :mod:`screen_locker._runnerup_verification` to keep every file
under the 250-line cap. Composed back into ``RunnerUpVerificationMixin``
there, so callers see no change.

Used by the weekly scan: a run exported days ago still counts, so the log is
filled in from whatever RunnerUp kept rather than only from today's check.
"""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta
import logging
from typing import TYPE_CHECKING, Any

from screen_locker._day import today_str
from screen_locker._log_io import load_workout_log
from screen_locker._log_mixin import write_signed_entry
from screen_locker._progress_row import record_progress
from screen_locker._walk_supersede import RUNNERUP_TYPE
from screen_locker._walk_tcx import activity_day, activity_shortfall
from screen_locker._weekly_check import EXTRA_ROLLOVER_FROM

if TYPE_CHECKING:
    from collections.abc import Callable
    from pathlib import Path

    from screen_locker._activity_day import ActivityDay

    # Same shape as ``_manual_sync.OnIngestedCallback``: the appended
    # ``workout_data`` and that day's entries *before* it.
    OnIngestedCallback = Callable[[dict, "list[dict]"], None]

_logger = logging.getLogger(__name__)


def _record(
    log_file: Path,
    date_str: str,
    workout_data: dict[str, Any],
    on_ingested: OnIngestedCallback | None,
) -> bool:
    """Append one verified RunnerUp entry and credit it; False if a duplicate."""
    result = write_signed_entry(log_file, date_str, workout_data)
    if not result.appended:
        return False
    _logger.info(
        "Auto-filled RunnerUp entry for %s: %s", date_str, workout_data["source"]
    )
    if on_ingested is not None:
        on_ingested(workout_data, result.prior_entries)
    return True


def _as_stamp(raw: object) -> float | None:
    """A unix time from a float, an int or a numeric string; None otherwise."""
    if isinstance(raw, bool) or not isinstance(raw, int | float | str):
        return None
    try:
        return float(raw)
    except ValueError:
        _logger.warning("Ignoring non-numeric completed_at %r in the log", raw)
        return None


def _credited_run_ends(log_file: Path) -> dict[float, str]:
    """``completed_at -> day`` of every RunnerUp credit already in the log."""
    ends: dict[float, str] = {}
    for day, entries in load_workout_log(log_file).items():
        for entry in entries:
            data = entry.get("workout_data") or {}
            if data.get("type") != "runnerup_verified":
                continue
            stamp = _as_stamp(data.get("completed_at"))
            if stamp is not None:
                ends.setdefault(stamp, day)
    return ends


def _logged_first_end(log_file: Path, date_str: str) -> float | None:
    """When the run already logged as ``date_str``'s first workout ended."""
    for entry in load_workout_log(log_file).get(date_str, []):
        data = entry.get("workout_data") or {}
        if data.get("type") == RUNNERUP_TYPE and not data.get("workout_id"):
            return _as_stamp(data.get("completed_at"))
    return None


def _split_extras(
    date_str: str, activities: list[dict[str, Any]], log_file: Path
) -> tuple[list[dict[str, Any]], list[tuple[int, dict[str, Any]]]]:
    """The activities of the day's first workout, and ``(end, activity)`` extras.

    kuhy, 2026-12-22: a second run that is long enough on its own is a workout
    of its own (and so moves to the next day, ``_weekly_check.roll_extras``).
    Shorter ones still only add up. The activity that completed the first
    workout -- the logged one, if there is one -- is never an extra.
    """
    if date_str < EXTRA_ROLLOVER_FROM:
        return activities, []
    first_end = _logged_first_end(log_file, date_str)
    if first_end is None:
        first_end = activity_day(activities).completed_at
    if first_end is None:
        return activities, []
    first: list[dict[str, Any]] = []
    extras: dict[int, dict[str, Any]] = {}
    for activity in activities:
        ended = _as_stamp(activity.get("ended_at"))
        if (
            ended is None
            or int(ended) == int(first_end)
            or not activity_day([activity]).qualifies
        ):
            first.append(activity)
        else:
            extras.setdefault(int(ended), activity)
    return first, sorted(extras.items(), key=lambda item: item[0])


def _workout_data(day: ActivityDay) -> dict[str, Any]:
    """The log payload of a qualifying ``day`` of activity."""
    data: dict[str, Any] = {
        "type": RUNNERUP_TYPE,
        "source": f"Auto-scanned: {day.message()}",
        "distance_km": round(day.distance_km, 2),
        "duration_minutes": round(day.moving_minutes, 1),
        "completed_at": day.completed_at,
    }
    if day.all_walks:
        data["activity"] = "walking"
    return data


class RunnerUpBackfillMixin:
    """Fills the log from RunnerUp exports for a date or a whole week."""

    def _try_fill_runnerup_for_date(
        self,
        date_str: str,
        log_file: Path,
        on_ingested: OnIngestedCallback | None = None,
    ) -> bool:
        """Append a verified RunnerUp entry for ``date_str`` if not already logged.

        Appends via the write chokepoint, which dedups by ``workout_id``
        (``runnerup_verified:{date}``): re-scanning a day whose run is already
        recorded is a no-op, but a day that only holds, say, a manual workout
        still gets the run appended alongside it (multiple workouts per day).

        ``on_ingested(workout_data, prior_entries)`` fires once per appended
        entry, exactly like manual-sync ingestion, so a run pulled off the
        phone earns the same day-scaled reward as every other source. It used
        to earn only a weekly-surplus bonus (+1h per workout above the weekly
        minimum), which is 0 for most of the week: on 2026-09-16 a run synced
        at 20:25 left the config at 20:00 while the daily reset would have
        derived 22:00 from the same log.

        Returns True if a new verified entry was appended for ``date_str``.
        """
        activities = self._activities_ending_on(date_str, log_file)
        return self._try_fill_day(date_str, activities, log_file, on_ingested)

    def _activities_ending_on(
        self, date_str: str, log_file: Path | None = None
    ) -> list[dict[str, Any]]:
        """Parsed RunnerUp activities that FINISHED on ``date_str`` (local day).

        A run belongs to the day it ended, not the day it started. Exports are
        named by their start, and the day used to come from that name: on
        2026-12-05 a run from 23:35 to 00:43 was filed under the 4th, after
        that evening's shutdown had passed, so it paid +0h and the 5th never
        got its workout bonus. The day before's exports are therefore read too,
        and each activity is placed by its last trackpoint (``ended_at``). One
        with no trackpoints keeps its file name's day.

        With ``log_file``, an activity whose end is already credited under
        another day is skipped: a midnight run filed under its start day
        before this rule must not earn a second credit on its end day.
        """
        previous = (date.fromisoformat(date_str) - timedelta(days=1)).isoformat()
        own = self._find_runnerup_exports_for_date(date_str)
        candidates = [(remote, date_str) for remote in own] + [
            (remote, previous)
            for remote in self._find_runnerup_exports_for_date(previous)
            if remote not in own
        ]
        credited = _credited_run_ends(log_file) if log_file is not None else {}
        activities: list[dict[str, Any]] = []
        for remote, named_day in candidates:
            data = self._pull_and_parse_tcx(remote)
            if data is None:
                continue
            ended = _as_stamp(data.get("ended_at"))
            if ended is not None:
                end_day = today_str(datetime.fromtimestamp(ended, tz=UTC))
            else:
                end_day = named_day
            if end_day != date_str:
                continue
            elsewhere = credited.get(ended) if ended is not None else None
            if elsewhere is not None and elsewhere != date_str:
                _logger.warning(
                    "RunnerUp activity %s ended on %s but is already credited "
                    "under %s -- not counting it a second time",
                    remote,
                    date_str,
                    elsewhere,
                )
                continue
            activities.append(data)
        return activities

    @staticmethod
    def _try_fill_day(
        date_str: str,
        activities: list[dict[str, Any]],
        log_file: Path,
        on_ingested: OnIngestedCallback | None,
    ) -> bool:
        """Append the day's activity as its RunnerUp workout, once it adds up.

        One rule for runs and walks alike (see :mod:`screen_locker._walk_tcx`):
        the day's activities are summed into the ``runnerup_verified:{date}``
        slot. A further one that is long enough on its own is logged as its own
        workout (:func:`_split_extras`). ``activity: walking`` is kept for the
        phone's history display only; it never decides credit.
        """
        if not activities:
            return False
        first, extras = _split_extras(date_str, activities, log_file)
        day = activity_day(first)
        if not day.qualifies:
            _logger.warning(
                "RunnerUp activity for %s does not count yet: %s",
                date_str,
                activity_shortfall(day),
            )
            record_progress(date_str, day.metres, day.moving_seconds)
            return False
        filled = _record(log_file, date_str, _workout_data(day), on_ingested)
        for ended, activity in extras:
            data = _workout_data(activity_day([activity]))
            data["workout_id"] = f"{RUNNERUP_TYPE}:{date_str}#{ended}"
            filled = _record(log_file, date_str, data, on_ingested) or filled
        return filled

    def _scan_and_fill_week_runnerup(
        self, log_file: Path, on_ingested: OnIngestedCallback | None = None
    ) -> int:
        """Scan the current ISO week for RunnerUp runs and append any not logged.

        ``on_ingested`` is passed through to every appended entry; see
        :meth:`_try_fill_runnerup_for_date`.

        Returns the count of newly appended entries (0 if no export source --
        neither the WebDAV drop directory nor an adb-visible phone).
        """
        if not self._has_runnerup_source():
            _logger.info(
                "No RunnerUp source (no WebDAV drop dir, phone not connected); "
                "skipping auto-scan for past RunnerUp exports."
            )
            return 0

        now = datetime.now(tz=UTC).astimezone()
        today = now.date()
        week_start = today - timedelta(days=today.weekday())

        filled = 0
        current = week_start
        while current <= today:
            if self._try_fill_runnerup_for_date(
                current.strftime("%Y-%m-%d"), log_file, on_ingested
            ):
                filled += 1
            current += timedelta(days=1)

        return filled

    # ------------------------------------------------------------------
    # Shared validation
    # ------------------------------------------------------------------
