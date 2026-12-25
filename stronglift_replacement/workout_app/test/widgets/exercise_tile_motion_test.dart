// The warmup circle's fill is the app's one implicit animation: its duration
// is the motion token, and the OS "remove animations" setting zeroes it.
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/exercise.dart';
import 'package:workout_app/models/exercise_state.dart';
import 'package:workout_app/widgets/exercise_tile.dart';

const _exercise = Exercise(name: 'Squat', sets: 3, reps: 5, weight: 20);

Widget _tile({required bool disableAnimations}) => MediaQuery(
  data: MediaQueryData(disableAnimations: disableAnimations),
  child: MaterialApp(
    theme: buildDarkTheme(),
    home: Scaffold(
      body: ExerciseTile(
        exercise: _exercise,
        state: ExerciseState.initial(_exercise),
        tapped: const [false, false, false],
        doneReps: const [5, 5, 5],
        warmupTapped: false,
        onTapCircle: (_) {},
        onLongPressCircle: (_) {},
        onTapWarmup: () {},
        onSettingsChanged: (_) {},
        onDeload: () async => null,
        onTargetChange: (_, __, ___) async => null,
      ),
    ),
  ),
);

void main() {
  for (final disabled in [false, true]) {
    testWidgets('the warmup cell never animates (OS off: $disabled)', (
      tester,
    ) async {
      await tester.pumpWidget(_tile(disableAnimations: disabled));
      final cell = find.bySemanticsLabel('Squat warmup');
      expect(cell, findsOneWidget);
      expect(
        find.descendant(of: cell, matching: find.byType(AnimatedContainer)),
        findsNothing,
      );
    });
  }
}
