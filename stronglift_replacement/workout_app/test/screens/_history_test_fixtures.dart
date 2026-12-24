// Shared fixtures for the history-screen test files.
//
// These four were local functions inside `main()`. That is the shape that
// silently breaks a split: both halves get a copy of the preamble, but the
// second half's references resolve against the wrong closure. Hoisted to
// top level so each split file imports one definition.
import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/screens/history_screen.dart';
import 'package:workout_app/services/map_tile_cache.dart';
import 'package:workout_app/services/storage_service.dart';

export '../icon_finders.dart';

/// Shows [w] and lets its real file and database reads finish.
///
/// [until] is what the live read puts on screen: a busy PC may need longer for
/// it than the fixed wait.
Future<void> pumpHistory(WidgetTester tester, Widget w, {Finder? until}) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(w);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.pump();
  if (until != null) {
    await settleUntil(tester, () => until.evaluate().isNotEmpty);
  }
}

/// Lets real I/O go on until [done], for 10 s at most.
Future<void> settleUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }
}

/// Wraps the history screen with sync pinned to a known state.
///
/// [firebaseFactory] defaults to "no account", which is what makes these
/// tests independent of the machine they run on. Faking the sync token is not
/// enough on its own: the guard also asks Firebase whether an account exists,
/// and on a desktop holding a cached refresh token the real factory says yes,
/// so the fetch escapes to the network and the test fails with a
/// RemoteSyncError that has nothing to do with the screen.
Widget wrapHistory({
  Key? key,
  http.Client? httpClient,
  Future<FirebaseRestClient?> Function()? firebaseFactory,
  DateTime Function()? clock,
  TileProviderOpener? tileProviderOpener,
}) => MaterialApp(
  theme: buildDarkTheme(),
  home: HistoryScreen(
    key: key,
    httpClient: httpClient,
    firebaseFactory: firebaseFactory ?? () async => null,
    clock: clock,
    tileProviderOpener: tileProviderOpener ?? openOsmTileProvider,
  ),
);

/// A GitHub mock serving one PC device log holding a run and a manual.
http.Client historySyncMock() => historyLogMock({
  for (final (id, kind) in const [
    ('runnerup_verified:2026-07-13', 'runnerup_verified'),
    ('manual:2026-07-13T14:00', 'manual_workout'),
  ])
    id: {
      'kind': kind,
      'date': '2026-07-13',
      'source': 'Running: 9.8 km in 55 min',
    },
});

/// A GitHub mock serving one PC device log holding [payloads] by record id,
/// all stamped [wallTimeMs]; a later stamp replaces what a phone cached.
http.Client historyLogMock(
  Map<String, Map<String, Object?>> payloads, {
  int wallTimeMs = 1000,
}) {
  String file(String body) =>
      jsonEncode({'content': base64Encode(utf8.encode(body)), 'sha': 'sha'});
  final hlc = Hlc(wallTimeMs: wallTimeMs, counter: 0, nodeId: 'pc');
  final log = jsonEncode({
    for (final e in payloads.entries)
      e.key: Record(id: e.key, fields: {'payload': (e.value, hlc)}).toJson(),
  });
  return MockClient((req) async {
    final path = req.url.path;
    if (path.endsWith('screen-locker-sync/devices')) {
      return http.Response(
        jsonEncode([
          {'name': 'pc', 'type': 'dir'},
        ]),
        200,
      );
    }
    if (path.contains('pc/log.json')) {
      return http.Response(file(log), 200);
    }
    return http.Response('not found', 404);
  });
}

// Seed a workout. DB writes must run on the real event loop: the widget-test
// zone fakes async, so a sqflite-ffi write in the test body hangs (then the
// isolate crashes on shutdown). runAsync gives the write the real loop.
Future<void> seedSession(
  WidgetTester tester,
  String json, {
  String date = '2024-06-01',
  String type = 'A',
  int duration = 1800,
  bool succeeded = true,
}) async {
  await tester.runAsync(
    () => StorageService.instance.saveSession(
      date: date,
      workoutType: type,
      durationSeconds: duration,
      succeeded: succeeded,
      json: json,
    ),
  );
}
