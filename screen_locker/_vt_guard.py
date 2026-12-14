"""Keep gatelock's periodic VT re-assert off the Tk thread.

gatelock's recovery loop re-runs ``setxkbmap -option srvrkeys:none`` on the Tk
thread every 30th one-second tick, with no timeout. The X server rebuilds the
whole keymap for it, which takes 1-2 s on a busy PC. The Tk loop froze for that
long every half minute: ``perf.slow: slow wait: tk.mainloop`` (c890f31a21,
longest 2164 ms, seen at :00 and :10 when the systemd timers fire together).

This module sends that one call to a worker thread. Nothing is weakened:

* VT switching stays disabled for the whole lock. The first disable (at
  arming, before ``mainloop``) is untouched and still runs inline.
* The re-assert still runs on gatelock's schedule. Only the wait moves.
* Restore waits for a re-assert in flight and bars any later one, so a late
  worker can never turn VT switching back off after the lock closed.

Moving the wait was not enough: the stall came back (2217 ms on 2026-12-11,
in this lock and in a second X client at the same moment). On kuhy's Xorg each
keymap load also re-reads the monitor's EDID over DDC (one ``Printing DDC
gathered Modelines`` block in ``/var/log/Xorg.0.log`` per re-assert, every
29 s while a lock is up). The whole server waits for that, so the Tk thread's
next X request did too. So the worker first checks, without loading a keymap:
it reruns ``setxkbmap -option srvrkeys:none`` only when the keymap's options
lost ``srvrkeys:none`` or an input device came or went since the last disable
(a new keyboard can bring the default keymap). Otherwise VT switching is still
off, and there is nothing to re-assert.

Installed once, in production mode, before the lock window is built.
"""

from __future__ import annotations

import importlib
import logging
from pathlib import Path
import shutil
import subprocess
import threading
from typing import Final

from gatelock._vt import restore_vt_switching

__all__ = ["install", "reassert_in_background", "restore_after_reassert"]

_logger: Final = logging.getLogger(__name__)

#: A hung ``setxkbmap`` must not pin the worker, or the restore, forever.
_TIMEOUT_SECONDS: Final = 10

#: Held by the one worker in flight. A second request while it runs is dropped:
#: the next 30 s tick asks again, and one pass already covers it.
_IN_FLIGHT: Final = threading.Lock()

#: The kernel's input device list: it changes when a keyboard is plugged in.
_INPUT_DEVICES: Final = Path("/proc/bus/input/devices")

#: The XKB option that turns the Ctrl+Alt+Fn VT switch keys into plain keys.
_NO_VT_OPTION: Final = "srvrkeys:none"


class _State:
    """Whether VT switching was restored, and the input devices it last covered."""

    restored = False
    devices: bytes | None = None


def _input_devices() -> bytes | None:
    """Return the kernel's input device list, or None when it cannot be read."""
    try:
        return _INPUT_DEVICES.read_bytes()
    except OSError as exc:
        _logger.warning(
            "Could not read %s (%s); re-asserting VT switching every time",
            _INPUT_DEVICES,
            exc,
        )
        return None


def _options_keep_vt_off(setxkbmap: str) -> bool:
    """Whether the keymap's XKB options still hold ``srvrkeys:none``.

    ``setxkbmap -query`` only reads a root window property: no keymap load, so
    no EDID re-read. Any failure answers False, so the caller re-asserts.
    """
    try:
        query = subprocess.run(
            [setxkbmap, "-query"],
            capture_output=True,
            text=True,
            check=False,
            timeout=_TIMEOUT_SECONDS,
        )
    except (subprocess.TimeoutExpired, OSError) as exc:
        _logger.warning("setxkbmap -query failed (%s); re-asserting anyway", exc)
        return False
    for line in str(query.stdout).splitlines():
        name, _, value = line.partition(":")
        if name.strip() == "options" and _NO_VT_OPTION in [
            part.strip() for part in value.split(",")
        ]:
            return True
    _logger.warning("the keymap lost %s; disabling VT switching again", _NO_VT_OPTION)
    return False


def _still_disabled(setxkbmap: str, devices: bytes | None) -> bool:
    """Whether VT switching is still off since the last disable."""
    if devices is None or devices != _State.devices:
        return False
    return _options_keep_vt_off(setxkbmap)


def _disable_now() -> None:
    """Run ``setxkbmap -option srvrkeys:none``; hold ``_IN_FLIGHT`` already."""
    try:
        if _State.restored:
            return
        setxkbmap = shutil.which("setxkbmap")
        if setxkbmap is None:
            _logger.warning("setxkbmap not found; VT switching stays enabled")
            return
        devices = _input_devices()
        if _still_disabled(setxkbmap, devices):
            return
        try:
            subprocess.run(
                [setxkbmap, "-option", _NO_VT_OPTION],
                check=False,
                timeout=_TIMEOUT_SECONDS,
            )
            _State.devices = devices
        except (subprocess.TimeoutExpired, OSError) as exc:
            _logger.warning("VT re-assert did not finish; next tick retries: %s", exc)
    finally:
        _IN_FLIGHT.release()


def reassert_in_background() -> bool:
    """Re-disable VT switching on a worker thread; never block the caller.

    Returns:
        True once the re-assert is running or one already is.
    """
    if not _IN_FLIGHT.acquire(blocking=False):
        return True
    thread = threading.Thread(target=_disable_now, name="vt-reassert", daemon=True)
    try:
        thread.start()
    except RuntimeError:
        _IN_FLIGHT.release()
        raise
    return True


def restore_after_reassert() -> None:
    """Re-enable VT switching once any re-assert in flight is done.

    The restore runs on close, off the stall watch's clock, so the wait is
    fine. The flag is set first, so no worker can disable VT after this.
    """
    _State.restored = True
    with _IN_FLIGHT:
        restore_vt_switching()


def install() -> None:
    """Route gatelock's periodic re-assert and its restore through this module."""
    _State.restored = False
    # The disable at arming covers every device present now.
    _State.devices = _input_devices()
    recovery = importlib.import_module("gatelock._recovery")
    window = importlib.import_module("gatelock._window")
    recovery.disable_vt_switching = reassert_in_background
    window.restore_vt_switching = restore_after_reassert
