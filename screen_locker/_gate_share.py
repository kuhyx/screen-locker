"""Share this PC's gate results and take the other PCs' (one pass per sync).

One small document per PC, sealed with the shared crdt-sync passphrase, under
its own root so it never mixes with the workout logs the phone reads. It is a
plain document and not a merged log: a PC only ever writes its own, and only
its newest results matter.

What is published is what *this PC's* ledgers say (``shared=False``), never a
result taken from another PC, so a wrong result cannot travel in a circle and
outlive the PC that made it.
"""

from __future__ import annotations

from datetime import date
import json
import logging
from typing import TYPE_CHECKING, Final

from crdt_sync import (
    PASSWORD_FILE,
    E2eLockedError,
    RemoteSyncError,
    open_encrypted_client,
)

from screen_locker import _constants, _earned, _gate_facts
from screen_locker._day import today_str
from screen_locker._device import device_identity
from screen_locker._earned_progress import progress_for
from screen_locker._gate_facts import DeviceFacts, Fact
from screen_locker._sync_client import sync_client

if TYPE_CHECKING:
    from pathlib import Path

    from crdt_sync import Argon2Params, RemoteStore

_logger = logging.getLogger(__name__)

# ``open_encrypted_client`` seals under ``<this>-e2e``. Nothing was ever
# written to the plain path, so its one-time copy finds nothing.
_OLD_PREFIX: Final = "screen-locker-gates/devices"

# Module state so tests can redirect the passphrase and lower the key's cost.
PASSWORD_PATH: Path = PASSWORD_FILE
PARAMS: Argon2Params | None = None


def own_facts(day: date) -> DeviceFacts:
    """What this PC's own ledgers say of every gate on *day*."""
    earners = _earned.registry(day)
    firsts = _earned.first_credits(earners, day, shared=False) or {}
    progress = progress_for(day, shared=False) or {}
    gates: dict[str, Fact] = {}
    for earner in _earned.gate_earners(day):
        answer = (
            _earned.earned_units(earner, day, shared=False)
            if earner.kind == "counted"
            else _earned.earned_today(earner, shared=False)
        )
        gates[earner.name] = Fact(
            answer=int(answer or 0),
            first_credit=firsts.get(earner.name),
            progress=progress.get(earner.name),
        )
    return DeviceFacts(day=day, gates=gates)


def _passphrase() -> str:
    """The shared passphrase, or ``""`` (locked: nothing is shared)."""
    try:
        return PASSWORD_PATH.read_text(encoding="utf-8").strip()
    except OSError as exc:
        _logger.warning("crdt-sync passphrase unreadable: %s", exc)
        return ""


def _exchange(client: RemoteStore, day: date) -> dict[str, DeviceFacts]:
    """Publish this PC's results if they changed; return the other PCs'."""
    store, layout = open_encrypted_client(
        client,
        _OLD_PREFIX,
        passphrase=_passphrase(),
        params=PARAMS,
        state_dir=_constants.GATE_FACTS_FILE.parent,
    )
    texts = store.get_string_map(layout.prefix)
    me = device_identity().device_id
    own = json.dumps(_gate_facts.dump(own_facts(day)), sort_keys=True)
    if texts.pop(me, None) != own:
        store.put_file_text(f"{layout.prefix}/{me}", own, message="gate results")
        _logger.info("Shared this PC's gate results: %s", own)
    found = {
        name: _gate_facts.parse(_decode(text), name) for name, text in texts.items()
    }
    return {name: facts for name, facts in found.items() if facts is not None}


def _decode(text: str) -> object:
    """*text* as JSON; ``None`` (which ``parse`` refuses and logs) if it is not."""
    try:
        return json.loads(text)
    except ValueError as exc:
        _logger.warning("A PC's gate results are not JSON: %s", exc)
        return None


def share_gate_facts() -> bool:
    """Publish this PC's gate results and keep the other PCs'.

    Best-effort: with no sync, a locked store or a network error the results
    kept from the last pass stay in force, and the log says so.

    Returns:
        Whether today's base moved: another PC told of a gate's first payout
        this PC did not know, so a penalty applies that the daily reset left
        out. The caller then resets the day once more.
    """
    client = sync_client()
    if client is None:
        return False
    day = date.fromisoformat(today_str())
    try:
        others = _exchange(client, day)
    except (E2eLockedError, RemoteSyncError) as exc:
        _logger.warning(
            "Could not share gate results (%s) -- what another PC earned since "
            "the last sync does not count here yet",
            exc,
        )
        return False
    earners = _earned.registry(day)
    before = _earned.first_credits(earners, day)
    if not _gate_facts.save(others, _earned.HMAC_KEY_FILE):
        return False
    return _earned.first_credits(earners, day) != before
