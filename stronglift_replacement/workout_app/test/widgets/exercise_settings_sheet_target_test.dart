// The kg and reps steppers: start at the target, lower per tap, stay inside
// [floor, opened value], re-base after "Deload now", keep other edits.
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/exercise_state.dart';
import 'package:workout_app/models/manual_deload.dart';
import 'package:workout_app/models/workout_plan.dart';
import 'package:workout_app/widgets/exercise_settings_sheet.dart';

import '../icon_finders.dart';

final _curl = ExerciseState.initial(workoutA[1]).copyWith(weight: 15, reps: 24);

void main() {
  late List<(double, int, TargetEditSession)> calls;
  late List<ExerciseState> edits;

  Future<void> pump(
    WidgetTester tester, {
    ExerciseState? state,
    Future<ExerciseState?> Function()? onDeload,
    bool refuse = false,
  }) async {
    calls = [];
    edits = [];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: ExerciseSettingsSheet(
            state: state ?? _curl,
            onChanged: edits.add,
            onDeload: onDeload ?? () async => null,
            onTargetChange: (w, r, s) async {
              calls.add((w, r, s));
              return refuse ? null : _curl.copyWith(weight: w, reps: r);
            },
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.bySemanticsLabel('Target reps down'));
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pump();
  }

  testWidgets('starts at the target; a reps tap applies with no dialog', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('15'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    await tap(tester, 'Target reps down');
    expect(find.text('23'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(calls.single.$1, 15);
    expect(calls.single.$2, 23);
  });

  testWidgets('kg steps by 2.5 and plus is capped at the opened value', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, 'Target kg down');
    expect(find.text('12.5'), findsOneWidget);
    await tap(tester, 'Target kg up');
    await tap(tester, 'Target kg up'); // already at the cap: disabled
    expect(calls.map((c) => c.$1), [12.5, 15]);
    await tap(tester, 'Target reps down');
    await tap(tester, 'Target reps up');
    await tap(tester, 'Target reps up'); // at the cap: disabled
    expect(calls.map((c) => c.$2), [24, 24, 23, 24]);
  });

  testWidgets('minus stops at 1 rep and at 0 kg', (tester) async {
    await pump(tester, state: _curl.copyWith(weight: 2.5, reps: 2));
    await tap(tester, 'Target kg down');
    await tap(tester, 'Target kg down');
    await tap(tester, 'Target reps down');
    await tap(tester, 'Target reps down');
    expect(calls.last.$1, 0);
    expect(calls.last.$2, 1);
    expect(calls, hasLength(2)); // each stepper stopped at its floor
  });

  testWidgets('taps share one session; Deload now starts a new one', (
    tester,
  ) async {
    await pump(
      tester,
      onDeload: () async => _curl.copyWith(weight: 12.5, reps: 24),
    );
    await tap(tester, 'Target reps down');
    await tap(tester, 'Target reps down');
    expect(identical(calls[0].$3, calls[1].$3), isTrue);
    expect(calls[0].$3.fromReps, 24);

    await tester.tap(iconLabeled('Deload now'));
    await tester.pumpAndSettle();
    await tester.tap(buttonLabeled<FilledButton>('Deload'));
    await tester.pumpAndSettle();
    expect(find.text('12.5'), findsOneWidget);
    await tap(tester, 'Target reps down');
    expect(identical(calls.last.$3, calls[0].$3), isFalse);
    expect(calls.last.$3.fromWeight, 12.5);
  });

  testWidgets('another setting keeps the lowered target', (tester) async {
    await pump(tester);
    await tap(tester, 'Target reps down');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    expect(edits.single.reps, 23);
    expect(edits.single.weight, 15);
  });

  testWidgets('a refused change puts the old target back', (tester) async {
    await pump(tester, refuse: true);
    await tap(tester, 'Target reps down');
    await tester.pump();
    expect(find.text('24'), findsOneWidget);
  });
}
