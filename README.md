# `screen-locker` locks the screen until you log a workout

`screen-locker` builds its lock screen with `Tkinter` and `systemd`.
It tracks each workout and shares the sick days of the fleet.
It also shares its state with `wake-alarm`.
It sets a pace for your workouts.
It locks the screen until you log one.
A checked workout from `RunnerUp` or `StrongLifts` lifts the lock.
A workout that you log by hand lifts it too.
A cap holds those logs back.

## A sick day lifts the locks

The [`sickdays`](https://github.com/kuhyx/utils/tree/main/sickdays) pool of the fleet holds each sick day as a date.
The pool keeps no cap, count down, or debt for a sick day.
You need not say why you feel sick.

You tap the **I'm sick** button on the lock screen to mark the day.
You can mark the day in one tap.
Then it lifts the lock.
The button shows on three screens: try again, no phone, and the `Tue-Thu` prompt.
The `sickdays add` command and the phone do the same thing.

A sick day stands the workout lock down.
A sick day also drops the work-day fine of `wake-alarm`.
On a sick day, the PC sets its shut-down time to 20:00.
It adds the game pay of each credit that day to that time.
A cap holds that shut-down time to 23:00 at most (`earned_time.sick_shutdown_from`).
You may mark a sick day past the hour when that day starts fresh.
Then the next live pass lifts the shut-down time to that floor (`_sick_floor`).
Each later credit that day lifts the time once more.

A run can earn a credit past the shut-down time of this night.
It still adds its hours to that time, as all credits do.
A run that ends at 19:58 still moves the time from 18:00 to 20:00 (`+2h`).
Each night gate that you have not paid holds the PC until 23:00 instead.
`install.sh` moves the old `sick_history.json` dates to the pool once.
The `scripts/migrate_sick_history.py` script does that move.

A sick day can keep some locks on, with `sickdays add --keep workout`.
A kept workout lock works the same as on a plain day.
It still locks, and it still checks the goal.
It still sets the fine for a slow day on that date.
The sick day keeps the 20:00 floor of the shut-down time.
The day sets that floor, and no lock does.
The one-tap button keeps no lock on.

A missed alarm brings a fine with two dates.
One date marks the ring day, and one marks the fine day.
The sick day drops the fine on the ring day when `alarm` is off.
The sick day drops the fine on the fine day when `workout` is off.
The code runs all of these rules through `_sick.stands_down_workout`.

## Each bonus moves the shut-down time back

Since 2026-10-01, each day takes **19:00** as its first shut-down time.
Days before that date took 20:00 for that time.
The `base_minutes()` code in `screen_locker/_shutdown_base.py` sets this base time.
Each bonus then moves the time back, up to 23:00 at most.

- The first workout that counts adds `2h`.
- Each next workout adds `1h`.
- A `LeetCode` task that the site takes that day adds a flat `1h`.
  The tool reads it from the ledger of `leetcode-guard`, once per day.
- A read in a paper book adds a flat `1h`, once per day.
  The read needs 20+ pages and 20+ minutes.
  The tool reads it from the ledger of [book-guard](https://github.com/kuhyx/book-guard).
  It keys the read on the time when the read ends.

The tool builds the config from those logs fresh on each new day.
So the config needs no notes that last through a boot.

The tool gives a `RunnerUp` run its credit from the `TCX` file.
It finds that file in the `WebDAV` drop folder on this PC.
`RunnerUp` sends its files to `~/data/cloud/RunnerUp/`.
The tool also checks `processed/` once `endurain-import` has moved the file there.
If `adb` can see a phone, the tool also checks `/sdcard/Documents/RunnerUp/`.
It stops that check once `RunnerUp` is off the phone.
The `workout-sync.timer` scans both spots each 15 minutes.
So a run that ends past 20:00 still moves the hour back.
The phone needs no plug for that.
The check script of `digital-wellbeing` runs the shut-down check each minute.
Once the new hour lies past "now", the check lifts the night lock.
It does that on its own.

ONE rule gives runs and walks their credit.
The `TCX` sport of a file does not change that rule.
The `_Walking` end of the file name does not change it.
The rule takes the files of both `RunnerUp` and the workout app.
The rule sums the runs and walks of each day.
The runs and walks of a day earn it once they sum to `3.5 km`.
That length gets `5%` of play for `GPS` drift.
A day also earns it once their *moving* time hits the shared time bar.
That bar takes `30 min` and drops a bit of play that you can't see.
The tool cuts the track into spans of `10 s` or more.
It sums both counts on those spans.
It weighs each span by its mean speed.
A span past `25 km/h` counts no time and no length.
A ride or a `GPS` jump makes such a speed.
A span needs `0.5 m/s` or more to count as *moving* time.
A gap in the `GPS` feed can last more than `30 s`.
A span with such a gap needs `1 m/s`.
So a pause earns nothing, but a run through a gap keeps its time.
A file with no track points earns nothing.
The tool skips the lap sums.
The tool gives each day one workout credit, as for all workouts.
The tool tags that credit with `runnerup_verified:<date>`.
The log shows the `activity` field, but no rule reads it.
`screen_locker/_walk_tcx.py` holds this code.

Only one PC reads the files of the phone.
That PC sends each credit to `Firebase`.
Each other PC takes the credit in its next sync.
It checks the length and the time once more.
It signs the entry with its own key.
A run of a past day adds no time to this night.
`screen_locker/_run_sync.py` holds this code.

## Each PC takes the same stop time

You can earn time at one PC and then use a second one.
The `tutor` task and the `CS2` task keep their logs on one PC only.
So each PC sends what it knows of the day to `Firebase`.
It locks the data first, so the server can not read it.
Each other PC takes the data in its next sync.
Then the PC picks the best count for each task.
The tool never adds two counts up.
A task can also cut time, but only after it paid once.
So each PC also sends the first day on which a task paid.
The PC signs its copy of the data with its own key.
The tool drops a copy that a user changed by hand.
The PC keeps the last data when it has no network.
`screen_locker/_gate_share.py` and `screen_locker/_gate_facts.py` hold this code.

## The PC drops `RunnerUp` in time

The workout app can log a run too.
The source field of its `TCX` files holds `kuhy workout_app`.
The PC first gives such a run its credit on some day.
A week past that day, `runnerup-retire.timer` starts its work.
That job takes one turn each day.
The job keeps its tries up until you plug in the phone.
It checks first that the `.workout_app_import.json` file of the app fits `processed/`.
Then it backs up the `/sdcard/Documents/RunnerUp` folder to a new folder.
It puts the backup in `~/data/cloud/RunnerUp/runnerup_phone_backup_<date>/`.
Then it wipes `org.runnerup.free` from the phone.
With no run from the app, it wipes nothing.
The `--status` and `--dry-run` flags of `python3 -m screen_locker.runnerup_retire` change nothing.

## The tool sends each crash to a shared spot

`gatelock.error_report` sends each error to the shared `app-errors` pool.
That pool gets each error that no code caught.
It gets each error in a thread or in a `Tk callback` too.
It also gets each freeze of the lock window that lasts more than `1 s`.
`screen_locker/_errors.py` sets this up.
The CLI puts it in place for each mode.
The `app-errors` job of the PC turns each error into a task.
The `todoImplementer` board shows that task.
The `DOCS-app-errors.md` file in `kuhyx/utils` tells more.
The screen shows nothing.

## An MCP server lets Claude Code read the state

`screen-locker` runs a **read-only** `MCP` server, `screen_locker._mcp`.
Claude Code and its child agents use it through tools with types.
They read the state of your workouts and of each lock choice.
They skip the `screen-locker-status` CLI and the `Tk` window.

- These **read-only** tools read the state:
  - `get_status` gives the full state at a glance.
  - `get_summary` gives a one-line `i3blocks` text and a state word.
    That word reads `ok`, `warn`, or `lock`.
  - `explain_lock` tells why the screen has a lock right now, or not.
  - `get_flags` gives each yes-or-no test for the lock choice of this day.
- The server has **no** tools that write or act, by design.
  No tool here logs a workout or edits the state.
  The tool logs a workout just from checked `RunnerUp` `TCX` data.
  It never logs one on the word of the one who asks.
  No tool shows the sync key or a `HMAC` key.

You add the optional `mcp SDK` with `pip install -e '.[mcp]'`.
The `CLI` and `systemd` use the `system-python` path, and that path lacks it.
You set up the own `venv` that Claude Code starts once, with this script.

```bash
./scripts/setup_mcp.sh
```

The checked-in [`.mcp.json`](./.mcp.json) file adds the server to this repo.
You start Claude Code in this repo once more.
Then you grant the prompt for the `MCP` server of this repo.
That step lets the server load.
You check the steps with the `claude mcp list` command.
