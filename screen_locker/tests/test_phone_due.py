"""The phone is asked on every pass only while a lock or a prompt could follow."""

from __future__ import annotations

from datetime import UTC, datetime
from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

import pytest

from screen_locker._compliance_predicates import is_phone_due
from screen_locker.tests.conftest import create_locker

if TYPE_CHECKING:
    from pathlib import Path

_P = "screen_locker._compliance_predicates"


@pytest.mark.parametrize(
    ("relaxed", "dismissed", "week_done", "minute", "due"),
    [
        (True, False, True, 20, True),  # the prompt would show
        (False, True, False, 20, True),  # the lock would show
        (True, True, False, 20, False),
        (True, True, False, 15, True),
        (False, False, True, 55, False),
        (False, False, True, 0, True),
    ],
)
def test_phone_due(
    tmp_path: Path,
    *,
    relaxed: bool,
    dismissed: bool,
    week_done: bool,
    minute: int,
    due: bool,
) -> None:
    """Settled days ask on the first pass of a quarter hour, others always."""
    now = datetime(2026, 12, 29, 14, minute, 9, tzinfo=UTC)
    with (
        patch(f"{_P}.is_relaxed_day", return_value=relaxed),
        patch(f"{_P}.is_relaxed_day_skipped_today", return_value=dismissed),
        patch(f"{_P}.has_weekly_minimum", return_value=week_done),
    ):
        assert is_phone_due(tmp_path / "log.json", now) is due


@pytest.mark.parametrize("due", [True, False])
def test_early_bird_upgrade_obeys_it(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path, *, due: bool
) -> None:
    """A pass that is not due leaves the phone alone and goes on."""
    locker = create_locker(mock_tk, tmp_path)
    locker.log_file = tmp_path / "log.json"
    ask = MagicMock(return_value=True)
    object.__setattr__(locker, "_is_early_bird_pending", lambda: True)
    object.__setattr__(locker, "_is_early_bird_time", lambda: False)
    object.__setattr__(locker, "has_logged_today", lambda: False)
    object.__setattr__(locker, "_try_auto_upgrade_early_bird", ask)
    with (
        patch("screen_locker._auto_upgrade.is_phone_due", return_value=due),
        patch("screen_locker._auto_upgrade._skip"),
    ):
        assert locker._check_today_state_exits() is due
    assert ask.called is due
