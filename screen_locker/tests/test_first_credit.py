"""Tests for ``_first_credit``: one signature pass per state of a ledger.

``maturity`` is the real one, wrapped to count its calls: the answers come
from signed rows on disk, and only the number of reads is under test.
"""

from __future__ import annotations

from datetime import date, datetime, time, timedelta
import logging
from typing import TYPE_CHECKING
from unittest.mock import Mock

import earned_time
import pytest

from screen_locker import _earned
from screen_locker._first_credit import first_credit
from screen_locker.tests._earned_fixtures import credit, signing_key, write_ledger

if TYPE_CHECKING:
    from collections.abc import Iterator
    from pathlib import Path

_DAY = date(2026, 10, 8)
_ONE = timedelta(days=1)


def _any_credit(row: dict[str, object], window: tuple[float, float]) -> bool:
    """Every verified credit counts: the dating is earned_time's own."""
    del row, window
    return True


FLUTE = earned_time.Earner(
    name="flute",
    label="Flute",
    gaming_minutes=30,
    shutdown_minutes=30,
    ledger=".local/share/flute_guard/ledger.json",
    match=_any_credit,
    penalty_from=_DAY,
)


@pytest.fixture
def key(tmp_path: Path) -> Iterator[Path]:
    """Yield a throwaway signing key's file."""
    with signing_key(tmp_path) as path:
        yield path


@pytest.fixture
def maturity() -> Mock:
    """Return the real ``maturity``, counted."""
    return Mock(wraps=earned_time.maturity)


def _paid(day: date) -> Path:
    """``flute`` paid out once, at noon on ``day``."""
    noon = datetime.combine(day, time(12)).astimezone()
    return write_ledger(FLUTE, [credit(FLUTE, noon)])


def test_two_weeks_of_days_are_one_pass(key: Path, maturity: Mock) -> None:
    """The status page's question: many days, one check of the signatures."""
    ledger = _paid(_DAY)
    days = [_DAY + n * _ONE for n in range(-1, 14)]
    found = [first_credit(maturity, FLUTE, ledger, key, day) for day in days]
    assert found == [None] + [_DAY] * 14
    assert maturity.call_count == 1


def test_a_changed_ledger_is_checked_again(key: Path, maturity: Mock) -> None:
    """A row of the same length on another day: never the old answer."""
    ledger = _paid(_DAY)
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) == _DAY
    _paid(_DAY - _ONE)
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) == _DAY - _ONE
    assert maturity.call_count == 2


def test_a_changed_key_is_checked_again(key: Path, maturity: Mock) -> None:
    """Under another key the same rows are forged, so no credit is left."""
    ledger = _paid(_DAY)
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) == _DAY
    key.write_bytes(b"another key")
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) is None


def test_a_gate_with_no_ledger_is_asked_each_time(key: Path, maturity: Mock) -> None:
    """No ledger yet: no credit, and the first one counts at once."""
    ledger = _earned.ledger_file(FLUTE)
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) is None
    _paid(_DAY)
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) == _DAY


def test_an_unreadable_key_warns_and_is_not_kept(
    key: Path, maturity: Mock, caplog: pytest.LogCaptureFixture
) -> None:
    """A missing key fails closed, says so, and clears once it is back."""
    ledger = _paid(_DAY)
    content = key.read_bytes()
    key.unlink()
    with caplog.at_level(logging.WARNING):
        assert first_credit(maturity, FLUTE, ledger, key, _DAY) is None
    assert "is not kept" in caplog.text
    key.write_bytes(content)
    assert first_credit(maturity, FLUTE, ledger, key, _DAY) == _DAY


def test_a_broken_ledger_warns_on_every_call(
    key: Path, maturity: Mock, caplog: pytest.LogCaptureFixture
) -> None:
    """Bad JSON is not an answer, so it is never kept as one."""
    ledger = _paid(_DAY)
    ledger.write_text("{", encoding="utf-8")
    with caplog.at_level(logging.WARNING):
        for _ in range(2):
            assert first_credit(maturity, FLUTE, ledger, key, _DAY) is None
    assert caplog.text.count("not valid JSON") == 2
