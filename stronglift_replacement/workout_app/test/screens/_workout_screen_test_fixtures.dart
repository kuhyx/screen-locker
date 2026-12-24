// Shared fixtures for the workout-screen test files.
//
// The three pump/gesture helpers were locals inside `main()`. They all wrap
// the interaction in `runAsync`: the widget-test zone fakes async, so a
// sqflite-ffi write started from a plain pump hangs and takes the isolate
// down on shutdown.
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/models/exercise.dart';
import 'package:workout_app/screens/workout_screen.dart';
import 'package:workout_app/services/foreground_break_client.dart';
import 'package:workout_app/widgets/break_banner.dart';

export '../icon_finders.dart';

Map<String, dynamic> completeSaved() => {
  'workoutType': 'A',
  'startTimeMs': DateTime.now().millisecondsSinceEpoch,
  'tapped': [
    [true, true, true],
    [true, true, true],
  ],
  'doneReps': [
    [5, 5, 5],
    [5, 5, 5],
  ],
  'warmupTapped': [false, false],
};

/// A saved session parked mid-rest, [secondsFromNow] from its deadline.
///
/// Negative values describe a break that ended while the app was away — the
/// case that used to be dropped in silence.
Map<String, dynamic> savedWithBreak(
  int secondsFromNow, {
  int durationSecs = 180,
}) => {
  'workoutType': 'A',
  'startTimeMs': DateTime.now()
      .subtract(const Duration(minutes: 5))
      .millisecondsSinceEpoch,
  'tapped': [
    [true, false, false],
    [false, false, false],
  ],
  'doneReps': [
    [5, 5, 5],
    [5, 5, 5],
  ],
  'warmupTapped': [false, false],
  'breakForExIdx': 0,
  'breakForSetIdx': 0,
  'breakLabel': 'Rest (3 min — well done!)',
  'breakDurationSecs': durationSecs,
  'breakEndMs': DateTime.now()
      .add(Duration(seconds: secondsFromNow))
      .millisecondsSinceEpoch,
};

/// A saved session with nothing recorded yet, for [exercises].
///
/// The notification tests start from this rather than a fresh screen: a
/// fresh workout no longer starts the break service until its first set, so
/// only a restored session has the service (and its queued presses) live
/// from the moment the screen opens.
Map<String, dynamic> blankSaved([List<Exercise> exercises = testExercises]) => {
  'workoutType': 'A',
  'startTimeMs': DateTime.now().millisecondsSinceEpoch,
  'tapped': [for (final e in exercises) List<bool>.filled(e.sets, false)],
  'doneReps': [for (final e in exercises) List<int>.filled(e.sets, e.reps)],
  'warmupTapped': List<bool>.filled(exercises.length, false),
};

const testExercises = [
  Exercise(name: 'Squat', sets: 3, reps: 5, weight: 20.0),
  Exercise(name: 'Press', sets: 3, reps: 5, weight: 15.0),
];

Widget wrapWorkout({
  String type = 'A',
  List<Exercise> exercises = testExercises,
  Map<String, dynamic>? savedState,
  ForegroundBreakClient? breakClient,
}) => MaterialApp(
  theme: buildDarkTheme(),
  home: WorkoutScreen(
    workoutType: type,
    exercises: exercises,
    savedState: savedState,
    breakClient: breakClient,
  ),
);

Future<void> pumpWorkout(WidgetTester tester, Widget w) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(w);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.pump();
}

Future<void> tapReal(WidgetTester tester, Finder f) async {
  await tester.runAsync(() async {
    await tester.tap(f);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();
}

// tester.longPress() does internal fake-clock pumps that conflict with
// runAsync, so drive a manual gesture whose hold exceeds the long-press
// timeout on the real clock (keeping the resulting DB write on the real loop).
Future<void> longPressReal(WidgetTester tester, Finder f) async {
  final center = tester.getCenter(f);
  await tester.runAsync(() async {
    final gesture = await tester.startGesture(center);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await gesture.up();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();
}

/// Whether the (always present) rest strip is counting down.
///
/// The banner is a permanently reserved slot since 2026-09-20, so presence
/// no longer says anything; `active` is the discriminator.
bool restRunning(WidgetTester tester) =>
    tester.widget<BreakBanner>(find.byType(BreakBanner)).active;

/// Seconds left on the rest strip. The strip carries no label any more, so
/// "which rest is this" is read from the length: a success or warmup rest
/// starts at 180, a failed set's at 300.
int restSecs(WidgetTester tester) =>
    tester.widget<BreakBanner>(find.byType(BreakBanner)).breakRemaining;
