// The Settings screen's side of a manual deload.
//
// A `part` so the extension keeps reaching the debounce timers and `context`;
// the one `setState` it needs goes through `_showDeloaded`.
part of 'settings_screen.dart';

/// Manual deload from the exercise settings sheet opened on this screen.
extension _SettingsScreenDeload on _SettingsScreenState {
  /// Runs a manual deload of [name] and shows the new target.
  ///
  /// Cancels that exercise's pending weight/reps debounce first: a stepper
  /// write queued 600 ms earlier would otherwise land after the deload and
  /// quietly undo it.
  Future<ExerciseState?> _deload(String name) async {
    _weightTimers.remove(name)?.cancel();
    _repsTimers.remove(name)?.cancel();
    final result = await StorageService.instance.manualDeload(
      name,
      source: DeloadSource.settings,
    );
    if (!mounted) return null;
    final next = result.state;
    if (next == null) {
      // Was the refusal reason as a sentence; it goes to the log instead.
      log('Settings: deload of $name refused: ${result.reason}', level: 900);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Icon(
            Icons.block,
            color: Theme.of(context).colorScheme.error,
            semanticLabel: 'Deload failed',
          ),
        ),
      );
      return null;
    }
    SandboxLog.event('manual deload', {
      'exercise': name,
      'source': DeloadSource.settings.storageKey,
      'weight': next.weight,
      'reps': next.reps,
    });
    _showDeloaded(next);
    return next;
  }

  /// Lowers [name]'s stored target from a stepper tap in its sheet and shows
  /// it. Persists the target only: no running workout is touched, and the
  /// sync push happens once when the sheet closes.
  Future<ExerciseState?> _setTarget(
    String name,
    double weight,
    int reps,
    TargetEditSession session,
  ) async {
    _weightTimers.remove(name)?.cancel();
    _repsTimers.remove(name)?.cancel();
    final result = await StorageService.instance.manualDeloadTo(
      name,
      weight: weight,
      reps: reps,
      source: DeloadSource.settings,
      session: session,
    );
    if (!mounted) return null;
    final next = result.state;
    if (next == null) {
      log('Settings: lowering $name refused: ${result.reason}', level: 900);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Icon(
            Icons.block,
            color: Theme.of(context).colorScheme.error,
            semanticLabel: 'Target change failed',
          ),
        ),
      );
      return null;
    }
    SandboxLog.event('manual target', {
      'exercise': name,
      'source': DeloadSource.settings.storageKey,
      'weight': next.weight,
      'reps': next.reps,
    });
    _showDeloaded(
      (_states[name] ?? next).copyWith(weight: next.weight, reps: next.reps),
    );
    return next;
  }
}
