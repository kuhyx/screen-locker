// The active-workout body: a reserved break strip over the exercise column.
//
// See workout_screen_session.dart for why this is a `part`.
part of 'workout_screen.dart';

/// Exercise column for [WorkoutScreen] under a reserved rest strip.
///
/// The strip is always laid out, so a rest starting moves nothing. Tiles are
/// never scaled down: what does not fit scrolls.
///
/// A widget rather than a method so the state class stays under the
/// file-length cap. It holds no state of its own — every value and callback is
/// passed in, and the `setState` that drives them stays in the state class.
class _WorkoutBody extends StatelessWidget {
  const _WorkoutBody({
    required this.exercises,
    required this.exerciseStates,
    required this.tapped,
    required this.doneReps,
    required this.warmupTapped,
    required this.inBreak,
    required this.breakRemaining,
    required this.finished,
    required this.syncNotSetUp,
    required this.allSetsCompleted,
    required this.onSkipBreak,
    required this.onReset,
    required this.onFinish,
    required this.onTapCircle,
    required this.onLongPressCircle,
    required this.onTapWarmup,
    required this.onSettingsChanged,
    required this.onDeload,
    required this.onTargetChange,
    this.gapDeloads = const {},
  });

  /// Gap deloads no session has followed yet, by exercise name.
  final Map<String, ProgressionEvent> gapDeloads;

  /// The exercises in this session, in display order.
  final List<Exercise> exercises;

  /// Progression state per exercise name; a missing entry (not loaded yet)
  /// falls back to [ExerciseState.initial] for this session's targets.
  final Map<String, ExerciseState> exerciseStates;

  /// Per-exercise, per-set completion flags.
  final List<List<bool>> tapped;

  /// Per-exercise, per-set completed rep counts.
  final List<List<int>> doneReps;

  /// Per-exercise warmup completion flags.
  final List<bool> warmupTapped;

  /// Whether a rest period is running; shows the banner when true.
  final bool inBreak;

  /// Seconds left in the current rest period.
  final int breakRemaining;

  /// Whether the workout is over; hides Reset and Finish.
  final bool finished;

  /// Whether to show the "sync not set up" strip above the rest strip.
  final bool syncNotSetUp;

  /// Whether every set is recorded; enables Finish.
  final bool allSetsCompleted;

  /// Invoked when the user skips the rest period.
  final VoidCallback onSkipBreak;

  /// Invoked when the user taps Reset.
  final VoidCallback onReset;

  /// Invoked when the user taps Finish.
  final VoidCallback onFinish;

  /// Invoked with (exerciseIndex, setIndex) when a set circle is tapped.
  final void Function(int exIdx, int setIdx) onTapCircle;

  /// Invoked with (exerciseIndex, setIndex) when a set circle is long-pressed.
  final void Function(int exIdx, int setIdx) onLongPressCircle;

  /// Invoked with the exercise index when its warmup is tapped.
  final void Function(int exIdx) onTapWarmup;

  /// Invoked with the edited state after every settings-sheet change.
  final ValueChanged<ExerciseState> onSettingsChanged;

  /// Invoked with the exercise index on a confirmed "Deload now"; resolves to
  /// the exercise's new state, or null when nothing changed.
  final Future<ExerciseState?> Function(int exIdx) onDeload;

  /// Lowers exercise `exIdx`'s target from its settings sheet.
  final Future<ExerciseState?> Function(
    int exIdx,
    double weight,
    int reps,
    TargetEditSession session,
  )
  onTargetChange;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (syncNotSetUp) const SyncSetupBanner(),
        BreakBanner(
          active: inBreak,
          breakRemaining: breakRemaining,
          onSkip: onSkipBreak,
          finished: finished,
          canFinish: allSetsCompleted,
          onReset: onReset,
          onFinish: onFinish,
        ),
        Expanded(
          // Never scaled down: a wide window takes two columns, and what
          // still does not fit scrolls.
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: constraints.maxWidth < twoColumnWidth
                  ? _column(0, exercises.length)
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _column(0, _half)),
                        const SizedBox(width: 8),
                        Expanded(child: _column(_half, exercises.length)),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  /// From this width on the tiles stand in two columns.
  static const double twoColumnWidth = 720;

  int get _half => (exercises.length + 1) ~/ 2;

  Widget _column(int from, int to) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = from; i < to; i++) ...[
        if (i > from) const SizedBox(height: 8),
        _tile(i),
      ],
    ],
  );

  Widget _tile(int i) {
    final ex = exercises[i];
    return ExerciseTile(
      exercise: ex,
      state: exerciseStates[ex.name] ?? ExerciseState.initial(ex),
      tapped: tapped[i],
      doneReps: doneReps[i],
      warmupTapped: warmupTapped[i],
      onTapCircle: (s) => onTapCircle(i, s),
      onLongPressCircle: (s) => onLongPressCircle(i, s),
      onTapWarmup: () => onTapWarmup(i),
      onSettingsChanged: onSettingsChanged,
      onDeload: () => onDeload(i),
      onTargetChange: (w, r, session) => onTargetChange(i, w, r, session),
      deloadedFrom: switch (gapDeloads[ex.name]) {
        null => null,
        final e => ProgressionTarget(e.fromWeight, e.fromReps),
      },
    );
  }
}
