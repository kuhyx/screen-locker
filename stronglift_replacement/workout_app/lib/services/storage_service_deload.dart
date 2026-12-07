// Manual deload and the progression_events audit trail it writes.
//
// Its own part because it owns its own table: exercises.dart edits a row in
// place, this one changes the target AND records why, atomically. See
// storage_service_backup.dart for why these are `part` extensions.
part of 'storage_service.dart';

/// Manual deload and the `progression_events` log.
extension StorageServiceDeload on StorageService {
  /// Steps [name]'s target down once, exactly as a fail streak would.
  ///
  /// The step is [targetAfterFailure], so a manual deload lands where the
  /// automatic one would have, in whatever mode the exercise is in. Streaks
  /// are cleared like every other hand edit: the old ones counted workouts at
  /// a target that no longer exists.
  ///
  /// The target change and its `progression_events` row are written in one
  /// transaction, so the log can never claim a deload that did not happen or
  /// miss one that did. Returns a null [ManualDeloadResult.state] -- with the
  /// reason -- when nothing changed.
  Future<ManualDeloadResult> manualDeload(
    String name, {
    required DeloadSource source,
  }) async {
    final state = await getExerciseState(name);
    if (state == null) {
      return _deloadRefused(
        'No saved state for "$name", so there is nothing to deload. '
        'Reopen the app to re-seed the exercise defaults.',
      );
    }

    final t = targetAfterFailure(state);
    final from = '${_deloadKg(state.weight)} kg × ${state.reps}';
    if (t.weight == state.weight && t.reps == state.reps) {
      // weight mode at 0 kg, reps mode at 1 rep, double progression at the
      // low rep count with no weight left: the rule has nowhere lower to go.
      return _deloadRefused(
        '$name is already at $from, the lowest target its '
        '${state.mode.storageKey} progression can step down to. '
        'Nothing was changed.',
      );
    }

    // One stamp for manual and gap deloads: the gap deload skips an
    // exercise deloaded since its last session.
    final at = DateTime.now();
    final changed = await _db.transaction((txn) async {
      final rows = await txn.update(
        'exercise_state',
        {
          'weight': t.weight,
          'reps': t.reps,
          'success_streak': 0,
          'fail_streak': 0,
          'last_deloaded_at': at.toIso8601String(),
          'updated_at': _nowMs(),
        },
        where: 'name = ?',
        whereArgs: [name],
      );
      // Only log what actually landed: a row deleted since the read above
      // must not leave an event describing a deload nobody received.
      if (rows != 1) return false;
      await txn.insert('progression_events', {
        'at': at.toIso8601String(),
        'exercise': name,
        'kind': kManualDeloadKind,
        'source': source.storageKey,
        'from_weight': state.weight,
        'from_reps': state.reps,
        'to_weight': t.weight,
        'to_reps': t.reps,
      });
      return true;
    });
    if (!changed) {
      return _deloadRefused(
        '$name disappeared from exercise_state while deloading; '
        'nothing was changed or logged.',
      );
    }

    unawaited(_backupNow());
    final reason = '$name: $from → ${_deloadKg(t.weight)} kg × ${t.reps}';
    log('StorageService: manual deload (${source.storageKey}) $reason');
    return ManualDeloadResult(
      state: state.copyWith(
        weight: t.weight,
        reps: t.reps,
        successStreak: 0,
        failStreak: 0,
        lastDeloadedAt: at,
      ),
      reason: reason,
    );
  }

  /// Sets [name]'s target to [weight] x [reps] by hand, lowering only.
  ///
  /// Both are clamped to `[0 kg / 1 rep, session start]`, so a stepper can
  /// walk back up to the value the sheet opened with but never past it. Like
  /// [manualDeload] it clears the streaks and stamps `last_deloaded_at`.
  ///
  /// One [session] logs one `progression_events` row: the first call inserts
  /// it (from = the session's start), later calls update its `to_*`, and a
  /// call that lands back on the start deletes it. State and row change in
  /// one transaction.
  Future<ManualDeloadResult> manualDeloadTo(
    String name, {
    required double weight,
    required int reps,
    required DeloadSource source,
    required TargetEditSession session,
  }) async {
    final state = await getExerciseState(name);
    if (state == null) {
      return _deloadRefused(
        'No saved state for "$name", so its target cannot be lowered. '
        'Reopen the app to re-seed the exercise defaults.',
      );
    }
    final toWeight = weight.clamp(0.0, session.fromWeight);
    final toReps = reps.clamp(1, session.fromReps);
    final at = DateTime.now();
    final back = toWeight == session.fromWeight && toReps == session.fromReps;
    final changed = await _db.transaction((txn) async {
      final rows = await txn.update(
        'exercise_state',
        {
          'weight': toWeight,
          'reps': toReps,
          'success_streak': 0,
          'fail_streak': 0,
          'last_deloaded_at': at.toIso8601String(),
          'updated_at': _nowMs(),
        },
        where: 'name = ?',
        whereArgs: [name],
      );
      if (rows != 1) return false;
      final id = session.eventId;
      if (back) {
        if (id != null) {
          await txn.delete(
            'progression_events',
            where: 'id = ?',
            whereArgs: [id],
          );
          session.eventId = null;
        }
      } else if (id == null) {
        session.eventId = await txn.insert('progression_events', {
          'at': at.toIso8601String(),
          'exercise': name,
          'kind': kManualDeloadKind,
          'source': source.storageKey,
          'from_weight': session.fromWeight,
          'from_reps': session.fromReps,
          'to_weight': toWeight,
          'to_reps': toReps,
        });
      } else {
        await txn.update(
          'progression_events',
          {'to_weight': toWeight, 'to_reps': toReps},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
      return true;
    });
    if (!changed) {
      return _deloadRefused(
        '$name disappeared from exercise_state while lowering its target; '
        'nothing was changed or logged.',
      );
    }
    unawaited(_backupNow());
    final reason =
        '$name: ${_deloadKg(session.fromWeight)} kg × ${session.fromReps} → '
        '${_deloadKg(toWeight)} kg × $toReps';
    log('StorageService: manual target (${source.storageKey}) $reason');
    return ManualDeloadResult(
      state: state.copyWith(
        weight: toWeight,
        reps: toReps,
        successStreak: 0,
        failStreak: 0,
        lastDeloadedAt: at,
      ),
      reason: reason,
    );
  }

  /// Every logged target change, newest first; only [exercise]'s if given.
  ///
  /// A row whose `at` does not parse is skipped with a warning rather than
  /// failing the whole list: one corrupt row should not hide the others.
  Future<List<ProgressionEvent>> getProgressionEvents({
    String? exercise,
  }) async {
    final rows = await _db.query(
      'progression_events',
      where: exercise == null ? null : 'exercise = ?',
      whereArgs: exercise == null ? null : [exercise],
      // `id` breaks ties between events logged within the same microsecond.
      orderBy: 'at DESC, id DESC',
    );
    final events = <ProgressionEvent>[];
    for (final r in rows) {
      final at = DateTime.tryParse(r['at']! as String);
      if (at == null) {
        log(
          'StorageService: progression_events row ${r['id']} has an '
          'unparseable timestamp "${r['at']}" — leaving it out of the list. '
          'Some writer stored a non-ISO-8601 value.',
          level: 900,
        );
        continue;
      }
      events.add(
        ProgressionEvent(
          at: at,
          exercise: r['exercise']! as String,
          kind: r['kind']! as String,
          source: r['source']! as String,
          fromWeight: (r['from_weight']! as num).toDouble(),
          fromReps: r['from_reps']! as int,
          toWeight: (r['to_weight']! as num).toDouble(),
          toReps: r['to_reps']! as int,
        ),
      );
    }
    return events;
  }

  /// Logs [reason] as a warning and wraps it in a not-applied result.
  ManualDeloadResult _deloadRefused(String reason) {
    log('StorageService: manual deload refused — $reason', level: 900);
    return ManualDeloadResult(state: null, reason: reason);
  }
}

/// `100` for 100.0, `97.5` for 97.5 -- the same rendering as the progression
/// previews (`describeTargetChange`), whose helper is private to its library.
String _deloadKg(double w) =>
    w == w.roundToDouble() ? w.toInt().toString() : w.toString();
