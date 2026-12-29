"""Mixin: the today-state rungs of the lock ladder, and the early-bird upgrade.

early_bird is a same-day pending marker (``_early_bird.py``), not a log.json
entry — this module only checks its pending state and, on success, writes
the *real* outcome (phone_verified/runnerup_verified) there.

A sick day is a date in the shared ``sickdays`` pool (``_sick.py``): the
lock stands down for it and nothing is written. A workout done on a sick
day still reaches the log through the ordinary sync paths and earns
normally, so there is no sick-day upgrade any more.

The upgrade credits through ``_apply_workout_credit`` -- save first, reward
only if the entry was actually appended. It used to push the shutdown hour
and THEN save: when the same run was already in the log (the 15-minute sync
pass had pulled the TCX at 20:25 on 2026-09-16) the save deduped to nothing
and the +2h landed anyway, and again on every 5-minute tick while the
pending marker lasted -- a runaway that only the 23:00 ceiling stopped.
"""

from __future__ import annotations

import logging
import sys

from screen_locker._compliance_predicates import is_phone_due
from screen_locker._day import today_str
from screen_locker._decision_log import LockDecision, record_decision
from screen_locker._decision_reasons import reasons_extra
from screen_locker._hold import workout_hold_active
from screen_locker._morning_session import MorningSkip, has_workout_skip_today
from screen_locker._night_lockdown import has_evening_lockdown_today
from screen_locker._sick import stands_down_workout
from screen_locker._weekly_check import (
    has_weekly_minimum,
    is_relaxed_day,
    load_credited_log,
)

_logger = logging.getLogger(__name__)

_PHONE_CONFIRMED_TYPES = frozenset({"phone_verified", "runnerup_verified"})


def _skip(reason: str, detail: str, **extra: object) -> None:
    """Record a decision NOT to enforce, then exit.

    Every branch that abandons enforcement goes through here. Before this
    existed each one just logged at INFO and called ``sys.exit(0)``, which is
    how the locker managed to stop enforcing for thirteen days without leaving
    a single line saying so.
    """
    record_decision(
        LockDecision(locked=False, reason=reason, detail=detail, extra=extra)
    )
    sys.exit(0)


class _ReasonsMixin:
    """Supplies the side-effect-free conditions that annotate a decision.

    The ladder below is first-match-wins, so only the acting reason was ever
    recorded. These predicates let a line also name the conditions that held
    but were never reached -- notably "the workout is already logged" hiding
    behind "the early-bird window is open".
    """

    def _other_conditions(self, acting: str) -> dict[str, object]:
        """Return the ``also=`` extra naming every other condition that holds.

        Strictly read-only. ``_try_auto_upgrade_*`` and
        ``_save_early_bird_pending`` are deliberately absent: they write log
        entries and state, and must never run to produce a log line.
        """
        return reasons_extra(
            acting,
            {
                "scheduled_skip_day": self._is_scheduled_skip_today,
                "early_bird_window_active": self._is_early_bird_pending,
                "sick_day": self._is_sick_day_today,
                "workout_logged_today": self.has_logged_today,
                "wake_alarm_skip": has_workout_skip_today,
                "relaxed_day": is_relaxed_day,
                "weekly_minimum_met": lambda: has_weekly_minimum(self.log_file),
                "evening_lockdown_today": has_evening_lockdown_today,
                "test_hold_active": workout_hold_active,
            },
        )


class AutoUpgradeMixin(_ReasonsMixin):
    """Handles today-state detection and silent log-entry upgrading.

    Relies on methods from EarlyBirdMixin, PhoneVerificationMixin,
    RunnerUpVerificationMixin, LogMixin, and ShutdownMixin via MRO.
    """

    def _is_sick_day_today(self) -> bool:
        """Whether the sickdays pool switches the workout lock off today.

        A sick day that keeps the workout locker is a normal day here.
        """
        return stands_down_workout()

    def _check_early_exits(self) -> None:
        """Check startup conditions and exit early when appropriate."""
        self._check_non_verify_exits()

    def _check_today_state_exits(self) -> bool:
        """Handle early-bird and today's log states. Return True to stop startup."""
        pending = self._is_early_bird_pending()
        window_open = self._is_early_bird_time()
        if (
            pending
            and not window_open
            and not self._phone_workout_logged_today()
            and is_phone_due(self.log_file)
            and self._try_auto_upgrade_early_bird()
        ):
            _skip(
                "early_bird_auto_upgraded",
                "Auto-upgraded early_bird entry to phone_verified.",
            )
            return True
        # An expired marker with nothing to upgrade is NOT a lock on its own.
        # It used to `return False` right here, ahead of has_logged_today, so
        # a workout logged by any other path after 08:30 never counted while
        # the marker lasted: on 2026-09-18 a manual walk entered on the lock
        # screen at 09:32 closed the lock, and the 09:35 tick locked again --
        # every 5 minutes, for the rest of the day -- while the explain chain
        # (_compliance_state, where the expired marker is non-terminal) said
        # "lock skipped". Fall through to the same ladder as any other morning.
        if pending and window_open:
            # The window is the wake-alarm carrot (see EarlyBirdMixin): it
            # closes when the signed exempt_until passes, and the 5-minute
            # tick plus early-bird-workout-check.timer then re-decide.
            _skip(
                "early_bird_window_active",
                f"Morning-session carrot still in force: {self._morning_skip}.",
                recheck_by="workout-locker.timer",
                **self._other_conditions("early_bird_window_active"),
            )
        elif self._is_sick_day_today():
            _skip(
                "sick_day",
                "Today is a sick day (sickdays pool); the workout lock is off.",
                **self._other_conditions("sick_day"),
            )
        elif self.has_logged_today():
            _skip(
                "workout_logged_today",
                "Workout already logged today.",
                **self._other_conditions("workout_logged_today"),
            )
        elif window_open:
            # Bank the marker so the run that sees the carrot end tries a
            # phone/RunnerUp workout before falling through to a lock.
            self._save_early_bird_pending()
            skip = self._morning_skip
            _skip(
                "wake_alarm_skip",
                f"Morning session earned it: {skip or 'carrot in force'}.",
                exempt_until=skip.exempt_until.isoformat() if skip else None,
                outcome=skip.outcome if skip else None,
                **self._other_conditions("wake_alarm_skip"),
            )
        else:
            return False
        return True

    def _stand_down_for_carrot(self, skip: MorningSkip) -> None:
        """Take an armed lock down because the carrot landed after it armed.

        Does what the ``wake_alarm_skip`` rung above does -- bank the pending
        marker so the post-carrot run still tries the phone workout, record the
        decision -- then leaves through the locker's normal ``close`` (the same
        one a credited workout and a test hold use): lock window released,
        instance lock dropped, exit 0. Nothing is credited or penalised.
        """
        self._save_early_bird_pending()
        record_decision(
            LockDecision(
                locked=False,
                reason="wake_alarm_skip_late",
                detail=f"Morning session carrot landed after the lock armed: {skip}.",
                extra={
                    "exempt_until": skip.exempt_until.isoformat(),
                    "outcome": skip.outcome,
                },
            )
        )
        _logger.warning(
            "Morning-session carrot appeared while the lock was up (%s) — "
            "taking the lock down; the early-bird marker is banked.",
            skip,
        )
        self.close()

    def _phone_workout_logged_today(self) -> bool:
        """Whether today's log already holds a workout the phone confirmed.

        The marker lasts all day, so without this each 5-minute pass asked the
        phone again for a workout that was credited (often by the 15-minute
        sync), and each question wakes the phone's mobile radio.
        ``has_logged_today`` then answers for the day.
        """
        return self.has_logged_today() and any(
            entry.get("workout_data", {}).get("type") in _PHONE_CONFIRMED_TYPES
            for entry in load_credited_log(self.log_file).get(today_str(), [])
        )

    def _try_auto_upgrade_early_bird(self) -> bool:
        """Try phone then RunnerUp to upgrade an early_bird log entry."""
        try:
            status, message = self._verify_phone_workout()
        except (OSError, RuntimeError) as exc:
            _logger.warning(
                "Early-bird auto-upgrade could not reach the phone (%s) — the "
                "early_bird entry stays unverified; trying RunnerUp next",
                exc,
            )
            status, message = "error", str(exc)
        if status == "verified":
            self.workout_data["type"] = "phone_verified"
            self.workout_data["source"] = message
            self.workout_data["after_early_bird"] = "true"
            self._apply_workout_credit()
            return True
        _logger.info("Early bird phone skipped (%s), trying RunnerUp...", status)
        try:
            runnerup_status, runnerup_msg = self._verify_runnerup_workout()
        except (OSError, RuntimeError) as exc:
            _logger.warning(
                "Early-bird auto-upgrade could not read RunnerUp either (%s) — "
                "the expired early_bird entry is NOT upgraded, so the screen "
                "will lock",
                exc,
            )
            return False
        if runnerup_status != "verified":
            _logger.info(
                "Early bird RunnerUp skipped (%s): %s", runnerup_status, runnerup_msg
            )
            return False
        self.workout_data["type"] = "runnerup_verified"
        self.workout_data["source"] = runnerup_msg
        self.workout_data["after_early_bird"] = "true"
        self._apply_workout_credit()
        return True
