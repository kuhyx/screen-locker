# This list shows who needs this app

You check this list before you switch the PC from Python to Dart.
The scan on 2027-01-01 read three folders: `~/src`, `~/.config` and `/usr/local`.

## These users run a Python command of this app

| User | What it runs |
| --- | --- |
| `digital-wellbeing/daily-limits` (`_rest_day.py`) | `/usr/bin/python3 -m screen_locker.screen_lock --declare-rest-day DAY` |
| `testsAndMisc/python_pkg/morning_routine` (`_orchestrator.py`, `morning-routine.service`) | `python3 -m screen_locker.screen_lock --production` |
| `~/.claude/scripts/workout-autoscan.sh` | `/usr/bin/python3 -m screen_locker.screen_lock --status` |
| `~/.config/i3/scripts/screen_locker_tray.py` | `.venv/bin/screen-locker-status --summary` |
| `diet-guard` in Python (`_activity_sources.py`) | `import screen_locker`, then `screen_locker._log_io` |
| `system-maintenance/home-tidy.toml` | `import screen_locker`, and `.venv/bin/python -V` |
| `digital-wellbeing/control-panel` (`_shutdown_hours.py`) | `screen_locker/adjust_shutdown_schedule.sh` |
| `.mcp.json` in this repo | `python -m screen_locker._mcp` |

## These users read a file or a page of this app

| User | What it reads |
| --- | --- |
| `diet-guard` in Dart (`workout_log.dart`) | `screen_locker/log.json` |
| `signal-bot` (`workout_command.py`) | `screen_locker/log.json` |
| `~/.claude/scripts/workout-autoscan.sh` | `screen_locker/workout_log.json`, an old name |
| `daily-limits` (`_paths.py`), `i3blocks/tutor.sh` | `~/.local/share/screen_locker/gate_facts.json` |
| `control-panel` (`screen-locker.json`) | `~/.local/share/screen_locker/decisions.jsonl` |
| `i3blocks/screen_locker.sh` | `127.0.0.1:8770/api/status` and `/api/health` |
| `daily-limits`, `cs2-stream-host`, `digital-wellbeing/lib` | `/etc/shutdown-schedule.conf` |
| The phone app `workout_app` | `POST /v1/workout` on port `8774` |

## These users name a `systemd` part of this app

| User | `systemd` parts |
| --- | --- |
| `~/.config/i3/config` | `workout-locker.service` |
| `control-panel` (`screen-locker.json`) | `workout-locker`, `workout-sync`, `early-bird-workout-check`, `screen-locker-web` |
| `testsAndMisc` (`services_browser.sh`, `check_and_enable_services.sh`) | `workout-locker.service`, and the path of `screen_lock.py` |
| `system-maintenance/home-tidy.toml` | `workout-locker`, `workout-sync`, `screen-locker-web` |

## This table gives the rules for the switch

| Rule | Why |
| --- | --- |
| Keep `log.json` in `screen_locker/` | three users read it there |
| Keep the unit names and both ports | the bar, the phone and the panel use them |
| Keep `adjust_shutdown_schedule.sh` where it is | the panel and the `sudo` rule name its path |
| Keep the Python package until each Python user has moved | `daily-limits` and the morning lock start it |
