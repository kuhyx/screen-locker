"""Tests for ``_gate_share``: two PCs trade gate results through one store.

The store is a plain dict with the calls ``crdt_sync`` makes, so the real
sealing, key header and layout run. Each "PC" is its own device id, copy file
and ledgers.
"""

from __future__ import annotations

from datetime import date, timedelta
import json
import logging
from typing import TYPE_CHECKING
from unittest.mock import MagicMock, patch

from crdt_sync import Argon2Params, RemoteSyncError
import pytest

from screen_locker import _constants, _earned, _gate_facts, _gate_share
from screen_locker._day import today_str
from screen_locker._gate_facts import DeviceFacts, Fact
from screen_locker._gate_share import own_facts, share_gate_facts
from screen_locker._shutdown_base import reset_to_base_if_new_day
from screen_locker.tests._earned_fixtures import signing_key
from screen_locker.tests.conftest import create_locker

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

_TODAY = date.fromisoformat(today_str())
_ROOT = "screen-locker-gates/devices-e2e"


class DictStore:
    """A remote in memory; ``puts`` counts the writes."""

    def __init__(self) -> None:
        """Start empty."""
        self.files: dict[str, str] = {}
        self.puts: list[str] = []

    def list_directory(self, path: str) -> list[str]:
        """The names directly under *path*."""
        under = [p[len(path) + 1 :] for p in self.files if p.startswith(f"{path}/")]
        return sorted({rest.split("/")[0] for rest in under})

    def get_file_text(self, path: str) -> str | None:
        """One text, or ``None``."""
        return self.files.get(path)

    def put_file_text(self, path: str, text: str, *, message: str) -> None:
        """Keep *text*."""
        del message
        self.puts.append(path)
        self.files[path] = text

    def get_string_map(self, path: str) -> dict[str, str]:
        """Every text directly under *path*."""
        return {n: self.files[f"{path}/{n}"] for n in self.list_directory(path)}


@pytest.fixture
def store(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Iterator[DictStore]:
    """A shared remote, this PC's key and passphrase, and a cheap Argon2.

    Yields:
        The remote both PCs reach.
    """
    remote = DictStore()
    password = tmp_path / "password"
    password.write_text("a passphrase\n", encoding="utf-8")
    monkeypatch.setattr(_gate_share, "PASSWORD_PATH", password)
    monkeypatch.setattr(_gate_share, "PARAMS", Argon2Params(8, 1, 1))
    monkeypatch.setattr(_gate_share, "sync_client", lambda: remote)
    with signing_key(tmp_path):
        yield remote


def _pass_as(device: str, facts: DeviceFacts) -> bool:
    """One sharing pass of the PC *device*, whose own ledgers say *facts*."""
    with (
        patch.object(_gate_share, "device_identity") as identity,
        patch.object(_gate_share, "own_facts", return_value=facts),
    ):
        identity.return_value.device_id = device
        return share_gate_facts()


def _day(day: date = _TODAY, **gates: Fact) -> DeviceFacts:
    return DeviceFacts(day, gates)


class TestTheTrade:
    """What one PC earned counts on the other after both synced."""

    def test_the_laptop_learns_the_tutor_minutes(self, store: DictStore) -> None:
        """The whole point: 60 tutor minutes on the main PC count here."""
        _pass_as("main", _day(tutor=Fact(60)))
        _pass_as("laptop", _day(tutor=Fact(0)))
        assert set(_gate_facts.load(_earned.HMAC_KEY_FILE)) == {"main"}
        assert _earned.gate_answers()["tutor"] == 60
        assert len(store.puts) == 3  # the key header and one document per PC

    def test_the_documents_are_sealed(self, store: DictStore) -> None:
        """Nobody reads a gate's name off the server."""
        _pass_as("main", _day(tutor=Fact(60)))
        assert "tutor" not in store.files[f"{_ROOT}/main"]

    def test_only_a_change_is_written(self, store: DictStore) -> None:
        """A pass every few minutes must not write the same thing each time."""
        _pass_as("main", _day(tutor=Fact(15)))
        before = len(store.puts)
        _pass_as("main", _day(tutor=Fact(15)))
        assert len(store.puts) == before
        _pass_as("main", _day(tutor=Fact(30)))
        assert len(store.puts) == before + 1

    def test_a_new_first_payout_moves_the_base_once(self, store: DictStore) -> None:
        """The first pass says so, the next has nothing new to say."""
        del store
        gate = next(e for e in _earned.registry(_TODAY) if e.penalty_from is not None)
        paid = Fact(1, _TODAY - timedelta(days=9))
        assert not _pass_as("main", _day(**{gate.name: paid}))
        assert _pass_as("laptop", _day())
        assert not _pass_as("laptop", _day())

    def test_own_facts_leave_out_what_another_pc_told(self, store: DictStore) -> None:
        """A result must not travel in a circle and outlive its maker."""
        del store
        _pass_as("main", _day(tutor=Fact(60, _TODAY)))
        _pass_as("laptop", _day())
        assert _earned.gate_answers()["tutor"] == 60
        assert set(own_facts(_TODAY).gates) == {
            e.name for e in _earned.gate_earners(_TODAY)
        }
        assert own_facts(_TODAY).gates["tutor"] == Fact()


class TestWhatGoesWrong:
    """Every failure is logged and the last known results stay."""

    def test_no_sync(self, monkeypatch: pytest.MonkeyPatch) -> None:
        """Sync is off (its reason is logged by ``sync_client`` itself)."""
        monkeypatch.setattr(_gate_share, "sync_client", lambda: None)
        assert not share_gate_facts()

    def test_a_network_error_keeps_the_last_results(
        self, store: DictStore, caplog: pytest.LogCaptureFixture
    ) -> None:
        """Offline this evening still counts what the last pass brought."""
        _pass_as("main", _day(tutor=Fact(60)))
        _pass_as("laptop", _day())
        with (
            patch.object(store, "get_string_map", side_effect=RemoteSyncError("off")),
            caplog.at_level(logging.WARNING),
        ):
            assert not _pass_as("laptop", _day())
        assert "Could not share gate results" in caplog.text
        assert _earned.gate_answers()["tutor"] == 60

    def test_no_passphrase(
        self, store: DictStore, tmp_path: Path, caplog: pytest.LogCaptureFixture
    ) -> None:
        """A PC without the shared passphrase writes nothing in the open."""
        (tmp_path / "password").unlink()
        with caplog.at_level(logging.WARNING):
            assert not _pass_as("main", _day(tutor=Fact(60)))
        assert "passphrase unreadable" in caplog.text
        assert store.files == {}

    def test_a_document_that_is_not_ours(
        self, store: DictStore, caplog: pytest.LogCaptureFixture
    ) -> None:
        """Text that is no JSON is dropped by name; the others still count."""
        _pass_as("main", _day(tutor=Fact(60)))
        with patch.object(_gate_facts, "dump", return_value={}):
            _pass_as("strange", _day())
        with (
            patch.object(json, "dumps", return_value="no json"),
            patch.object(_gate_facts, "save", return_value=True),
        ):
            _pass_as("broken", _day())
        with caplog.at_level(logging.WARNING):
            _pass_as("laptop", _day())
        assert "not JSON" in caplog.text
        assert "strange" in caplog.text
        assert set(_gate_facts.load(_earned.HMAC_KEY_FILE)) == {"main"}
        assert len(store.list_directory(_ROOT)) == 4

    def test_a_copy_that_cannot_be_kept(self, store: DictStore, tmp_path: Path) -> None:
        """Without the signing key nothing is learnt, so nothing moved."""
        del store
        (tmp_path / "hmac.key").unlink()
        assert not _pass_as("laptop", _day())


class TestTheSyncPass:
    """``sync_now`` shares first, resets again if it must, then pays."""

    @pytest.mark.parametrize("moved", [True, False])
    def test_order(
        self, mock_tk: MagicMock, mock_sys_exit: MagicMock, tmp_path: Path, moved: bool
    ) -> None:
        """A base that moved is reset before this pass pays the bonuses."""
        del mock_sys_exit
        locker = create_locker(mock_tk, tmp_path)
        calls = MagicMock()
        calls.share.return_value = moved
        mixin = "screen_locker._sync_mixin"
        with (
            patch(f"{mixin}.share_gate_facts", calls.share),
            patch(f"{mixin}.reset_to_base_if_new_day", calls.reset),
            patch(f"{mixin}.apply_flat_bonuses_if_new", calls.pay),
        ):
            locker.sync_now()
        names = [c[0] for c in calls.mock_calls]
        assert names == ["share", *(["reset"] if moved else []), "pay"]
        if moved:
            assert calls.reset.call_args.kwargs == {"again": True}

    @pytest.mark.parametrize(("stamped", "runs"), [(True, True), (False, False)])
    def test_again_repeats_only_todays_reset(
        self, tmp_path: Path, stamped: bool, runs: bool
    ) -> None:
        """A day not reset yet is left to the daily reset, with its own guards."""
        state = tmp_path / "base.json"
        last = _TODAY if stamped else _TODAY - timedelta(days=1)
        state.write_text(json.dumps({"last_reset_date": last.isoformat()}))
        mixin = MagicMock()
        assert reset_to_base_if_new_day(state, mixin, again=True) is runs
        assert mixin._write_shutdown_config.called is runs


def test_the_suite_never_reads_the_real_copy(tmp_path: Path) -> None:
    """A real copy would add this PC's minutes to every other test."""
    assert _constants.GATE_FACTS_FILE.parent == tmp_path
