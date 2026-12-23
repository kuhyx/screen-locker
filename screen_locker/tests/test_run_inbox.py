"""Tests for the run inbox check: a dead upload path must never pass silently."""

from __future__ import annotations

import http.client
import socket
import ssl
import subprocess
from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

import pytest

from screen_locker import _run_inbox as ri
from screen_locker._run_inbox import RUN_INBOX_UNIT, InboxState
from scripts import check_run_inbox

if TYPE_CHECKING:
    from pathlib import Path

_PKG = "screen_locker._run_inbox"
_URL = "https://cloud.example/RunnerUp/"


def _proc(stdout: str) -> MagicMock:
    return MagicMock(stdout=stdout, returncode=0 if stdout == "active\n" else 3)


def _systemctl(stdout: str):
    return (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(f"{_PKG}.subprocess.run", return_value=_proc(stdout)),
    )


@pytest.fixture
def login(tmp_path: Path) -> Path:
    path = tmp_path / "workout_app.env"
    path.write_text(
        "DUFS_URL=https://cloud.example/\nDUFS_USER=workout_app\n"
        "DUFS_PASSWORD=pw=with=equals\nDUFS_PATH=/RunnerUp\nnot a pair\n",
        encoding="utf-8",
    )
    return path


# --- service ---------------------------------------------------------------


def test_active_service_has_no_problem() -> None:
    which, run = _systemctl("active\n")
    with which, run as mock_run:
        assert ri.service_problem() is None
    assert mock_run.call_args.args[0] == [
        "/usr/bin/systemctl",
        "is-active",
        RUN_INBOX_UNIT,
    ]


def test_inactive_service_names_the_fix() -> None:
    which, run = _systemctl("inactive\n")
    with which, run:
        problem = ri.service_problem()
    assert problem is not None
    assert "inactive" in problem
    assert f"sudo systemctl start {RUN_INBOX_UNIT}" in problem


def test_empty_systemctl_output_is_unknown_not_up() -> None:
    which, run = _systemctl("")
    with which, run:
        assert "unknown" in (ri.service_problem() or "")


def test_missing_systemctl_is_a_problem() -> None:
    with patch(f"{_PKG}.shutil.which", return_value=None):
        assert "systemctl not found" in (ri.service_problem() or "")


def test_systemctl_crash_is_a_problem() -> None:
    with (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(f"{_PKG}.subprocess.run", side_effect=subprocess.TimeoutExpired("x", 10)),
    ):
        assert "could not check" in (ri.service_problem() or "")


# --- route -----------------------------------------------------------------


@pytest.mark.parametrize("status", [200, 207])
def test_route_ok(login: Path, status: int) -> None:
    with patch(f"{_PKG}._head", return_value=status) as head:
        assert ri.route_problem(login) is None
    head.assert_called_once_with(_URL, "workout_app", "pw=with=equals")


@pytest.mark.parametrize(
    ("status", "needle"),
    [
        (401, "login was rejected"),
        (403, "login was rejected"),
        (502, "Caddy cannot reach dufs"),
        (418, "unexpected HTTP 418"),
    ],
)
def test_route_bad_status(login: Path, status: int, needle: str) -> None:
    with patch(f"{_PKG}._head", return_value=status):
        assert needle in (ri.route_problem(login) or "")


@pytest.mark.parametrize(
    ("exc", "needle"),
    [
        (socket.gaierror("no name"), "DNS lookup failed"),
        (ssl.SSLError("bad cert"), "TLS failed"),
        (TimeoutError("timed out"), "unreachable"),
        (http.client.BadStatusLine("x"), "unreachable"),
    ],
)
def test_route_network_errors(login: Path, exc: Exception, needle: str) -> None:
    with patch(f"{_PKG}._head", side_effect=exc):
        assert needle in (ri.route_problem(login) or "")


def test_route_missing_login_file_is_a_problem(tmp_path: Path) -> None:
    assert "cannot read" in (ri.route_problem(tmp_path / "nope.env") or "")


def test_route_incomplete_login_is_a_problem(tmp_path: Path) -> None:
    path = tmp_path / "x.env"
    path.write_text("DUFS_URL=https://cloud.example\n", encoding="utf-8")
    problem = ri.route_problem(path) or ""
    assert "DUFS_USER" in problem
    assert "DUFS_PASSWORD" in problem


@pytest.mark.parametrize(
    ("url", "cls_name", "port"),
    [
        ("https://cloud.example/RunnerUp/", "HTTPSConnection", None),
        ("http://127.0.0.1:5000/RunnerUp/", "HTTPConnection", 5000),
    ],
)
def test_head_sends_basic_auth(url: str, cls_name: str, port: int | None) -> None:
    conn = MagicMock()
    conn.getresponse.return_value.status = 207
    with patch(f"{_PKG}.http.client.{cls_name}", return_value=conn) as cls:
        assert ri._head(url, "u", "p") == 207
    assert cls.call_args.args[1] == port
    method, path = conn.request.call_args.args
    assert (method, path) == ("HEAD", "/RunnerUp/")
    assert conn.request.call_args.kwargs["headers"] == {"Authorization": "Basic dTpw"}
    conn.close.assert_called_once()


# --- is this PC the host? ---------------------------------------------------


def test_login_file_alone_makes_this_pc_the_host(login: Path) -> None:
    with patch(f"{_PKG}.subprocess.run") as run:
        assert ri.hosts_run_inbox(login)
    run.assert_not_called()


@pytest.mark.parametrize(
    ("load_state", "hosted"),
    [("not-found\n", False), ("loaded\n", True), ("masked\n", True), ("", True)],
)
def test_without_login_file_the_unit_decides(
    tmp_path: Path, load_state: str, *, hosted: bool
) -> None:
    which, run = _systemctl(load_state)
    with which, run:
        assert ri.hosts_run_inbox(tmp_path / "nope.env") is hosted


def test_systemd_that_cannot_be_asked_counts_as_host(tmp_path: Path) -> None:
    path = tmp_path / "nope.env"
    with patch(f"{_PKG}.shutil.which", return_value=None):
        assert ri.hosts_run_inbox(path)
    with (
        patch(f"{_PKG}.shutil.which", return_value="/usr/bin/systemctl"),
        patch(f"{_PKG}.subprocess.run", side_effect=OSError("no")),
    ):
        assert ri.hosts_run_inbox(path)


def test_a_pc_that_is_not_the_host_has_no_problem(tmp_path: Path) -> None:
    with (
        patch(f"{_PKG}.hosts_run_inbox", return_value=False),
        patch(f"{_PKG}.service_problem") as service,
        patch(f"{_PKG}.route_problem") as route,
    ):
        state = ri.run_inbox_state(tmp_path / "nope.env")
    assert state.up
    assert "another PC" in state.reason
    service.assert_not_called()
    route.assert_not_called()


# --- combined state --------------------------------------------------------


def test_state_reports_every_problem(login: Path) -> None:
    with (
        patch(f"{_PKG}.service_problem", return_value="svc down"),
        patch(f"{_PKG}.route_problem", return_value="route down"),
    ):
        state = ri.run_inbox_state(login)
    assert not state.up
    assert state.problems == ("svc down", "route down")
    assert state.reason == "svc down; route down"


def test_state_up(login: Path) -> None:
    with (
        patch(f"{_PKG}.service_problem", return_value=None),
        patch(f"{_PKG}.route_problem", return_value=None),
    ):
        state = ri.run_inbox_state(login)
    assert state.up
    assert "answers" in state.reason


# --- script ----------------------------------------------------------------


def test_script_down_notifies_and_fails(capsys: pytest.CaptureFixture[str]) -> None:
    down = InboxState(problems=("dufs.service is inactive", "route broken"))
    with (
        patch.object(check_run_inbox, "run_inbox_state", return_value=down),
        patch.object(check_run_inbox, "send_notification") as notify,
    ):
        assert check_run_inbox.main(["--quiet"]) == 1
    notify.assert_called_once_with(
        "Walk/run uploads are blocked", "dufs.service is inactive; route broken"
    )
    err = capsys.readouterr().err
    assert "  dufs.service is inactive\n" in err
    assert "  route broken\n" in err


def test_script_up_quiet_says_nothing(capsys: pytest.CaptureFixture[str]) -> None:
    with (
        patch.object(check_run_inbox, "run_inbox_state", return_value=InboxState(())),
        patch.object(check_run_inbox, "send_notification") as notify,
    ):
        assert check_run_inbox.main(["--quiet"]) == 0
    notify.assert_not_called()
    assert capsys.readouterr().err == ""


def test_script_up_verbose_reports_ok(capsys: pytest.CaptureFixture[str]) -> None:
    with patch.object(check_run_inbox, "run_inbox_state", return_value=InboxState(())):
        assert check_run_inbox.main([]) == 0
    assert capsys.readouterr().err.startswith("OK: ")
