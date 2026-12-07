// The manual "Deload now" row of the exercise settings sheet.
//
// `part` file: split out for the 250-line cap; these widgets stay private.
part of 'exercise_settings_sheet.dart';

/// `[fitness] [-] 15 [+]  [repeat] [-] 24 [+]`: the target's weight and reps,
/// lowered a step per tap and never raised past the sheet's cap.
class _TargetRow extends StatelessWidget {
  const _TargetRow({
    required this.state,
    required this.capWeight,
    required this.capReps,
    required this.onChanged,
  });

  final ExerciseState state;
  final double capWeight;
  final int capReps;
  final void Function(double weight, int reps) onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          Icon(Icons.fitness_center, size: 18, color: colorScheme.onSurface),
          const SizedBox(width: 8),
          _KgStepper(
            weight: state.weight,
            cap: capWeight,
            onChanged: (w) => onChanged(w, state.reps),
          ),
          const SizedBox(width: 16),
          Icon(Icons.repeat, size: 18, color: colorScheme.onSurface),
          const SizedBox(width: 8),
          _Stepper(
            name: 'Target reps',
            value: state.reps,
            min: 1,
            max: capReps,
            onChanged: (r) => onChanged(state.weight, r),
          ),
        ],
      ),
    );
  }
}

/// `[-] 12.5 [+]` in [kWeightIncrement] steps between 0 and [cap].
class _KgStepper extends StatelessWidget {
  const _KgStepper({
    required this.weight,
    required this.cap,
    required this.onChanged,
  });

  final double weight;
  final double cap;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepButton(
          label: 'Target kg down',
          icon: Icons.remove,
          onTap: weight > 0
              ? () => onChanged(math.max(0, weight - kWeightIncrement))
              : null,
        ),
        SizedBox(
          width: 44,
          child: Text(
            _deloadKgLabel(weight),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: AppTextSize.label,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        _StepButton(
          label: 'Target kg up',
          icon: Icons.add,
          onTap: weight < cap
              ? () => onChanged(math.min(cap, weight + kWeightIncrement))
              : null,
        ),
      ],
    );
  }
}

/// `100` for 100.0, `97.5` for 97.5.
String _deloadKgLabel(double w) =>
    w == w.roundToDouble() ? w.toInt().toString() : w.toString();

/// `Deload  100 kg × 5 → 97.5 kg  [Deload now]` on one fixed-height line.
///
/// Only ever a step down, and only the step a fail streak would take
/// ([targetAfterFailure]): the target goes up through finished workouts
/// alone. Disabled when the rule has nowhere lower to go.
class _DeloadRow extends StatelessWidget {
  const _DeloadRow({required this.state, required this.onDeload});

  final ExerciseState state;
  final VoidCallback onDeload;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final change = describeTargetChange(state, targetAfterFailure(state));
    final canDeload = change != kNoTargetChange;
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          // Was "Deload  <target> → <change>" / "Deload  nothing lower to
          // go to": the down-trend glyph is the button, the numbers stay.
          Expanded(
            child: Text(
              canDeload ? '${_target(state)} → $change' : '—',
              style: TextStyle(
                color: colorScheme.onSurface,
                fontSize: AppTextSize.label,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: canDeload ? onDeload : null,
            child: Icon(
              Icons.trending_down,
              color: canDeload ? colorScheme.error : null,
              semanticLabel: 'Deload now',
            ),
          ),
        ],
      ),
    );
  }
}

/// `100 kg × 5`: the current target, as the confirm dialog and row show it.
String _target(ExerciseState s) {
  final kg = s.weight == s.weight.roundToDouble()
      ? s.weight.toInt().toString()
      : s.weight.toString();
  return '$kg kg × ${s.reps}';
}

/// Asks before deloading [s]: the step cannot be undone by hand, only
/// earned back by finished workouts.
Future<bool> _confirmDeload(BuildContext context, ExerciseState s) async {
  final colorScheme = Theme.of(context).colorScheme;
  final change = describeTargetChange(s, targetAfterFailure(s));
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: colorScheme.surfaceContainerHigh,
      // Was "Deload <name>?" / "<target> → <change>\n\nStreaks reset. Only
      // finished workouts raise it again.": glyph + the numbers.
      title: Icon(
        Icons.trending_down,
        color: colorScheme.error,
        semanticLabel: 'Deload ${s.name}?',
      ),
      content: Text(
        '${_target(s)} → $change',
        style: TextStyle(color: colorScheme.onSurfaceVariant),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Icon(
            Icons.close,
            color: colorScheme.onSurfaceVariant,
            semanticLabel: 'Cancel',
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Icon(
            Icons.trending_down,
            color: colorScheme.error,
            semanticLabel: 'Deload',
          ),
        ),
      ],
    ),
  );
  return ok ?? false;
}
