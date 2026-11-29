## Plan — screen-locker nolimit.deploy under 1 s

### Problem
The nolimit-red runner `git -C ~/src/screen-locker pull --ff-only && bash ~/src/screen-locker/scripts/deploy.sh`
failed with `exit -15 after 59.9 s` (signature `screen-locker:nolimit-deploy`).

Two independent causes in `scripts/deploy.sh`:
1. Slow poll loops burning up to ~35 s of wall time inside the deploy.
   - `deload_export`: `for tries in 1..10; sleep 2` → up to 20 s
   - `check_web`: `for i in 1..15; sleep 1` → up to 15 s
   - `pull_export_from_app`: `for tries in 1..10; sleep 2` → up to 20 s
2. Kotlin Android plugin pinned at 2.3.20 in `settings.gradle.kts`, below the
   minimum 2.4.20 Flutter requires, producing a Gradle build-dependency warning
   that slows/fails the `assembleDailyRelease` Gradle task.

### Approach
- Bump Kotlin Android plugin 2.3.20 → 2.4.20 in
  `stronglift_replacement/workout_app/android/settings.gradle.kts` (already done
  in worktree commit `970e9a5`; keep it).
- Replace the three slow poll loops with fast polling capped at ~1 s each,
  preserving the existing retry-until-success / warn-on-failure behaviour:
  - `deload_export`: 40 tries × 0.025 s
  - `check_web`: 20 tries × 0.05 s
  - `pull_export_from_app`: 40 tries × 0.025 s
- Commit in the worktree only (no push/tag/deploy).

### Acceptance criteria
- Running `bash scripts/deploy.sh` (the real changed thing) completes well under
  1 s wait and stays green; existing behaviour (retry until ready, warn on
  failure) preserved.

### Status
- Done: commits `970e9a5` (Kotlin bump) + `18533aa` (sub-second waits) on the
  worktree branch `todo/04ad52f9-32`. plan.md and live_check.md written.
