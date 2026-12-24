// The SANDBOX section: present only in the sandbox flavor, and each of its
// three controls acts on the (sandbox's) database and reports back.
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/sandbox/sandbox.dart';
import 'package:workout_app/screens/settings_screen.dart';
import 'package:workout_app/services/progression_sync_service.dart';
import 'package:workout_app/services/storage_service.dart';

import '../fake_pc_pairing.dart';
import '../fake_secure_storage.dart';
import '../icon_finders.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    StorageService.resetForTesting();
    await StorageService.init();
    installFakeSecureStorage();
    Sandbox.enabled = true;
    Sandbox.restSecs = Sandbox.defaultRestSecs;
    Sandbox.runReplayFactor = Sandbox.defaultReplayFactor;
  });
  tearDown(() {
    Sandbox.enabled = false;
    Sandbox.restSecs = Sandbox.defaultRestSecs;
    Sandbox.runReplayFactor = Sandbox.defaultReplayFactor;
  });

  Widget wrap() => MaterialApp(
    theme: buildDarkTheme(),
    home: SettingsScreen(
      pcPairingLoader: fakePcPairing,
      firebaseFactory: () async => null,
      sessionProbe: () async => false,
      storageChecker: () async => false,
      progressionPuller: () async =>
          const ProgressionSyncResult(changed: false, reason: 'stubbed'),
    ),
  );

  Future<void> pump(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(wrap());
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    // The list, explicitly: the section's own TextField is a Scrollable too,
    // and scrolling that one never brings the header into view.
    await tester.scrollUntilVisible(
      iconLabeled('SANDBOX'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  Future<void> tapReal(WidgetTester tester, Finder f) async {
    // A status line appearing below the row can push the row's button out
    // of the viewport between taps.
    await tester.ensureVisible(f);
    await tester.runAsync(() async {
      await tester.tap(f);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
  }

  testWidgets('is absent from the daily build', (tester) async {
    Sandbox.enabled = false;
    await tester.runAsync(() async {
      await tester.pumpWidget(wrap());
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(iconLabeled('SANDBOX'), findsNothing);
  });

  testWidgets('wipe resets the database and the rest override', (tester) async {
    // DB writes run on the real loop: under the test zone's fake clock a
    // sqflite-ffi call never completes.
    await tester.runAsync(() async {
      await StorageService.instance.setSandboxRestSecs(30);
      await StorageService.instance.saveActiveSession({'workoutType': 'A'});
    });
    Sandbox.restSecs = 30;
    await pump(tester);
    await tapReal(tester, iconLabeled('Wipe sandbox data'));
    expect(iconLabelContaining('Wiped —'), findsOneWidget);
    expect(Sandbox.restSecs, Sandbox.defaultRestSecs);
    final active = await tester.runAsync(
      StorageService.instance.loadActiveSession,
    );
    expect(active, isNull);
  });

  testWidgets('mark today not done reports what it removed', (tester) async {
    await pump(tester);
    await tapReal(tester, iconLabeled('Mark today not done'));
    expect(iconLabelContaining('Nothing logged today'), findsOneWidget);

    final today = DateTime.now().toIso8601String().substring(0, 10);
    await tester.runAsync(
      () => StorageService.instance.saveSession(
        date: today,
        workoutType: 'A',
        durationSeconds: 1,
        succeeded: true,
        json: '{}',
      ),
    );
    await tapReal(tester, iconLabeled('Mark today not done'));
    expect(iconLabelContaining('Removed 1 workout'), findsOneWidget);
  });

  testWidgets('rest length: rejects junk, persists a whole number', (
    tester,
  ) async {
    await pump(tester);
    final field = find.byKey(const Key('sandbox-rest-secs'));
    // The row's own button: the PC LINK section has a "Save" too.
    final save = find.descendant(
      of: find.ancestor(of: field, matching: find.byType(Row)).first,
      matching: iconLabeled('Save'),
    );
    await tester.enterText(field, 'abc');
    await tapReal(tester, save);
    expect(iconLabelContaining('whole number of seconds'), findsOneWidget);
    expect(Sandbox.restSecs, Sandbox.defaultRestSecs);

    await tester.enterText(field, '0');
    await tapReal(tester, save);
    expect(iconLabelContaining('whole number of seconds'), findsOneWidget);

    await tester.enterText(field, '45');
    await tapReal(tester, save);
    expect(iconLabeled('Every rest now lasts 45 s.'), findsOneWidget);
    expect(Sandbox.restSecs, 45);
    final saved = await tester.runAsync(
      () => StorageService.instance.getSandboxRestSecs(5),
    );
    expect(saved, 45);
  });

  testWidgets('the GPS replay speed is chosen, saved and wiped', (
    tester,
  ) async {
    await pump(tester);
    final tenX = find.descendant(
      of: find.byKey(const Key('sandbox-replay-factor')),
      matching: find.text('10×'),
    );
    await tapReal(tester, tenX);
    expect(iconLabeled('GPS runs replay at 10×.'), findsOneWidget);
    expect(Sandbox.runReplayFactor, 10);
    final saved = await tester.runAsync(
      () => StorageService.instance.getSandboxReplayFactor(60),
    );
    expect(saved, 10);

    await tapReal(tester, iconLabeled('Wipe sandbox data'));
    expect(Sandbox.runReplayFactor, Sandbox.defaultReplayFactor);
  });

  testWidgets('seed gap cases backdates sessions and says so', (tester) async {
    await pump(tester);
    await tapReal(tester, iconLabeled('Seed gap deload cases'));
    expect(iconLabelContaining('Seeded backdated'), findsOneWidget);
    final next = await tester.runAsync(
      StorageService.instance.getNextWorkoutType,
    );
    expect(next, 'A');
  });
}
