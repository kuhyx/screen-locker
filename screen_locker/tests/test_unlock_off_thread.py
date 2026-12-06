"""The unlock credit runs off the Tk thread (screen-locker:c890f31a21).

``sudo`` and ``notify-send`` inside the credit took seconds. On the Tk thread
that froze the loop; now a worker runs it and the loop polls.
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
import threading
from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

import pytest

from screen_locker._workout_credit import WorkoutCreditResult
from screen_locker.tests._unlock_helpers import setup_unlock

if TYPE_CHECKING:
    from pathlib import Path

_WAIT = 5.0
_CREDIT = WorkoutCreditResult(
    shutdown_adjusted=True,
    extra_bonus_delta=0,
    weekly_count=3,
    already_counted_today=False,
)


@pytest.fixture(autouse=True)
def _real_executor() -> object:
    """Undo the suite's inline executor: these tests want a real thread."""
    with patch("screen_locker._unlock_view.ThreadPoolExecutor", ThreadPoolExecutor):
        yield


def _slow_credit(locker: object) -> tuple[threading.Event, threading.Event]:
    started, release = threading.Event(), threading.Event()

    def credit() -> WorkoutCreditResult:
        started.set()
        release.wait(_WAIT)
        return _CREDIT

    object.__setattr__(locker, "_apply_workout_credit", credit)
    return started, release


def test_unlock_returns_while_the_credit_is_still_running(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path
) -> None:
    """A slow ``sudo`` or ``notify-send`` no longer holds the Tk callback."""
    locker = setup_unlock(mock_tk, tmp_path)
    started, release = _slow_credit(locker)
    locker.clear_container = MagicMock()

    locker.unlock_screen()

    assert started.wait(_WAIT)
    assert locker.unlock_in_progress
    locker.clear_container.assert_not_called()
    locker.root.after.assert_any_call(100, locker._poll_unlock)
    release.set()


def test_the_screen_paints_and_closes_once_the_credit_is_done(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path
) -> None:
    """The poll that sees the finished credit paints and schedules the close."""
    locker = setup_unlock(mock_tk, tmp_path)
    started, release = _slow_credit(locker)
    locker._paint_unlock = MagicMock(wraps=locker._paint_unlock)
    locker.unlock_screen()
    assert started.wait(_WAIT)
    release.set()
    future = locker._unlock_future
    future.result(_WAIT)

    locker._poll_unlock()

    locker._paint_unlock.assert_called_once_with(_CREDIT)
    locker.root.after.assert_called_with(1500, locker.close)


def test_a_second_unlock_does_not_credit_twice(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path
) -> None:
    """Credit is written once: a repeat while one is in flight is dropped."""
    locker = setup_unlock(mock_tk, tmp_path)
    calls: list[int] = []
    started, release = threading.Event(), threading.Event()

    def credit() -> WorkoutCreditResult:
        calls.append(1)
        started.set()
        release.wait(_WAIT)
        return _CREDIT

    object.__setattr__(locker, "_apply_workout_credit", credit)
    locker.unlock_screen()
    assert started.wait(_WAIT)

    locker.unlock_screen()

    release.set()
    locker._unlock_future.result(_WAIT)
    assert calls == [1]


def test_a_failed_credit_is_raised_and_the_unlock_can_run_again(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path
) -> None:
    """The error reaches the Tk error hook, and the lock is not stuck."""
    locker = setup_unlock(mock_tk, tmp_path)
    release = threading.Event()

    def boom() -> WorkoutCreditResult:
        release.wait(_WAIT)
        msg = "disk"
        raise OSError(msg)

    object.__setattr__(locker, "_apply_workout_credit", boom)
    locker.unlock_screen()
    release.set()
    locker._unlock_future.exception(_WAIT)

    with pytest.raises(OSError, match="disk"):
        locker._poll_unlock()

    assert not locker.unlock_in_progress


def test_a_credit_seen_by_the_watch_mid_unlock_does_not_close_the_window(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path
) -> None:
    """Our own credit lands in the log before the glyphs paint; let them."""
    locker = setup_unlock(mock_tk, tmp_path)
    _, release = _slow_credit(locker)
    locker.close = MagicMock()
    locker.unlock_screen()

    locker._stand_down_for_credit()

    locker.close.assert_not_called()
    release.set()
