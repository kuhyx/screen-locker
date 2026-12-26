// The start of the public browser version, run here on the desktop SQLite: the
// browser's own factory throws outside a browser.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/services/storage_service.dart';
import 'package:workout_app/site/sample_history.dart';
import 'package:workout_app/site/site_start.dart';
import 'package:workout_app/site/site_start_stub.dart' as stub;

void main() {
  setUpAll(sqfliteFfiInit);

  setUp(StorageService.resetForTesting);

  testWidgets('opens the store, fills it and shows the app', (tester) async {
    const app = SizedBox(key: ValueKey('site app'));
    await tester.runAsync(() => startSite(app, factory: databaseFactoryFfi));
    await tester.pump();

    expect(find.byWidget(app), findsOneWidget);
    final dates = await tester.runAsync(
      StorageService.instance.getAllWorkoutDates,
    );
    expect(dates, hasLength(kSampleSessions));
  });

  testWidgets('without a factory it asks for the browser store', (
    tester,
  ) async {
    await expectLater(startSite(const SizedBox()), throwsUnsupportedError);
  });

  testWidgets('off the web the stand-in only shows the app', (tester) async {
    const app = SizedBox(key: ValueKey('plain app'));
    await tester.runAsync(() => stub.startSite(app));
    await tester.pump();

    expect(find.byWidget(app), findsOneWidget);
  });
}
