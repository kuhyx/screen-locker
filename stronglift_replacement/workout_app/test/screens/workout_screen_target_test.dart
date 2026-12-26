// The kg and reps steppers of an exercise's settings sheet mid-workout: each
// tap re-targets the tile and untapped sets, one sheet logs one event.
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/models/exercise.dart';
import 'package:workout_app/services/storage_service.dart';
import 'package:workout_app/widgets/rep_circle.dart';
import 'package:workout_app/widgets/workout_summary_dialog.dart';

import '../fake_audio_platform.dart';
import '../fake_break_service.dart';
import '../fake_secure_storage.dart';
import '_workout_screen_test_fixtures.dart';
import '../icon_finders.dart';
import '../real_work.dart';

// Real plan names, seeded as Lunge 7.5 kg x 12 and Row 22.5 kg x 6.
const _lunge = Exercise(name: 'Dumbbell Lunge', sets: 3, reps: 12, weight: 7.5);
const _row = Exercise(name: 'Dumbbell Row', sets: 3, reps: 6, weight: 22.5);
const List<Exercise> _both = [_lunge, _row];

void main() {
  late FakeForegroundBreakClient client;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    StorageService.resetForTesting();
    await StorageService.init();
    installFakeSecureStorage();
    installFakeAudioPlatform();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    client = FakeForegroundBreakClient();
  });

  Future<void> pumpBoth(
    WidgetTester tester, {
    Map<String, dynamic>? savedState,
  }) {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return pumpWorkout(
      tester,
      wrapWorkout(
        exercises: _both,
        savedState: savedState ?? blankSaved(_both),
        breakClient: client,
      ),
    );
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tapReal(
      tester,
      find.bySemanticsLabel('Dumbbell Lunge progression settings'),
    );
    await tester.pump(const Duration(seconds: 1)); // sheet slide-in
  }

  Future<void> step(WidgetTester tester, String label) async {
    await tapReal(tester, find.bySemanticsLabel(label));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('re-targets at once, keeps tapped sets, logs one event', (
    tester,
  ) async {
    await pumpBoth(tester);
    final lunge = find.byType(RepCircle).at(0);
    await tapReal(tester, lunge); // set 1: 12 reps
    await openSheet(tester);

    await step(tester, 'Target reps down'); // 11
    await step(tester, 'Target reps down'); // 10
    await step(tester, 'Target kg down'); // 5 kg

    expect(find.text('3×10×5.0kg'), findsOneWidget);
    final circles = tester.widgetList<RepCircle>(find.byType(RepCircle));
    expect(circles.first.tapped, isTrue);
    expect(circles.first.doneReps, 12);
    expect(circles.elementAt(1).doneReps, 10);
    final stored = await tester.runAsync(
      () => StorageService.instance.getExerciseState(_lunge.name),
    );
    expect((stored!.weight, stored.reps), (5.0, 10));
    final events = await tester.runAsync(
      () => StorageService.instance.getProgressionEvents(exercise: _lunge.name),
    );
    final e = events!.single;
    expect(
      (e.fromWeight, e.fromReps, e.toWeight, e.toReps),
      (7.5, 12, 5.0, 10),
    );
    expect(e.source, DeloadSource.workout.storageKey);
    // Let the debounced push fire so no timer is left pending.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('a reopened sheet logs a separate event', (tester) async {
    await pumpBoth(tester);
    await openSheet(tester);
    await step(tester, 'Target reps down');
    await tester.tapAt(const Offset(5, 5)); // scrim: close the sheet
    await tester.pump(const Duration(seconds: 1));
    await openSheet(tester);
    await step(tester, 'Target reps down');
    final events = await tester.runAsync(
      () => StorageService.instance.getProgressionEvents(exercise: _lunge.name),
    );
    expect(events, hasLength(2));
    expect(events!.first.fromReps, 11);
    expect(events.first.toReps, 10);
    await tester.pump(const Duration(seconds: 2));
  });

  group('a refused tap changes nothing and says so', () {
    /// Runs the SQL [breakStore] behind an open sheet's back, then taps.
    Future<void> tapWith(WidgetTester tester, String breakStore) async {
      final dir = Directory.systemTemp.createTempSync('target_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/workout.db';
      StorageService.resetForTesting(dbPath: path);
      await tester.runAsync(StorageService.init);
      await pumpBoth(tester);
      await openSheet(tester);
      await tester.runAsync(() async {
        final other = await databaseFactoryFfi.openDatabase(path);
        await other.execute(breakStore);
        await other.close();
      });
      await step(tester, 'Target reps down');

      expect(iconLabeled('Deload refused'), findsOneWidget);
      expect(find.text('3×12×7.5kg'), findsOneWidget);
    }

    testWidgets('when storage throws', (tester) async {
      await tapWith(tester, 'DROP TABLE exercise_state');
    });

    testWidgets('when the exercise has no saved state', (tester) async {
      await tapWith(tester, 'DELETE FROM exercise_state');
    });

    testWidgets('once the workout is finished', (tester) async {
      await pumpBoth(tester, savedState: completeSaved());
      await tester.runAsync(() async {
        await tester.tap(buttonLabeled<FilledButton>('Finish'));
        await realWork();
        await tester.pump();
        await tester.tap(buttonLabeled<FilledButton>('Finish').last);
        await realWork();
        await tester.pump();
      });
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(iconLabeled('Back to Home'));
      await tester.pump(const Duration(milliseconds: 300));
      await openSheet(tester);
      await step(tester, 'Target reps down');

      expect(iconLabeled('Deload refused'), findsOneWidget);
      final stored = await tester.runAsync(
        () => StorageService.instance.getExerciseState(_lunge.name),
      );
      expect((stored!.weight, stored.reps), (7.5, 12));
    });
  });
}
