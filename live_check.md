# Live check — screen-locker nolimit-git fix

- [x] C1: `bash -n scripts/deploy.sh` -> syntax OK, no parse errors.
- [x] C2: `retry 5 1 true` -> returns rc=0 immediately (no delay on success).
- [x] C3: `retry 5 1` on a command that fails twice then succeeds -> rc=0, succeeds on attempt 3 (transient self-heal).
- [x] C4: `retry 3 1` on a command that always fails -> returns git's real non-zero rc after ~0+1+2 s backoff.
- [x] C5: `retry 2 1 false || die "..."` -> `die` fires on permanent failure (exit code propagates; deploy does not silently continue).
- [x] C6: `git -C "$LIVE" pull --ff-only` path unchanged for the healthy case; only wrapped in `retry`.
- [ ] C7: needs phone — not applicable to this git/CLI fix (no APK/Pixel criterion).

A: git fetch/worktree self-heals via exponential backoff instead of failing with exit 1 after 0 s.
