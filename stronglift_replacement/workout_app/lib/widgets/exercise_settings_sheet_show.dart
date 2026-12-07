// Opening the exercise settings sheet as a modal bottom sheet.
//
// `part` file: split out for the 250-line cap.
part of 'exercise_settings_sheet.dart';

/// Persists a hand-lowered target and re-targets the host; resolves to the
/// new state, or null when it was refused. See `StorageService.manualDeloadTo`.
typedef TargetChange =
    Future<ExerciseState?> Function(
      double weight,
      int reps,
      TargetEditSession session,
    );

/// Opens the settings sheet for [state]; [onChanged] runs on every edit.
///
/// [onDeload] runs after the user confirms "Deload now". It is separate
/// from [onChanged] because it moves weight and reps, which the settings
/// write path deliberately never touches; the host persists it and returns
/// the new state, or null when nothing changed.
///
/// [onTargetChange] runs on every tap of the kg and reps steppers, which
/// lower the target (never raise it past what the sheet opened with); the
/// host persists and re-targets at once, no confirm.
///
/// Edits apply immediately rather than on a Save button: the sheet is a
/// quick mid-workout adjustment, and a dismissed sheet losing its changes
/// would be the surprising outcome.
Future<void> showExerciseSettingsSheet(
  BuildContext context, {
  required ExerciseState state,
  required ValueChanged<ExerciseState> onChanged,
  required Future<ExerciseState?> Function() onDeload,
  required TargetChange onTargetChange,
}) => showModalBottomSheet<void>(
  context: context,
  // Taller than the default 9/16-of-the-screen cap once the rest rows are
  // in; the sheet sizes to its content and scrolls on a short screen.
  isScrollControlled: true,
  builder: (_) => ExerciseSettingsSheet(
    state: state,
    onChanged: onChanged,
    onDeload: onDeload,
    onTargetChange: onTargetChange,
  ),
);
