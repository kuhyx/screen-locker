"""The success screen shown once a workout has been credited.

Split out of ``screen_lock`` so that module stays inside the repo's 400-line
cap; this is pure view code (paint the credit, then close), which is exactly
the kind of thing the other ``_ui_*`` mixins already own.

textgate: was "Great job! 💪" / "Shutdown time +2h later! 🎁" / "Extra
workout today! +1h tonight" / "🔥 N-week streak (5+ workouts each)" /
"Screen Unlocked!". Now: the open lock in green, then each reward as its
glyph and amount, then the streak as week bars and their count.
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from typing import TYPE_CHECKING

from screen_locker import _glyphs as g
from screen_locker._constants import EXTRA_BENEFITS_FILE
from screen_locker._earned import span
from screen_locker._extra_benefits import current_streak

if TYPE_CHECKING:
    from concurrent.futures import Future

    from screen_locker._workout_credit import WorkoutCreditResult

_UNLOCK_DELAY_MS = 1500
_POLL_MS = 100


class UnlockViewMixin:
    """Paints the unlock screen, then closes it."""

    #: The credit running off the Tk thread; None before and after an unlock.
    _unlock_future: Future[WorkoutCreditResult] | None = None

    @property
    def unlock_in_progress(self) -> bool:
        """Whether a credit is being applied for the unlock screen."""
        return self._unlock_future is not None

    def unlock_screen(self) -> None:
        """Apply workout credit, then display the success glyphs.

        The credit shells out to ``sudo`` and ``notify-send``, which took
        seconds and froze the Tk loop (``perf.slow`` on ``tk.mainloop``). It
        runs on a worker; the Tk loop polls it and paints the same screen when
        it is done. The "unlocking" glyph stays up meanwhile.
        """
        if self._unlock_future is not None:
            return
        executor = ThreadPoolExecutor(max_workers=1)
        self._unlock_future = executor.submit(self._apply_workout_credit)
        executor.shutdown(wait=False)
        self._poll_unlock()

    def _poll_unlock(self) -> None:
        """Paint the unlock screen once the credit worker is done."""
        future = self._unlock_future
        if future is None:  # pragma: no cover - set by unlock_screen
            return
        if not future.done():
            self.root.after(_POLL_MS, self._poll_unlock)
            return
        try:
            credit = future.result()
        except BaseException:
            # Let the next unlock try again, and the credit watch close us.
            self._unlock_future = None
            raise
        self._paint_unlock(credit)

    def _paint_unlock(self, credit: WorkoutCreditResult) -> None:
        """Paint the credit's result, then close after the unlock delay."""
        self.clear_container()
        self._label(
            f"{g.UNLOCK} {g.OK}",
            role="display",
            scale=1.5,
            color=self._colors.palette.success,
            pad="lg",
        )
        if credit.shutdown_adjusted:
            self._text(
                f"{g.SHUTDOWN} {g.GIFT}{span(120)}",
                role="title",
                color=self._colors.palette.warning,
            )
        if credit.extra_bonus_delta > 0:
            self._text(
                f"{g.LIFT} {g.GIFT}{span(credit.extra_bonus_delta)}",
                role="subtitle",
                color=self._colors.palette.warning,
            )
        if credit.moved_to:
            self._text(
                f"{g.LIFT} \N{RIGHTWARDS ARROW} {credit.moved_to}",
                role="subtitle",
                color=self._colors.palette.warning,
            )
        streak = current_streak(EXTRA_BENEFITS_FILE)
        if streak >= 1:
            self._text(
                f"{g.STREAK * min(streak, 10)} {streak}",
                role="label",
                color=self._colors.palette.muted,
            )
        self.root.after(_UNLOCK_DELAY_MS, self.close)
