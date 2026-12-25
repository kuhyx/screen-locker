/// Tappable circle widget representing one set of an exercise.
///
/// States:
///   neutral  – white, shows target reps, not yet acted upon
///   success  – green, shows target reps (full set done)
///   partial  – orange, shows how many reps were actually done (< target)
///   failed   – red, shows 0 (all reps deducted)
///
/// Interaction:
///   single tap  → neutral→success, success→partial(-1 rep),
///                  partial→partial(-1 rep), failed stays failed
///   long press  → reset to neutral
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Visual state of a [RepCircle].
enum RepCircleState {
  /// Not yet tapped; shows target reps.
  neutral,

  /// All reps completed; green.
  success,

  /// Some reps completed; orange, shows actual count.
  partial,

  /// All reps deducted; red.
  failed,
}

/// Tappable circle representing one working set of an exercise.
class RepCircle extends StatelessWidget {
  /// Creates a [RepCircle].
  const RepCircle({
    required this.targetReps,
    required this.doneReps,
    required this.tapped,
    required this.onTap,
    required this.onLongPress,
    this.semanticLabel,
    super.key,
  });

  /// Accessibility name, e.g. "Dumbbell Lunge set 2"; the digit inside the
  /// circle is the same on every set, so without this a screen reader (or a
  /// UI driver) cannot tell the circles apart.
  final String? semanticLabel;

  /// Number of reps the user is aiming for this set.
  final int targetReps;

  /// Reps currently registered (may be < targetReps after repeated taps).
  final int doneReps;

  /// Whether this circle has been tapped at all (neutral vs success).
  final bool tapped;

  /// Called on a single tap.
  final VoidCallback onTap;

  /// Called on a long press (resets to neutral).
  final VoidCallback onLongPress;

  RepCircleState get _state {
    if (!tapped) return RepCircleState.neutral;
    if (doneReps >= targetReps) return RepCircleState.success;
    if (doneReps > 0) return RepCircleState.partial;
    return RepCircleState.failed;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (tone, label) = switch (_state) {
      RepCircleState.neutral => (AppPillTone.neutral, '$targetReps'),
      RepCircleState.success => (AppPillTone.success, '$targetReps'),
      RepCircleState.partial => (AppPillTone.warning, '$doneReps'),
      RepCircleState.failed => (AppPillTone.danger, '0'),
    };
    return SizedBox.square(
      dimension: 52,
      child: AppDayCell(
        label,
        label: semanticLabel,
        onTap: onTap,
        onLongPress: onLongPress,
        tone: tone,
        // A set not yet acted on still shows as a tile.
        color: _state == RepCircleState.neutral ? colorScheme.outline : null,
      ),
    );
  }
}
