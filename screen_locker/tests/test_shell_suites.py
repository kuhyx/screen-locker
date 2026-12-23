"""Run the shell tests of adjust_shutdown_schedule.sh under pytest.

The files in tests/shell were run by no gate and by no CI job, so a change to
the script could break them unseen. Each file is one test here: it must exit
0, and its last line must count at least one check and no failure.
"""

from __future__ import annotations

from pathlib import Path
import re
import subprocess

import pytest

SHELL_DIR = Path(__file__).resolve().parent / "shell"
SUITES = sorted(SHELL_DIR.glob("test_*.sh"))
SUMMARY = re.compile(r"^passed: (\d+), failed: (\d+)$")
# conftest replaces subprocess.run process-wide for every test; this module
# needs the real one, captured at import time before any fixture runs.
_real_run = subprocess.run


def test_the_shell_suites_are_found() -> None:
    """A moved folder must not turn the tests below into zero tests."""
    names = [suite.name for suite in SUITES]
    assert "test_adjust_shutdown_schedule.sh" in names
    assert "test_adjust_shutdown_schedule_write.sh" in names


@pytest.mark.parametrize("suite", SUITES, ids=lambda suite: suite.name)
def test_shell_suite_passes(suite: Path) -> None:
    """The suite exits 0 and its summary line reports no failed check."""
    done = _real_run(
        ["bash", str(suite)],
        check=False,
        capture_output=True,
        text=True,
        timeout=120,
    )
    report = done.stdout + done.stderr
    assert done.returncode == 0, report
    summary = SUMMARY.match(done.stdout.strip().splitlines()[-1])
    assert summary is not None, report
    assert int(summary.group(1)) > 0, report
    assert int(summary.group(2)) == 0, report
