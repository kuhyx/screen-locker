"""Tests for ``_gate_facts``: the signed copy of the other PCs' gate results.

A second PC has no tutor or CS2 ledger, so its evening came out shorter than
the main PC's (2026-12-23). These tests write another PC's results the way
``_gate_share`` does, then ask the readers the shutdown sum is built from.
"""

from __future__ import annotations

from datetime import date, timedelta
import json
import logging
from typing import TYPE_CHECKING
from unittest.mock import patch

import earned_time
import pytest

from screen_locker import _constants, _earned, _earned_progress, _gate_facts
from screen_locker._day import today_str
from screen_locker._gate_facts import DeviceFacts, Fact
from screen_locker.tests._earned_fixtures import (
    credit,
    register,
    signing_key,
    write_ledger,
)
from screen_locker.tests._progress_fixtures import ODD, put_progress

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

_TODAY = date.fromisoformat(today_str())
_ONE = timedelta(days=1)
_FULL = Fact(3, _TODAY - _ONE, earned_time.Progress(2, 3))


@pytest.fixture
def key(tmp_path: Path) -> Iterator[Path]:
    """A signing key under tmp_path, bound where ``_earned`` reads it."""
    with signing_key(tmp_path) as path:
        yield path


def _share(key: Path, *facts: Fact, name: str = "odd", day: date = _TODAY) -> None:
    """Keep one other PC per fact, each with gate *name*'s result on *day*."""
    devices = {f"pc{n}": DeviceFacts(day, {name: f}) for n, f in enumerate(facts)}
    assert _gate_facts.save(devices, key)


class TestTheCopy:
    """What is kept is read back; what cannot be trusted counts for nothing."""

    def test_round_trip(self, key: Path) -> None:
        """Every field survives the file, and so does a gate with nothing."""
        kept = {"pc": DeviceFacts(_TODAY, {"odd": _FULL, "even": Fact()})}
        assert _gate_facts.save(kept, key)
        assert _gate_facts.load(key) == kept

    def test_no_copy_yet(self, key: Path) -> None:
        """A PC that never shared has nothing, and that is no warning."""
        assert _gate_facts.load(key) == {}

    def test_an_edited_copy_is_refused(
        self, key: Path, caplog: pytest.LogCaptureFixture
    ) -> None:
        """Minutes typed into the file by hand fail the signature."""
        _share(key, Fact(answer=1))
        path = _constants.GATE_FACTS_FILE
        path.write_text(path.read_text().replace('"answer": 1', '"answer": 60'))
        with caplog.at_level(logging.WARNING):
            assert _gate_facts.load(key) == {}
        assert "fail their signature" in caplog.text

    @pytest.mark.parametrize("text", ["{", "[]"])
    def test_a_broken_copy_is_refused(self, key: Path, text: str) -> None:
        """A cut file or another shape counts for nothing."""
        _constants.GATE_FACTS_FILE.write_text(text)
        assert _gate_facts.load(key) == {}

    def test_without_the_key_nothing_is_kept_or_read(
        self, key: Path, caplog: pytest.LogCaptureFixture
    ) -> None:
        """A PC with no key cannot sign, so it neither writes nor trusts."""
        _share(key, _FULL)
        key.unlink()
        with caplog.at_level(logging.WARNING):
            assert _gate_facts.load(key) == {}
            assert not _gate_facts.save({}, key)
        assert "Cannot read the gate results' key" in caplog.text

    def test_a_full_disk_is_reported(
        self, key: Path, caplog: pytest.LogCaptureFixture
    ) -> None:
        """A failed write says so and leaves the caller to go on."""
        with (
            patch("pathlib.Path.write_text", side_effect=OSError("full")),
            caplog.at_level(logging.WARNING),
        ):
            assert not _gate_facts.save({}, key)
        assert "Could not keep" in caplog.text


class TestParse:
    """A document of another PC is read whole or not at all."""

    @pytest.mark.parametrize(
        "raw",
        [
            None,
            {"kind": "other"},
            {"kind": "gate_facts"},
            {"kind": "gate_facts", "day": "soon", "gates": {}},
            {"kind": "gate_facts", "day": "2026-12-23", "gates": []},
            {"kind": "gate_facts", "day": "2026-12-23", "gates": {"odd": 1}},
            {
                "kind": "gate_facts",
                "day": "2026-12-23",
                "gates": {"odd": {"first_credit": 5}},
            },
        ],
    )
    def test_malformed(self, raw: object, caplog: pytest.LogCaptureFixture) -> None:
        """The log names the PC whose document was refused."""
        with caplog.at_level(logging.WARNING):
            assert _gate_facts.parse(raw, "laptop") is None
        assert "laptop" in caplog.text

    def test_odd_counts_are_zero_and_done_never_passes_its_target(self) -> None:
        """A negative or text count is 0; 9 of 3 is 3 of 3."""
        gates = {
            "odd": {"answer": -5, "done": 9, "target": 3},
            "even": {"answer": "60", "done": 1, "target": 0},
        }
        raw = {"kind": "gate_facts", "day": "2026-12-23", "gates": gates}
        found = _gate_facts.parse(json.loads(json.dumps(raw)), "pc")
        assert found is not None
        assert found.gates["odd"] == Fact(progress=earned_time.Progress(3, 3))
        assert found.gates["even"] == Fact()


class TestTheReaders:
    """The best result of all PCs counts, never their sum."""

    def test_units_are_the_most_not_the_sum(self, key: Path) -> None:
        """Two PCs that read one synced ledger both report its 40 minutes."""
        _share(key, Fact(answer=40), Fact(answer=45))
        assert _gate_facts.shared_units("odd", _TODAY, key) == 45
        assert _gate_facts.shared_units("even", _TODAY, key) == 0

    def test_another_days_results_do_not_count(self, key: Path) -> None:
        """Yesterday's yes is not today's, but a first credit stays true."""
        _share(key, _FULL, day=_TODAY - _ONE)
        assert _gate_facts.shared_units("odd", _TODAY, key) == 0
        assert _gate_facts.better_progress("odd", _TODAY, key, None) is None
        first = _gate_facts.earliest_credit("odd", _TODAY, key, None)
        assert first == _TODAY - _ONE

    def test_the_larger_share_wins(self, key: Path) -> None:
        """2 of 3 beats 1 of 2 and loses to 3 of 4."""
        _share(key, _FULL, Fact())
        own = earned_time.Progress
        best = _gate_facts.better_progress
        assert best("odd", _TODAY, key, own(1, 2)) == own(2, 3)
        assert best("odd", _TODAY, key, own(3, 4)) == own(3, 4)

    def test_the_first_credit_is_the_earliest_known(self, key: Path) -> None:
        """This PC's own day counts too; one after the asked day does not."""
        _share(key, _FULL, Fact(first_credit=_TODAY + _ONE))
        earliest = _gate_facts.earliest_credit
        assert earliest("odd", _TODAY, key, _TODAY) == _TODAY - _ONE
        assert earliest("odd", _TODAY, key, _TODAY - 9 * _ONE) == _TODAY - 9 * _ONE
        assert earliest("even", _TODAY, key, None) is None


class TestTheSum:
    """``_earned`` and ``_earned_progress`` take the better of both PCs."""

    def test_a_flat_gate_paid_elsewhere_is_done_here(
        self, key: Path, monkeypatch: pytest.MonkeyPatch
    ) -> None:
        """Without the shared answer this PC still says no."""
        register(monkeypatch, ODD)
        write_ledger(ODD, [])
        _share(key, Fact(answer=1))
        assert _earned.earned_today(ODD) is True
        assert _earned.earned_today(ODD, shared=False) is False

    def test_a_shared_no_never_takes_back_a_local_yes(self, key: Path) -> None:
        """The other PC's 0 leaves this PC's credit alone."""
        write_ledger(ODD, [credit(ODD)])
        _share(key, Fact(answer=0))
        assert _earned.earned_today(ODD) is True

    def test_counted_units(self, key: Path) -> None:
        """The tutor minutes of the other PC count; with none, the own answer."""
        tutor = earned_time.TUTOR
        write_ledger(tutor, [])
        own = _earned.earned_units(tutor, _TODAY, shared=False)
        assert not own
        assert _earned.earned_units(tutor, _TODAY) == own
        _share(key, Fact(answer=60), name=tutor.name)
        assert _earned.earned_units(tutor, _TODAY) == 60
        assert _earned.earned_units(tutor, _TODAY, shared=False) == own

    def test_first_credits(self, key: Path) -> None:
        """A penalty of a gate only the other PC has applies here too."""
        cs2 = next(e for e in _earned.registry(_TODAY) if e.penalty_from is not None)
        write_ledger(cs2, [])
        _share(key, _FULL, name=cs2.name)
        both = _earned.first_credits((cs2,), _TODAY)
        assert both == {cs2.name: _TODAY - _ONE}
        own = _earned.first_credits((cs2,), _TODAY, shared=False)
        assert own == {cs2.name: None}

    def test_progress(self, key: Path, monkeypatch: pytest.MonkeyPatch) -> None:
        """The larger share reaches the sum and the live term alike."""
        register(monkeypatch, ODD)
        put_progress(ODD, [(1, 5)])
        alone = _earned_progress.term_minutes(ODD, _TODAY, answer=False)
        _share(key, _FULL)
        shared = _earned_progress.progress_for(_TODAY)
        assert shared is not None
        assert shared["odd"] == earned_time.Progress(2, 3)
        own = _earned_progress.progress_for(_TODAY, shared=False)
        assert own is not None
        assert own["odd"] == earned_time.Progress(1, 5)
        assert _earned_progress.term_minutes(ODD, _TODAY, answer=False) > alone
