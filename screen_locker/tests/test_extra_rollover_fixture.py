"""Cross-language fixture test for the extra-workout rule.

The phone mirrors ``_weekly_check.roll_extras`` in
``lib/services/extra_rollover.dart``; its twin of this file is
``test/services/extra_rollover_test.dart``. Both read
``fixtures/extra_rollover.json``, so the two sides cannot drift unnoticed.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from screen_locker._log_mixin import write_signed_entry
from screen_locker._session_sync import ingest_session_records
from screen_locker._weekly_check import count_day_credits, load_credited_log

FIXTURE = Path(__file__).parent / "fixtures" / "extra_rollover.json"


def _write(payload: dict[str, Any], log_file: Path) -> None:
    """File one synced payload the way the live ingest does."""
    if "kind" not in payload:
        ingest_session_records(log_file, [(payload["start_time"], payload)])
        return
    data = {k: v for k, v in payload.items() if k not in {"kind", "date"}}
    data["type"] = payload["kind"]
    if "start_time" in payload:
        data["workout_id"] = f"manual:{payload['date']}T{payload['start_time']}"
    write_signed_entry(log_file, payload["date"], data)


def test_the_locker_matches_the_shared_fixture(tmp_path: Path) -> None:
    fixture: dict[str, Any] = json.loads(FIXTURE.read_text(encoding="utf-8"))
    log_file = tmp_path / "log.json"
    for payload in fixture["payloads"]:
        _write(payload, log_file)

    credited = load_credited_log(log_file)
    counted = sorted(d for d, e in credited.items() if count_day_credits(d, e))
    assert counted == fixture["counted_days"]

    landed = {e["workout_id"]: day for day, es in credited.items() for e in es}
    for move in fixture["moved"]:
        assert landed[f"manual:{move['date']}T{move['start_time']}"] == move["to"]
