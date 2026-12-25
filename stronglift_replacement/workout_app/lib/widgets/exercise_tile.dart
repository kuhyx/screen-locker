/// Card widget for a single exercise: header with the progression-mode chip,
/// one row of warmup + set circles, and the progress line.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/exercise.dart';
import 'package:workout_app/models/exercise_state.dart';
import 'package:workout_app/models/progression.dart';
import 'package:workout_app/ui/motion.dart';
import 'package:workout_app/widgets/exercise_settings_sheet.dart';
import 'package:workout_app/widgets/rep_circle.dart';

part 'exercise_tile_deload.dart';
part 'exercise_tile_rows.dart';

/// Card widget displaying warmup and working-set rep circles for one exercise.
///
/// Its height is the same in every state — warmup on or off, any mode, any
/// streak, done or not — so the workout column never rescales mid-workout.
/// A disabled warmup leaves its slot empty rather than closing it up.
class ExerciseTile extends StatelessWidget {
  /// Creates an [ExerciseTile].
  const ExerciseTile({
    required this.exercise,
    required this.state,
    required this.tapped,
    required this.doneReps,
    required this.warmupTapped,
    required this.onTapCircle,
    required this.onLongPressCircle,
    required this.onTapWarmup,
    required this.onSettingsChanged,
    required this.onDeload,
    required this.onTargetChange,
    super.key,
    this.deloadedFrom,
  });

  /// The target a gap deload cut this exercise from, until the next
  /// session: shown struck through beside the new one, with a down arrow.
  final ProgressionTarget? deloadedFrom;

  /// The exercise definition to display (this session's targets).
  final Exercise exercise;

  /// Progression state: mode, streaks, thresholds, warmup toggle.
  final ExerciseState state;

  /// Per-set tap state; true when a set circle has been tapped.
  final List<bool> tapped;

  /// Per-set rep count; may be less than target after repeated taps.
  final List<int> doneReps;

  /// Whether the warmup circle has been tapped.
  final bool warmupTapped;

  /// Called when a working-set circle is tapped.
  final void Function(int setIdx) onTapCircle;

  /// Called when a working-set circle is long-pressed (resets to neutral).
  final void Function(int setIdx) onLongPressCircle;

  /// Called when the warmup circle is tapped.
  final VoidCallback onTapWarmup;

  /// Called with the edited state after every change in the settings sheet.
  final ValueChanged<ExerciseState> onSettingsChanged;

  /// Called when the user confirms "Deload now" in the settings sheet;
  /// returns the deloaded state, or null when nothing changed.
  final Future<ExerciseState?> Function() onDeload;

  /// Persists and applies a stepper-lowered target from the settings sheet.
  final TargetChange onTargetChange;

  /// Gap between circles in the set row.
  static const double circleGap = 8;

  /// Height of the set row; the paused placeholder takes exactly this.
  static const double setRowHeight = 52;

  bool get _allCompleted => tapped.every((t) => t);

  bool get _allSucceeded =>
      _allCompleted && doneReps.every((r) => r >= exercise.reps);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = Theme.of(context).extension<AppStatusColors>()!;
    final paused = state.isPausedAt(DateTime.now());
    // A paused card never turns green/red: its taps no longer count.
    // The result of the finished sets: an icon and the name in its colour.
    final finished = _allCompleted && !paused;
    final resultColor = _allSucceeded ? status.success : colorScheme.error;
    final onHeaderMuted = colorScheme.onSurfaceVariant;
    // Paused: the whole header recedes to the muted ink.
    final onHeader = finished
        ? resultColor
        : paused
        ? onHeaderMuted
        : colorScheme.onSurface;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (finished) ...[
                  Icon(
                    _allSucceeded ? Icons.check_circle : Icons.cancel,
                    color: resultColor,
                    size: 20,
                    semanticLabel: _allSucceeded ? 'done' : 'failed',
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  // A long name shrinks: a cut one hides which lift it is.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      exercise.name,
                      maxLines: 1,
                      style: TextStyle(
                        color: onHeader,
                        fontWeight: FontWeight.bold,
                        fontSize: AppTextSize.body,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _ModeChip(
                  state: state,
                  color: onHeaderMuted,
                  onTap: () => showExerciseSettings(context),
                ),
                const SizedBox(width: 8),
                // The targets are words, not a control: a deloaded lift's two
                // sets of numbers shrink before they push the row over.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (deloadedFrom case final from?
                            when from.weight != exercise.weight ||
                                from.reps != exercise.reps)
                          _DeloadedFrom(
                            from: from,
                            exercise: exercise,
                            color: onHeaderMuted,
                          ),
                        Text(
                          '${exercise.sets}×${exercise.reps}×${exercise.weight}kg',
                          style: TextStyle(
                            color: onHeaderMuted,
                            fontSize: AppTextSize.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // One line at every width: a Wrap would change the height, so
            // five sets on a narrow phone shrink to fit instead.
            if (paused)
              _PausedRow(until: state.pausedUntil!, color: onHeaderMuted)
            else
              SizedBox(
                height: setRowHeight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Visibility(
                        visible: state.hasWarmup,
                        maintainSize: true,
                        maintainAnimation: true,
                        maintainState: true,
                        child: _WarmupCircle(
                          semanticLabel: '${exercise.name} warmup',
                          warmupWeight: exercise.warmupWeight,
                          tapped: warmupTapped,
                          onTap: onTapWarmup,
                        ),
                      ),
                      for (var s = 0; s < exercise.sets; s++) ...[
                        const SizedBox(width: circleGap),
                        RepCircle(
                          semanticLabel: '${exercise.name} set ${s + 1}',
                          targetReps: exercise.reps,
                          doneReps: doneReps[s],
                          tapped: tapped[s],
                          onTap: () => onTapCircle(s),
                          onLongPress: () => onLongPressCircle(s),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            // Color inherited from the shared dividerTheme (line-dark).
            const Divider(height: 20),
            _ProgressRow(state: state),
          ],
        ),
      ),
    );
  }

  /// Opens the settings sheet for this exercise.
  Future<void> showExerciseSettings(BuildContext context) =>
      showExerciseSettingsSheet(
        context,
        state: state,
        onChanged: onSettingsChanged,
        onDeload: onDeload,
        onTargetChange: onTargetChange,
      );
}
