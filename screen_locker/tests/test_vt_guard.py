"""The VT re-assert runs off the Tk thread (screen-locker:c890f31a21)."""

from __future__ import annotations

import logging
import subprocess
import threading
from typing import TYPE_CHECKING
from unittest.mock import MagicMock

import gatelock._recovery
import gatelock._window
import pytest

from screen_locker import _vt_guard
from screen_locker.tests.conftest import create_locker

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

_SETXKBMAP = "/usr/bin/setxkbmap"
_DISABLE = [_SETXKBMAP, "-option", "srvrkeys:none"]
_RESTORE = [_SETXKBMAP, "-option", ""]
_WAIT = 5.0


_QUERY = [_SETXKBMAP, "-query"]
_OFF = "rules:      evdev\nlayout:     pl\noptions:    grp:alt_shift_toggle,srvrkeys:none\n"
_ON = "rules:      evdev\nlayout:     pl\n"


@pytest.fixture(autouse=True)
def _clean_guard(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> Iterator[None]:
    """Undo ``install`` and any left-over flag after each test."""
    monkeypatch.setattr(gatelock._recovery, "disable_vt_switching", MagicMock())
    monkeypatch.setattr(gatelock._window, "restore_vt_switching", MagicMock())
    monkeypatch.setattr(_vt_guard._State, "restored", False)
    monkeypatch.setattr(_vt_guard._State, "devices", None)
    devices = tmp_path / "devices"
    devices.write_text('N: Name="keyboard"\n')
    monkeypatch.setattr(_vt_guard, "_INPUT_DEVICES", devices)
    yield
    if _vt_guard._IN_FLIGHT.locked():
        _vt_guard._IN_FLIGHT.release()


class _SlowSetxkbmap:
    """A ``subprocess.run`` stand-in that blocks until the test lets it go."""

    def __init__(self) -> None:
        self.started = threading.Event()
        self.release = threading.Event()
        self.calls: list[list[str]] = []

    def __call__(self, cmd: list[str], **_kwargs: object) -> None:
        self.calls.append(cmd)
        self.started.set()
        self.release.wait(_WAIT)


def _join_worker() -> None:
    for thread in threading.enumerate():
        if thread.name == "vt-reassert":
            thread.join(_WAIT)


def test_reassert_returns_while_setxkbmap_is_still_running(
    mock_subprocess_run: MagicMock,
) -> None:
    """The caller (the Tk tick) is not held for the keymap rebuild."""
    slow = _SlowSetxkbmap()
    mock_subprocess_run.side_effect = slow

    assert _vt_guard.reassert_in_background() is True
    assert slow.started.wait(_WAIT)
    assert slow.calls == [_DISABLE]

    slow.release.set()
    _join_worker()
    kwargs = mock_subprocess_run.call_args.kwargs
    assert kwargs["timeout"] == _vt_guard._TIMEOUT_SECONDS
    assert not _vt_guard._IN_FLIGHT.locked()


def test_a_request_while_one_runs_starts_no_second_setxkbmap(
    mock_subprocess_run: MagicMock,
) -> None:
    """One pass in flight covers the next request; they do not pile up."""
    slow = _SlowSetxkbmap()
    mock_subprocess_run.side_effect = slow
    _vt_guard.reassert_in_background()
    assert slow.started.wait(_WAIT)

    assert _vt_guard.reassert_in_background() is True

    slow.release.set()
    _join_worker()
    assert slow.calls == [_DISABLE]


def _keymap(options: str) -> MagicMock:
    """A ``subprocess.run`` stand-in whose ``-query`` prints ``options``."""

    def run(cmd: list[str], **_kwargs: object) -> subprocess.CompletedProcess[str]:
        out = options if cmd == _QUERY else ""
        return subprocess.CompletedProcess(cmd, 0, stdout=out, stderr="")

    return MagicMock(side_effect=run)


def _calls(mock: MagicMock) -> list[list[str]]:
    return [c.args[0] for c in mock.call_args_list]


def _twice() -> None:
    for _ in range(2):
        _vt_guard.reassert_in_background()
        _join_worker()


def test_a_later_request_loads_no_keymap_while_vt_is_still_off(
    mock_subprocess_run: MagicMock,
) -> None:
    """Each keymap load re-reads the EDID and froze X for 2 s (c890f31a21).

    Once disabled, a tick only reads the options back: no second load.
    """
    mock_subprocess_run.side_effect = _keymap(_OFF).side_effect
    _twice()
    assert _calls(mock_subprocess_run) == [_DISABLE, _QUERY]


def test_a_later_request_disables_again_once_the_option_is_gone(
    mock_subprocess_run: MagicMock, caplog: pytest.LogCaptureFixture
) -> None:
    """Something reset the keymap's options: VT is disabled again, loudly."""
    mock_subprocess_run.side_effect = _keymap(_ON).side_effect
    with caplog.at_level(logging.WARNING):
        _twice()
    assert _calls(mock_subprocess_run) == [_DISABLE, _QUERY, _DISABLE]
    assert "lost srvrkeys:none" in caplog.text


def test_a_new_input_device_disables_again_without_asking(
    mock_subprocess_run: MagicMock,
) -> None:
    """A keyboard plugged in mid-lock can carry the default keymap."""
    mock_subprocess_run.side_effect = _keymap(_OFF).side_effect
    _vt_guard.reassert_in_background()
    _join_worker()
    _vt_guard._INPUT_DEVICES.write_text('N: Name="keyboard"\nN: Name="usb"\n')
    _vt_guard.reassert_in_background()
    _join_worker()
    assert _calls(mock_subprocess_run) == [_DISABLE, _DISABLE]


@pytest.mark.parametrize(
    "failure", [OSError("no X"), subprocess.TimeoutExpired(_QUERY, 10)]
)
def test_a_failed_query_disables_again(
    mock_subprocess_run: MagicMock,
    caplog: pytest.LogCaptureFixture,
    failure: Exception,
) -> None:
    """No answer is not proof VT is still off: re-assert, and say why."""
    _vt_guard.reassert_in_background()
    _join_worker()
    mock_subprocess_run.side_effect = [failure, None]
    with caplog.at_level(logging.WARNING):
        _vt_guard.reassert_in_background()
        _join_worker()
    assert _calls(mock_subprocess_run) == [_DISABLE, _QUERY, _DISABLE]
    assert "-query failed" in caplog.text


def test_an_unreadable_device_list_disables_every_time(
    mock_subprocess_run: MagicMock,
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
) -> None:
    """Without the device list a hotplug cannot be seen: never skip."""
    monkeypatch.setattr(_vt_guard, "_INPUT_DEVICES", tmp_path / "missing")
    mock_subprocess_run.side_effect = _keymap(_OFF).side_effect
    with caplog.at_level(logging.WARNING):
        _twice()
    assert _calls(mock_subprocess_run) == [_DISABLE, _DISABLE]
    assert "Could not read" in caplog.text


def test_install_records_the_devices_the_arming_disable_covers(
    mock_subprocess_run: MagicMock,
) -> None:
    """The first tick after arming already skips the keymap load."""
    _vt_guard.install()
    mock_subprocess_run.side_effect = _keymap(_OFF).side_effect
    _vt_guard.reassert_in_background()
    _join_worker()
    assert _calls(mock_subprocess_run) == [_QUERY]


def test_a_hung_setxkbmap_is_cut_off_and_the_next_request_runs(
    mock_subprocess_run: MagicMock, caplog: pytest.LogCaptureFixture
) -> None:
    """A timeout is logged, frees the slot and does not kill the worker."""
    mock_subprocess_run.side_effect = subprocess.TimeoutExpired(_DISABLE, 10)
    with caplog.at_level(logging.WARNING):
        _vt_guard.reassert_in_background()
        _join_worker()
    assert "did not finish" in caplog.text
    assert not _vt_guard._IN_FLIGHT.locked()


def test_missing_setxkbmap_is_logged_not_run(
    monkeypatch: pytest.MonkeyPatch,
    mock_subprocess_run: MagicMock,
    caplog: pytest.LogCaptureFixture,
) -> None:
    """No ``setxkbmap`` on the PC: say so, as gatelock does, and run nothing."""
    monkeypatch.setattr(_vt_guard.shutil, "which", MagicMock(return_value=None))
    with caplog.at_level(logging.WARNING):
        _vt_guard.reassert_in_background()
        _join_worker()
    assert "VT switching stays enabled" in caplog.text
    mock_subprocess_run.assert_not_called()


def test_restore_waits_for_a_reassert_in_flight(
    mock_subprocess_run: MagicMock,
) -> None:
    """VT is restored after the worker, so the worker cannot undo it."""
    slow = _SlowSetxkbmap()
    mock_subprocess_run.side_effect = slow
    _vt_guard.reassert_in_background()
    assert slow.started.wait(_WAIT)
    done = threading.Event()
    restorer = threading.Thread(
        target=lambda: (_vt_guard.restore_after_reassert(), done.set())
    )
    restorer.start()

    assert not done.wait(0.2)
    slow.release.set()
    restorer.join(_WAIT)

    assert done.is_set()
    assert [c.args[0] for c in mock_subprocess_run.call_args_list] == [
        _DISABLE,
        _RESTORE,
    ]


def test_no_reassert_after_restore(mock_subprocess_run: MagicMock) -> None:
    """Once the lock restored VT switching, a late tick must not disable it."""
    _vt_guard.restore_after_reassert()
    mock_subprocess_run.reset_mock()

    _vt_guard.reassert_in_background()
    _join_worker()

    mock_subprocess_run.assert_not_called()
    assert not _vt_guard._IN_FLIGHT.locked()


def test_a_production_locker_routes_gatelock_through_the_guard(
    mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path
) -> None:
    """Building the locker puts both hooks in place; close() restores VT."""
    create_locker(mock_tk, tmp_path, demo_mode=False)

    assert gatelock._recovery.disable_vt_switching is _vt_guard.reassert_in_background
    assert gatelock._window.restore_vt_switching is _vt_guard.restore_after_reassert


def test_install_reopens_the_guard_for_the_next_lock(
    mock_subprocess_run: MagicMock,
) -> None:
    """A new lock in the same process re-asserts again."""
    _vt_guard.restore_after_reassert()
    _vt_guard.install()
    mock_subprocess_run.reset_mock()

    _vt_guard.reassert_in_background()
    _join_worker()

    assert mock_subprocess_run.call_args.args[0] == _DISABLE
