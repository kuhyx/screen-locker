/// Start-up of the public browser version: SQLite in the browser, invented
/// history on the first visit, and none of the phone or PC wiring.
library;

import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:workout_app/services/storage_service.dart';
import 'package:workout_app/site/sample_history.dart';

/// Opens the database, seeds it when empty, then runs [app].
///
/// [factory] is for tests: the browser's own one throws outside a browser.
Future<void> startSite(Widget app, {DatabaseFactory? factory}) async {
  // No web worker: the app's sandbox.js does not reach into workers.
  databaseFactory = factory ?? databaseFactoryFfiWebNoWebWorker;
  await StorageService.init();
  await seedSampleHistory(StorageService.instance, DateTime.now());
  runApp(app);
}
