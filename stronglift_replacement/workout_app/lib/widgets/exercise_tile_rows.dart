// Mode chip, inline warmup circle and progress line for ExerciseTile.
//
// `part` file: these widgets are library-private and stay that way.
// See history_screen_charts.dart for the full reasoning.
part of 'exercise_tile.dart';

/// Tappable chip naming the progression mode; opens the settings sheet.
///
/// Fixed width, so switching mode never moves the header's other text.
class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.state,
    required this.color,
    required this.onTap,
  });

  final ExerciseState state;
  final Color color;
  final VoidCallback onTap;

  static const double width = 88;

  // textgate: was 'kg' / 'reps'. The same mode glyphs as the settings
  // sheet's segmented control; double progression keeps its rep range.
  IconData? get _modeIcon => switch (state.mode) {
    ProgressionMode.weight => Icons.fitness_center,
    ProgressionMode.reps => Icons.repeat,
    ProgressionMode.doubleProgression => null,
  };

  @override
  Widget build(BuildContext context) {
    // Spoken only: excludeSemantics hides the painted children from it.
    final semanticsLabel = '${state.name} progression settings';
    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: ActionChip(
          onPressed: onTap,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.tune, size: 13, color: color),
              const SizedBox(width: 3),
              Flexible(
                child: _modeIcon == null
                    ? Text(
                        '${state.repsLow}→${state.repsHigh}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : Icon(_modeIcon, size: 14, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The warmup as the first circle of the set row: outlined, the size of a
/// set circle, showing `W×6` over the warmup weight.
class _WarmupCircle extends StatelessWidget {
  const _WarmupCircle({
    required this.semanticLabel,
    required this.warmupWeight,
    required this.tapped,
    required this.onTap,
  });

  final String semanticLabel;
  final double warmupWeight;
  final bool tapped;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Tapped = a completed milestone, same semantic as every other "done"
    // indicator in this app. An untapped warm-up stays dim, which is what
    // sets it apart from a working set.
    return SizedBox.square(
      dimension: 52,
      child: AppDayCell(
        'W×$kWarmupReps',
        label: semanticLabel,
        onTap: tapped ? null : onTap,
        tone: tapped ? AppPillTone.success : AppPillTone.neutral,
        color: tapped ? null : colorScheme.outline,
        muted: !tapped,
        below: Text('$warmupWeight'),
      ),
    );
  }
}

/// `↑ 2/3 → 25 kg` … `↓ 0/2 → 20 kg`: both streaks against their
/// thresholds, and what the next step up or down will set.
///
/// The targets come from the same rule `applyProgression` runs, so the
/// line cannot promise a step the finish would not take.
class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.state});

  final ExerciseState state;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final status = Theme.of(context).extension<AppStatusColors>()!;
    final textColor = colorScheme.onSurfaceVariant;
    final up = describeTargetChange(state, targetAfterSuccess(state));
    final down = describeTargetChange(state, targetAfterFailure(state));
    return Row(
      children: [
        Expanded(
          child: _half(
            Icons.trending_up,
            status.success,
            '${state.successStreak}/${state.successThreshold} → $up',
            textColor,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _half(
            Icons.trending_down,
            colorScheme.error,
            '${state.failStreak}/${state.failThreshold} → $down',
            textColor,
          ),
        ),
      ],
    );
  }

  Widget _half(IconData icon, Color iconColor, String text, Color color) {
    return Row(
      children: [
        Icon(icon, size: 14, color: iconColor),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: color, fontSize: AppTextSize.caption),
          ),
        ),
      ],
    );
  }
}

/// Stands in for the set row while the exercise is paused: same height, so
/// pausing moves nothing on the screen.
class _PausedRow extends StatelessWidget {
  const _PausedRow({required this.until, required this.color});

  final DateTime until;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ExerciseTile.setRowHeight,
      child: Row(
        children: [
          // textgate: was "Paused — back on 11 Oct · counts as failed".
          // Now: pause glyph, the return date, and the failed-set cross.
          Icon(
            Icons.pause_circle_outline,
            size: 20,
            color: color,
            semanticLabel: 'Paused — counts as failed',
          ),
          const SizedBox(width: 8),
          Icon(Icons.arrow_forward, size: 16, color: color),
          const SizedBox(width: 4),
          Text(
            formatShortDate(until),
            key: const Key('paused_until'),
            style: TextStyle(color: color, fontSize: AppTextSize.label),
          ),
          const SizedBox(width: 8),
          Icon(Icons.close, size: 16, color: color),
        ],
      ),
    );
  }
}
