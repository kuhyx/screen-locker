"""Whether the phone's run uploads can reach this PC at all.

The workout app sends every recorded walk and run as a TCX file to the PC's
dufs server; ``runnerup-watch`` credits it the moment it lands. When the path
is broken the phone just keeps the run queued and retries, and the PC sees
nothing -- so a finished walk earns nothing and nobody is told.

2026-12-08: dufs.service was killed at 07:42 (an agent's ``kill $(pgrep -x
dufs)`` aimed at its own test server) and a 69-minute walk at 18:13 earned
nothing until it was found by hand at 19:41.

Two checks, both reported:

* **the service** -- ``systemctl is-active dufs.service``;
* **the route the phone uses** -- an authenticated ``HEAD`` of the upload
  folder at the phone's own URL (``~/.config/dufs/logins/workout_app.env``,
  the file ``provision_run_upload.sh`` pushes to the phone). That goes through
  public DNS (DuckDNS), the router's port forward, TLS, Caddy and dufs, with
  the phone's own login -- every hop an upload needs.
"""

from __future__ import annotations

from dataclasses import dataclass
import base64
import http.client
import logging
from pathlib import Path
import shutil
import socket
import ssl
import subprocess
from urllib.parse import urlsplit

_logger = logging.getLogger(__name__)

# The system (not --user) unit serving the phone's upload inbox.
RUN_INBOX_UNIT = "dufs.service"

# The login the workout app uploads with (provision_run_upload.sh).
LOGIN_FILE = Path.home() / ".config" / "dufs" / "logins" / "workout_app.env"

_TIMEOUT_SECONDS = 10
_OK_STATUSES = frozenset({200, 207})
_PROXY_DOWN_STATUSES = frozenset({502, 503, 504})


@dataclass(frozen=True)
class InboxState:
    """Whether uploads can land, with every problem found."""

    problems: tuple[str, ...]
    hosted_here: bool = True

    @property
    def up(self) -> bool:
        """True when no check found a problem."""
        return not self.problems

    @property
    def reason(self) -> str:
        """One line a human can act on."""
        if not self.hosted_here:
            return f"another PC takes the phone's uploads (no {RUN_INBOX_UNIT} here)"
        if self.up:
            return f"{RUN_INBOX_UNIT} is active and the phone's upload URL answers"
        return "; ".join(self.problems)


def hosts_run_inbox(login_file: Path = LOGIN_FILE) -> bool:
    """Whether this PC is the one the phone uploads to.

    Only one PC runs dufs. On any other (the Yoga, 2026-12-23) there is no
    unit and no upload login, and a check for them fails every 15 minutes
    about nothing. One of the two is enough to be the host, so a host that
    lost its unit or its login file still gets a loud failure; so does a PC
    where systemd cannot be asked.

    Returns:
        False only when there is no login file and systemd knows no such unit.
    """
    if login_file.exists():
        return True
    binary = shutil.which("systemctl")
    if binary is None:
        return True
    try:
        proc = subprocess.run(
            [binary, "show", "--property=LoadState", "--value", RUN_INBOX_UNIT],
            capture_output=True,
            text=True,
            timeout=_TIMEOUT_SECONDS,
            check=False,
        )
    except OSError, subprocess.SubprocessError:
        _logger.exception("Could not ask systemd about %s", RUN_INBOX_UNIT)
        return True
    return proc.stdout.strip() != "not-found"


def service_problem() -> str | None:
    """Ask systemd whether dufs is running.

    "Could not ask" is a problem: a check that did not run must never read
    as a check that passed.

    Returns:
        None when active, else a sentence naming the state and the fix.
    """
    binary = shutil.which("systemctl")
    if binary is None:
        return f"systemctl not found -- could not check {RUN_INBOX_UNIT}"
    try:
        proc = subprocess.run(
            [binary, "is-active", RUN_INBOX_UNIT],
            capture_output=True,
            text=True,
            timeout=_TIMEOUT_SECONDS,
            check=False,
        )
    except (OSError, subprocess.SubprocessError) as exc:
        _logger.exception("Could not ask systemd about %s", RUN_INBOX_UNIT)
        return f"could not check {RUN_INBOX_UNIT}: {exc}"
    status = proc.stdout.strip() or "unknown"
    if status == "active":
        return None
    return (
        f"{RUN_INBOX_UNIT} is {status} -- start it: "
        f"sudo systemctl start {RUN_INBOX_UNIT}"
    )


def _read_login(path: Path) -> dict[str, str]:
    """Parse ``KEY=value`` lines without executing anything.

    Raises:
        OSError: The file cannot be read.
    """
    login: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        key, sep, value = line.partition("=")
        if sep and key.strip():
            login[key.strip()] = value.strip()
    return login


def _head(url: str, user: str, password: str) -> int:
    """Send an authenticated ``HEAD`` to ``url``; return the status code.

    Raises:
        OSError: DNS, connect, TLS or timeout failure.
        http.client.HTTPException: A malformed response.
    """
    parts = urlsplit(url)
    host = parts.hostname or ""
    conn_cls = (
        http.client.HTTPSConnection
        if parts.scheme == "https"
        else http.client.HTTPConnection
    )
    conn = conn_cls(host, parts.port, timeout=_TIMEOUT_SECONDS)
    token = base64.b64encode(f"{user}:{password}".encode()).decode()
    try:
        conn.request(
            "HEAD", parts.path or "/", headers={"Authorization": f"Basic {token}"}
        )
        return conn.getresponse().status
    finally:
        conn.close()


def route_problem(login_file: Path = LOGIN_FILE) -> str | None:
    """Probe the upload folder at the phone's own URL with its own login.

    Returns:
        None when it answers 200/207, else a sentence naming the broken hop.
    """
    try:
        login = _read_login(login_file)
    except OSError as exc:
        _logger.exception("Cannot read the phone's upload login %s", login_file)
        return f"cannot read the phone's upload login {login_file} ({exc}) -- route not checked"
    missing = [
        k for k in ("DUFS_URL", "DUFS_USER", "DUFS_PASSWORD") if not login.get(k)
    ]
    if missing:
        return f"{login_file} lacks {', '.join(missing)} -- route not checked"
    url = (
        login["DUFS_URL"].rstrip("/")
        + login.get("DUFS_PATH", "/RunnerUp").rstrip("/")
        + "/"
    )
    try:
        status = _head(url, login["DUFS_USER"], login["DUFS_PASSWORD"])
    except socket.gaierror as exc:
        _logger.exception("DNS lookup failed for %s", url)
        return f"{url}: DNS lookup failed ({exc}) -- is DuckDNS up to date?"
    except ssl.SSLError as exc:
        _logger.exception("TLS failed for %s", url)
        return f"{url}: TLS failed ({exc}) -- check Caddy's certificate"
    except (OSError, http.client.HTTPException) as exc:
        _logger.exception("Could not reach %s", url)
        return (
            f"{url}: unreachable ({exc}) -- check the router's port forward "
            "and that Caddy is running"
        )
    if status in _OK_STATUSES:
        return None
    if status in {401, 403}:
        return (
            f"{url}: the phone's login was rejected (HTTP {status}) -- "
            "re-run provision_run_upload.sh"
        )
    if status in _PROXY_DOWN_STATUSES:
        return f"{url}: Caddy cannot reach dufs (HTTP {status})"
    return f"{url}: unexpected HTTP {status}"


def run_inbox_state(login_file: Path = LOGIN_FILE) -> InboxState:
    """Run both checks and collect every problem.

    Returns:
        The combined state; no problems on a PC the phone does not upload to.
    """
    if not hosts_run_inbox(login_file):
        return InboxState(problems=(), hosted_here=False)
    problems = [p for p in (service_problem(), route_problem(login_file)) if p]
    return InboxState(problems=tuple(problems))
