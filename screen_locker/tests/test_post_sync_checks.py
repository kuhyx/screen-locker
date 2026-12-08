"""Tests for the post-sync runner: one failing check must not hide another."""

from __future__ import annotations

from unittest.mock import MagicMock, patch

from scripts import post_sync_checks


def _run(*codes: object) -> tuple[int, list[MagicMock]]:
    checks = []
    for code in codes:
        mock = (
            MagicMock(side_effect=code)
            if isinstance(code, Exception)
            else MagicMock(return_value=code)
        )
        checks.append(mock)
    names = tuple((f"check{i}", c) for i, c in enumerate(checks))
    with patch.object(post_sync_checks, "CHECKS", names):
        return post_sync_checks.main(["--quiet"]), checks


def test_all_pass() -> None:
    code, checks = _run(0, 0)
    assert code == 0
    for check in checks:
        check.assert_called_once_with(["--quiet"])


def test_first_failure_still_runs_the_rest() -> None:
    code, checks = _run(1, 0)
    assert code == 1
    checks[1].assert_called_once()


def test_crashing_check_counts_as_failure_and_does_not_stop_others() -> None:
    code, checks = _run(RuntimeError("boom"), 0)
    assert code == 1
    checks[1].assert_called_once()


def test_both_real_checks_are_wired() -> None:
    names = [name for name, _ in post_sync_checks.CHECKS]
    assert names == ["enforcement armed", "run inbox"]
