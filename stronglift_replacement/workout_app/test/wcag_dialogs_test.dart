// The dialogs, the run detail and the failed states hold WCAG 2.2 AAA.

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/screens/history_screen.dart';
import 'package:workout_app/screens/manual_workout_screen.dart';
import 'package:workout_app/screens/run_detail_screen.dart';
import 'package:workout_app/screens/workout_screen.dart';
import 'package:workout_app/services/storage_service.dart';
import 'package:workout_app/widgets/run_finish_dialog.dart';

import 'fake_audio_platform.dart';
import 'fake_path_provider.dart';
import 'fake_secure_storage.dart';
import 'icon_finders.dart';
import 'real_work.dart';
import 'screens/_history_test_fixtures.dart';
import 'screens/_workout_screen_test_fixtures.dart';
import 'widgets/_run_map_fixtures.dart';

Widget _app(Widget home) => MaterialApp(
  theme: buildLightTheme(),
  darkTheme: buildDarkTheme(),
  home: home,
);

Future<void> _show(WidgetTester tester, Widget screen) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(_app(screen));
    await realWork();
  });
  await tester.pump(const Duration(seconds: 1));
}

/// Opens what [control] opens, audits it and closes it again.
Future<void> _audit(WidgetTester tester, Finder control) async {
  await tester.tap(control);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expect(find.byType(Dialog), findsOneWidget);
  await expectWcagAaa(tester);
  await tester.binding.handlePopRoute();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await loadRoboto();
  });

  setUp(() async {
    installFakeAudioPlatform();
    installFakePathProvider();
    installFakeSecureStorage(initial: {'sync.token': 'tok'});
    StorageService.resetForTesting();
    await StorageService.init();
  });

  testWidgets('the finish and reset questions hold WCAG AAA', (tester) async {
    await _show(
      tester,
      WorkoutScreen(
        workoutType: 'A',
        exercises: testExercises,
        savedState: {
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
        },
      ),
    );
    await _audit(tester, iconLabeled('Finish'));
    await _audit(tester, iconLabeled('Reset'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the date picker of a manual workout holds WCAG AAA', (
    tester,
  ) async {
    await _show(tester, const ManualWorkoutScreen());
    await _audit(tester, iconLabeled('CHANGE DATE'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the question before a run ends holds WCAG AAA', (tester) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: IconButton(
                tooltip: 'end',
                onPressed: () => showRunFinishDialog(context),
                icon: const Icon(Icons.stop),
              ),
            ),
          ),
        ),
      ),
    );
    await _audit(tester, find.byType(IconButton));
  });

  testWidgets('a planned workout and its delete question hold WCAG AAA', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        _app(
          HistoryScreen(
            httpClient: historyLogMock({
              'manual:2026-10-17T10:00': {
                'kind': 'manual_workout',
                'type': 'manual_workout',
                'date': '2026-10-17',
                'start_time': '10:00',
                'source': 'Table tennis',
              },
            }),
            firebaseFactory: () async => null,
            clock: () => DateTime(2026, 10, 16, 15),
          ),
        ),
      );
      await realWork();
    });
    final delete = iconLabeled('Delete planned workout');
    await settleUntil(tester, () => delete.evaluate().isNotEmpty);
    await expectWcagAaa(tester);
    await _audit(tester, delete);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the detail of a run holds WCAG AAA', (tester) async {
    await tester.pumpWidget(
      _app(
        RunDetailScreen(
          track: buildTrack(startedAt: DateTime.utc(2026, 11, 10, 6, 30)),
          tileProviderOpener: fakeTiles(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await expectWcagAaa(tester);
    await tester.pumpWidget(const SizedBox());
  });
}
