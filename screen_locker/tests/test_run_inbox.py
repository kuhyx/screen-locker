"""Tests for the run inbox check: a stopped dufs must never pass silently."""

from __future__ import annotations

import subprocess
from unittest.mock import MagicMock, patch

from scripts import check_run_inbox
from screen_locker._run_inbox import RUN_INBOX_UNIT, InboxState, run_inbox_state

_PKG = "screen_locker._run_inbox"


def _proc(stdout: str) -> MagicMock:
    return MagicMock(stdout=stdout, returncode=0 if stdout == "active\n" else 3)


def test_active_unit_is_up() -> None:
    with (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(f"{_PKG}.subprocess.run", return_value=_proc("active\n")) as run,
    ):
        state = run_inbox_state()
    assert state.up
    assert run.call_args.args[0] == ["/usr/bin/systemctl", "is-active", RUN_INBOX_UNIT]


def test_inactive_unit_is_down_with_the_fix_in_the_reason() -> None:
    with (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(f"{_PKG}.subprocess.run", return_value=_proc("inactive\n")),
    ):
        state = run_inbox_state()
    assert not state.up
    assert "inactive" in state.reason
    assert f"sudo systemctl start {RUN_INBOX_UNIT}" in state.reason


def test_empty_output_reads_as_unknown_not_up() -> None:
    with (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(f"{_PKG}.subprocess.run", return_value=_proc("")),
    ):
        state = run_inbox_state()
    assert not state.up
    assert "unknown" in state.reason


def test_missing_systemctl_is_down_not_passed() -> None:
    with patch(f"{_PKG}.shutil.which", return_value=None):
        state = run_inbox_state()
    assert not state.up
    assert "systemctl not found" in state.reason


def test_systemctl_crash_is_down_not_passed() -> None:
    with (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(
            f"{_PKG}.subprocess.run",
            side_effect=subprocess.TimeoutExpired("systemctl", 10),
        ),
    ):
        state = run_inbox_state()
    assert not state.up
    assert "could not check" in state.reason


def test_script_down_notifies_and_fails(capsys) -> None:
    down = InboxState(up=False, reason="dufs.service is inactive")
    with (
        patch.object(check_run_inbox, "run_inbox_state", return_value=down),
        patch.object(check_run_inbox, "send_notification") as notify,
    ):
        assert check_run_inbox.main(["--quiet"]) == 1
    notify.assert_called_once_with(
        "Walk/run uploads are blocked", "dufs.service is inactive"
    )
    assert "ERROR: dufs.service is inactive" in capsys.readouterr().err


def test_script_up_quiet_says_nothing(capsys) -> None:
    up = InboxState(up=True, reason="dufs.service is active")
    with (
        patch.object(check_run_inbox, "run_inbox_state", return_value=up),
        patch.object(check_run_inbox, "send_notification") as notify,
    ):
        assert check_run_inbox.main(["--quiet"]) == 0
    notify.assert_not_called()
    assert capsys.readouterr().err == ""


def test_script_up_verbose_reports_ok(capsys) -> None:
    up = InboxState(up=True, reason="dufs.service is active")
    with patch.object(check_run_inbox, "run_inbox_state", return_value=up):
        assert check_run_inbox.main([]) == 0
    assert "OK: dufs.service is active" in capsys.readouterr().err
