// Stepper-lowered targets from an exercise's settings sheet mid-workout.
//
// A `part` of the workout screen, like workout_screen_breaks.dart, whose
// "Deload now" path shares `_retarget` and `_pushProgression` with this.
part of 'workout_screen.dart';

extension _WorkoutScreenTarget on _WorkoutScreenState {
  /// Lowers exercise [exIdx]'s target to [weight] x [reps] from a stepper tap
  /// in its settings sheet, exactly as "Deload now" re-targets it.
  ///
  /// Every tap persists and re-targets at once; [session] keeps them to one
  /// `progression_events` row. The sync push waits for ~1 s of quiet so a
  /// burst of taps is one push of the final target.
  Future<ExerciseState?> _setTargetExercise(
    int exIdx,
    double weight,
    int reps,
    TargetEditSession session,
  ) async {
    final from = _exercises[exIdx];
    if (_finished) {
      return _deloadRefused(
        'The workout is already finished, so the target was not changed.',
      );
    }
    final ManualDeloadResult result;
    try {
      result = await StorageService.instance.manualDeloadTo(
        from.name,
        weight: weight,
        reps: reps,
        source: DeloadSource.workout,
        session: session,
      );
    } on Object catch (e, st) {
      log(
        'WorkoutScreen: lowering the target of ${from.name} failed: $e',
        level: 1000,
        stackTrace: st,
      );
      return _deloadRefused('The target could not be saved: $e');
    }
    final next = result.state;
    if (next == null) return _deloadRefused(result.reason);
    SandboxLog.event('manual target', {
      'exercise': from.name,
      'toWeight': next.weight,
      'toReps': next.reps,
    });
    _progressionPushTimer?.cancel();
    _progressionPushTimer = Timer(const Duration(seconds: 1), _pushProgression);
    if (!mounted) return next;
    _retarget(exIdx, next);
    return next;
  }

  /// Pushes the stored progression to the server; a failure is logged.
  void _pushProgression() => unawaited(
    ProgressionSyncService().pushProgression().then((r) {
      if (!r.changed) log('Progression not synced: ${r.reason}', level: 1000);
    }),
  );

  /// Moves exercise [exIdx] of this session to [next]'s weight and reps.
  void _retarget(int exIdx, ExerciseState next) {
    final from = _exercises[exIdx];
    _applyBreakState(() {
      _exercises[exIdx] = from.copyWith(weight: next.weight, reps: next.reps);
      // Keep what the sheet edited since: only the target comes from `next`.
      final current = _exerciseStates[from.name];
      _exerciseStates[from.name] = current == null
          ? next
          : current.copyWith(
              weight: next.weight,
              reps: next.reps,
              successStreak: next.successStreak,
              failStreak: next.failStreak,
              lastDeloadedAt: next.lastDeloadedAt,
            );
      for (var s = 0; s < _tapped[exIdx].length; s++) {
        if (!_tapped[exIdx][s]) _doneReps[exIdx][s] = next.reps;
      }
      // A lower target can turn the set this rest belongs to into a success.
      _recomputeBreakIfNeeded(exIdx, _breakForSetIdx);
    });
    // Also pushes the notification snapshot, which reads `_exercises`.
    unawaited(_saveActiveSession(toFirebase: true));
  }
}
