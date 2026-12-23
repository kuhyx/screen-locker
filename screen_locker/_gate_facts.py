"""What the gates on the other PCs earned: this PC's own signed copy.

A gate's ledger lives on the PC it runs on. LeetCode, reading and the workouts
sync their own; the tutor and CS2 practice do not, so a second PC summed the
same day up to a shorter evening (2026-12-23). A ledger row is not enough
either: CS2 pays a day out of its bank with no row at all. So each PC shares
its gates' *results*, and this module keeps and reads the newest ones.

:mod:`screen_locker._gate_share` fetches them; the readers here are asked by
:mod:`screen_locker._earned`, which takes the better of its own ledger and
these. A result can only add: a shared "no" never takes back a local "yes".

The copy is signed with this PC's key, like every ledger: a file edited by
hand fails its signature, is logged and counts for nothing.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date
import json
import logging
from typing import TYPE_CHECKING, Any

import earned_time

from screen_locker import _constants

if TYPE_CHECKING:
    from collections.abc import Iterator, Mapping
    from pathlib import Path

_logger = logging.getLogger(__name__)

_KIND = "gate_facts"


@dataclass(frozen=True)
class Fact:
    """One gate's result on one PC.

    Attributes:
        answer: Units that count for the day; a once-a-day gate's yes is 1.
        first_credit: The first day the gate ever paid out there.
        progress: The day's signed "done N of M" there.
    """

    answer: int = 0
    first_credit: date | None = None
    progress: earned_time.Progress | None = None


@dataclass(frozen=True)
class DeviceFacts:
    """Every gate's result on one PC, for one day."""

    day: date
    gates: Mapping[str, Fact]


def _count(raw: object) -> int:
    """A count of units: a whole number above 0, else 0."""
    return raw if isinstance(raw, int) and raw > 0 else 0


def _parse_fact(raw: Mapping[str, Any]) -> Fact:
    """One gate's entry. Raises ``ValueError``/``TypeError`` on a bad date."""
    first = raw.get("first_credit")
    done, target = _count(raw.get("done")), _count(raw.get("target"))
    return Fact(
        answer=_count(raw.get("answer")),
        first_credit=None if first is None else date.fromisoformat(first),
        progress=earned_time.Progress(min(done, target), target) if target else None,
    )


def _parse_device(raw: object) -> DeviceFacts:
    """One PC's document. Raises on anything that is not one."""
    if not isinstance(raw, dict) or raw.get("kind") != _KIND:
        msg = f"not a {_KIND} document"
        raise TypeError(msg)
    return DeviceFacts(
        day=date.fromisoformat(raw["day"]),
        gates={str(name): _parse_fact(f) for name, f in raw["gates"].items()},
    )


def parse(raw: object, source: str) -> DeviceFacts | None:
    """The facts one PC shared; ``None``, logged, when they are malformed."""
    try:
        return _parse_device(raw)
    except (AttributeError, KeyError, TypeError, ValueError) as exc:
        _logger.warning(
            "Gate results of %s are malformed (%r); they count for nothing",
            source,
            exc,
        )
        return None


def dump(facts: DeviceFacts) -> dict[str, Any]:
    """*facts* as JSON data, :func:`parse`'s inverse; no clock, so no churn."""
    gates: dict[str, dict[str, Any]] = {}
    for name, fact in facts.gates.items():
        entry: dict[str, Any] = {"answer": fact.answer}
        if fact.first_credit is not None:
            entry["first_credit"] = fact.first_credit.isoformat()
        if fact.progress is not None:
            entry["done"] = fact.progress.done
            entry["target"] = fact.progress.target
        gates[name] = entry
    return {"kind": _KIND, "day": facts.day.isoformat(), "gates": gates}


def _read_key(key_file: Path) -> bytes | None:
    try:
        key = key_file.read_bytes().strip()
    except OSError as exc:
        _logger.warning("Cannot read the gate results' key %s (%s)", key_file, exc)
        return None
    return key or None


def save(devices: Mapping[str, DeviceFacts], key_file: Path) -> bool:
    """Sign and keep the other PCs' results; ``False``, logged, on failure."""
    key = _read_key(key_file)
    if key is None:
        return False
    body: dict[str, object] = {
        "devices": {name: dump(facts) for name, facts in devices.items()}
    }
    body["hmac"] = earned_time.entry_signature(body, key)
    path = _constants.GATE_FACTS_FILE
    staged = path.with_suffix(".tmp")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        staged.write_text(json.dumps(body, indent=2), encoding="utf-8")
        staged.replace(path)
    except OSError as exc:
        _logger.warning("Could not keep the other PCs' gate results: %s", exc)
        return False
    return True


def load(key_file: Path) -> dict[str, DeviceFacts]:
    """The other PCs' results by device; empty when there are none to trust."""
    path = _constants.GATE_FACTS_FILE
    if not path.exists():
        return {}
    key = _read_key(key_file)
    if key is None:
        return {}
    try:
        body = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        _logger.warning("Gate results %s are unreadable (%s)", path, exc)
        return {}
    if not isinstance(body, dict) or not earned_time.verified(body, key):
        _logger.warning("Gate results %s fail their signature; ignored", path)
        return {}
    found = {name: parse(raw, name) for name, raw in body["devices"].items()}
    return {name: facts for name, facts in found.items() if facts is not None}


def _on(name: str, day: date, key_file: Path) -> Iterator[Fact]:
    """Each PC's result of gate *name*, from the PCs whose results are *day*'s."""
    for facts in load(key_file).values():
        if facts.day == day and name in facts.gates:
            yield facts.gates[name]


def shared_units(name: str, day: date, key_file: Path) -> int:
    """The most units another PC counted for *day*; 0 when none did.

    The most, not the sum: two PCs that read one synced ledger both report it.
    """
    return max((fact.answer for fact in _on(name, day, key_file)), default=0)


def better_progress(
    name: str, day: date, key_file: Path, own: earned_time.Progress | None
) -> earned_time.Progress | None:
    """The larger share of *own* and what the other PCs signed for *day*."""
    best = own
    for fact in _on(name, day, key_file):
        new = fact.progress
        if new is not None and (
            best is None or new.done * best.target > best.done * new.target
        ):
            best = new
    return best


def earliest_credit(
    name: str, day: date, key_file: Path, own: date | None
) -> date | None:
    """The first day up to *day* that gate *name* paid out, on any PC.

    Every PC's newest results count here, whatever their day: a first credit
    does not change. Without it a gate this PC never saw paying has no
    penalty, and this PC's evening would start later than the other's.
    """
    known = [own] if own is not None else []
    for facts in load(key_file).values():
        first = facts.gates.get(name, Fact()).first_credit
        if first is not None and first <= day:
            known.append(first)
    return min(known, default=None)
