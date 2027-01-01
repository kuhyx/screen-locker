// Every screen holds WCAG 2.2 AAA, with its open dialogs and empty states.

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/screens/github_mirror_screen.dart';
import 'package:workout_app/screens/history_screen.dart';
import 'package:workout_app/screens/home_screen.dart';
import 'package:workout_app/screens/manual_workout_screen.dart';
import 'package:workout_app/screens/settings_screen.dart';
import 'package:workout_app/screens/workout_screen.dart';
import 'package:workout_app/services/storage_service.dart';

import 'fake_audio_platform.dart';
import 'fake_secure_storage.dart';
import 'real_work.dart';
import 'screens/_run_screen_fixtures.dart';
import 'screens/_workout_screen_test_fixtures.dart';
import 'widgets/_run_map_fixtures.dart' show loadRoboto;

Widget _app(Widget home) => MaterialApp(
  theme: buildLightTheme(),
  darkTheme: buildDarkTheme(),
  home: home,
);

/// Shows [screen] and lets its file and database reads finish.
Future<void> _show(WidgetTester tester, Widget screen) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(_app(screen));
    await realWork();
  });
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    // The test font is 1 em a glyph: widths mean nothing with it.
    await loadRoboto();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    installFakeAudioPlatform();
    installFakeSecureStorage();
    StorageService.resetForTesting();
    await StorageService.init();
  });

  final screens = <String, Widget Function()>{
    'home': () => HomeScreen(
      configuredProbe: () async => false,
      clock: () => DateTime(2026, 8, 15, 18),
      openWorkoutOnLaunch: false,
    ),
    'history': () => HistoryScreen(firebaseFactory: () async => null),
    'manual sport': ManualWorkoutScreen.new,
    'settings': SettingsScreen.new,
    'GitHub mirror': GitHubMirrorScreen.new,
  };
  for (final MapEntry(key: name, value: build) in screens.entries) {
    testWidgets('$name holds WCAG AAA', (tester) async {
      await _show(tester, build());
      await expectWcagAaa(tester);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a workout, its settings and its questions hold WCAG AAA', (
    tester,
  ) async {
    await _show(
      tester,
      const WorkoutScreen(workoutType: 'A', exercises: testExercises),
    );
    await expectWcagAaa(tester);
    await tester.runAsync(() async {
      await tester.longPress(find.text('Squat').first);
      await realWork();
    });
    await tester.pump(const Duration(seconds: 1));
    await expectWcagAaa(tester);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await tester.binding.handlePopRoute();
      await realWork();
    });
    await tester.pump(const Duration(seconds: 1));
    await expectWcagAaa(tester);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the run screen holds WCAG AAA before and during a run', (
    tester,
  ) async {
    final run = RunHarness();
    await tester.pumpWidget(_app(run.screen()));
    await tester.pump(const Duration(seconds: 1));
    await expectWcagAaa(tester);
    await tester.tap(find.byKey(const Key('run_start')));
    await tester.pump(const Duration(seconds: 2));
    await expectWcagAaa(tester);
    await tester.pumpWidget(const SizedBox());
  });
}
