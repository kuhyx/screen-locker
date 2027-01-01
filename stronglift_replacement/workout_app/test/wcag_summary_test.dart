// The summary of a finished workout holds WCAG 2.2 AAA, synced or not.

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/exercise.dart';
import 'package:workout_app/models/exercise_result.dart';
import 'package:workout_app/models/set_result.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/services/sync_service.dart';
import 'package:workout_app/widgets/workout_summary_dialog.dart';

import 'widgets/_run_map_fixtures.dart';

WorkoutSession _session({required bool succeeded}) => WorkoutSession(
  workoutType: 'A',
  startTime: DateTime(2026, 6, 1, 9),
  endTime: DateTime(2026, 6, 1, 9, 45),
  exercises: [
    ExerciseResult(
      exercise: const Exercise(name: 'Squat', sets: 3, reps: 5, weight: 20),
      sets: List.generate(
        3,
        (_) =>
            SetResult(targetReps: 5, doneReps: succeeded ? 5 : 3, weight: 20),
      ),
    ),
  ],
);

void main() {
  setUpAll(loadRoboto);

  for (final (name, succeeded, result) in const [
    ('a synced success', true, SyncResult(success: true, path: '/p')),
    (
      'a failed, unsynced workout',
      false,
      SyncResult(success: false, path: null, error: 'No writable path'),
    ),
  ]) {
    testWidgets('$name holds WCAG AAA', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          home: WorkoutSummaryDialog(
            session: _session(succeeded: succeeded),
            syncResult: result,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });
  }
}
