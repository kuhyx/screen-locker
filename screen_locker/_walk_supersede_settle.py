"""Carry a superseded manual walk's retirement into the stores that keep state.

:mod:`screen_locker._walk_supersede` decides which manual walks a GPS walk
replaced, and ``load_workout_log`` hides them from every reader of the log.
Two places do not read the log and must be told:

* the **sync tombstones** (``_sync_tombstones``): the phone counts its manual
  budget from the synced records, so the manual's record is deleted there --
  that is what hands the weekly manual slot back on the phone too; and
* the **signed workout ledger** (``_workout_ledger``): ``earned_time`` counts
  its credit rows for shutdown and gaming time, so the manual's row leaves it.

Idempotent and cheap: run after every log write (a GPS walk can land at any
time) and on every sync push, which is also what backfills history. A
supersession, once settled, is never undone: a walk RunnerUp later drops
does not bring the manual back -- the tombstone is sticky by design.
"""

from __future__ import annotations

from dataclasses import dataclass
import json
import logging
import os
from pathlib import Path
import tempfile
from typing import TYPE_CHECKING, Any

from screen_locker._bonus_lock import bonus_lock
from screen_locker._device import device_identity
from screen_locker._sync_tombstones import add_tombstone
from screen_locker._walk_supersede import superseded_manual_ids
from screen_locker._workout_ledger import existing_rows, ledger_path

if TYPE_CHECKING:
    from collections.abc import Mapping, Sequence

_logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class SettleResult:
    """What one settle pass changed (both empty on a pass with nothing new)."""

    tombstoned: tuple[str, ...]
    ledger_rows_removed: tuple[str, ...]


def _device_id() -> str | None:
    """This PC's sync device id, or None (logged) when it cannot be read."""
    try:
        return str(device_identity().device_id)
    except (OSError, ValueError) as exc:
        _logger.warning(
            "No sync device id (%s) -- superseded manual walks are NOT "
            "tombstoned this pass, so the phone still counts them",
            exc,
        )
        return None


def _tombstone(superseded: Mapping[str, str]) -> tuple[str, ...]:
    """Ledger a sync tombstone for every superseded manual not yet tombstoned."""
    if not superseded:
        return ()
    device_id = _device_id()
    if device_id is None:
        return ()
    added: list[str] = []
    for record_id, gps_id in sorted(superseded.items()):
        reason = f"manual walk superseded by the GPS walk {gps_id}"
        try:
            fresh = add_tombstone(record_id, device_id, reason)
        except OSError as exc:
            _logger.warning(
                "Could not tombstone superseded manual walk %s (%s) -- the "
                "phone still counts it against the manual budget",
                record_id,
                exc,
            )
            continue
        if fresh:
            _logger.warning("Tombstoned %s: %s", record_id, reason)
            added.append(record_id)
    return tuple(added)


def _write_rows(path: Path, rows: list[Any]) -> None:
    """Replace the ledger's rows atomically (same layout as _workout_ledger)."""
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".ledger-", suffix=".tmp")
    with os.fdopen(fd, "w", encoding="utf-8") as handle:
        json.dump({"entries": rows}, handle, indent=2)
    Path(tmp).replace(path)


def remove_ledger_rows(
    entry_ids: set[str], path: Path | None = None
) -> tuple[str, ...]:
    """Drop the credit rows of ``entry_ids`` from the signed workout ledger.

    Each row is signed on its own, so removing one leaves the rest valid.
    Never raises: a ledger it cannot rewrite is logged, and the row keeps
    paying until a later pass succeeds.
    """
    target = path or ledger_path()
    if not entry_ids or not target.exists():
        return ()
    try:
        with bonus_lock(target):
            rows = existing_rows(target)
            if rows is None:
                return ()
            gone = [
                r
                for r in rows
                if isinstance(r, dict)
                and r.get("kind") == "credit"
                and r.get("entry_id") in entry_ids
            ]
            if not gone:
                return ()
            _write_rows(target, [r for r in rows if not any(r is g for g in gone)])
    except (OSError, ValueError) as exc:
        _logger.warning(
            "Workout ledger %s NOT updated (%s) -- superseded manual walks "
            "%s still pay shutdown and gaming time",
            target,
            exc,
            sorted(entry_ids),
        )
        return ()
    removed = tuple(str(r["entry_id"]) for r in gone)
    _logger.warning(
        "Workout ledger: removed %d superseded manual walk row(s): %s",
        len(removed),
        ", ".join(removed),
    )
    return removed


def settle_superseded(
    logs: Mapping[str, Sequence[Mapping[str, Any]]],
    ledger: Path | None = None,
) -> SettleResult:
    """Tombstone and un-ledger every manual walk a GPS walk superseded.

    ``logs`` must be the FULL log (``include_superseded=True``): the hidden
    view has, by construction, nothing left to settle.
    """
    superseded = superseded_manual_ids(logs)
    return SettleResult(
        tombstoned=_tombstone(superseded),
        ledger_rows_removed=remove_ledger_rows(set(superseded), ledger),
    )
