import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/poller.dart';
import 'package:screen_locker_web/src/status_page.dart';

import 'answers.dart';

Future<void> _open(
  WidgetTester tester,
  FakeServer server, {
  double width = 900,
}) async {
  tester.view
    ..physicalSize = Size(width, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      home: StatusPage(api: server.api),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Color? _colorOf(WidgetTester tester, String word) =>
    tester.widget<Text>(find.text(word)).style?.color;

/// The status colours of the theme the page is shown in.
AppStatusColors _shades(WidgetTester tester) =>
    tester.element(find.byType(StatusPage)).statusColors;

void main() {
  testWidgets('a phone keeps the heads of the table on one line', (
    tester,
  ) async {
    await _open(tester, FakeServer(), width: 412);
    final height = tester.getSize(find.text('When')).height;
    for (final head in ['Outcome', 'Week']) {
      // `Week` is on the first card too: the head comes last.
      expect(tester.getSize(find.text(head).last).height, height, reason: head);
    }
  });

  testWidgets('an open day shows the week, the play and the ages', (
    tester,
  ) async {
    final server = FakeServer();
    await _open(tester, server);
    for (final word in ['Open', 'Trained', '4/5', '8h', 'Armed', '2h']) {
      expect(find.text(word), findsOneWidget, reason: word);
    }
    expect(find.text('unknown'), findsOneWidget);
    expect(find.text('0/3000'), findsOneWidget);
    expect(_colorOf(tester, 'Open'), _shades(tester).success);
    expect(server.asked, [
      'http://127.0.0.1:8770/api/status',
      'http://127.0.0.1:8770/api/health',
      'http://127.0.0.1:8770/api/decisions?limit=200',
    ]);
  });

  testWidgets('a lock that does not run is unenforced', (tester) async {
    final server = FakeServer()
      ..status = statusJson(
        fired: true,
        compliance: 'lock',
        running: false,
        workout: false,
      );
    await _open(tester, server);
    for (final word in ['Locking', 'Due', 'Unenforced', '6h']) {
      expect(find.text(word), findsOneWidget, reason: word);
    }
    expect(_colorOf(tester, 'Locking'), _shades(tester).danger);
  });

  testWidgets('a lock that nobody could ask about is not called unenforced', (
    tester,
  ) async {
    final server = FakeServer()..status = statusJson(fired: true);
    await _open(tester, server);
    expect(find.text('Unenforced'), findsNothing);
  });

  testWidgets('a lock that waits names who holds the screen', (tester) async {
    final server = FakeServer()
      ..status = statusJson(
        fired: true,
        running: false,
        queue: {
          'blocked_by': ['diet-guard', 'wake-alarm'],
          'elapsed_seconds': 200,
        },
      );
    await _open(tester, server);
    expect(find.text('diet-guard, wake-alarm · 3m'), findsOneWidget);
    expect(find.text('Unenforced'), findsNothing);
  });

  testWidgets('a source that was not read is named', (tester) async {
    final server = FakeServer()
      ..status = statusJson(
        compliance: 'warn',
        degraded: true,
        reason: 'Could not read: phone, cloud — so the lock may be wrong.',
      );
    await _open(tester, server);
    expect(find.text('Unread'), findsOneWidget);
    expect(find.text('phone, cloud'), findsOneWidget);
    expect(_colorOf(tester, 'Open'), _shades(tester).warning);
  });

  testWidgets('a locker that cannot lock says why', (tester) async {
    final server = FakeServer()
      ..health = healthJson(
        armed: false,
        checked: false,
        disarmed: true,
        timers: [
          {'name': 'a.timer', 'enabled': true, 'armed': true},
          {'name': 'b.timer', 'enabled': true, 'armed': false},
          {'name': 'c.timer', 'enabled': false, 'armed': false},
        ],
      );
    await _open(tester, server);
    for (final word in [
      'Disarmed',
      'Unchecked',
      '/state/DISARMED',
      'a.timer',
      'Unscheduled',
      'Disabled',
    ]) {
      expect(find.text(word), findsOneWidget, reason: word);
    }
    expect(find.byIcon(Icons.check), findsOneWidget);
  });

  testWidgets('the past shows each kind of decision', (tester) async {
    final server = FakeServer()
      ..decisions = decisionsJson([
        {
          'timestamp': '2027-01-01T17:45:07+00:00',
          'local_time': 'Jan 01, 18:45',
          'local_last_time': 'Jan 01, 19:15',
          'repeat_count': 3,
          'locked': false,
          'reason': 'workout_logged_today',
          'also': 'early_bird_window_active,weekly_minimum_met',
          'weekly_count': 5,
          'weekly_required': 5,
        },
        {'timestamp': 'then', 'locked': true, 'reason': 'enforced'},
        {'timestamp': 'later', 'locked': null, 'reason': 'heat_skip'},
      ]);
    await _open(tester, server);
    for (final word in [
      '3/3000',
      'Jan 01, 18:45',
      '×3 · Jan 01, 19:15',
      '+ Early, Weekly',
      '5/5',
      'then',
      'later',
      'Heat',
      '—',
    ]) {
      expect(find.text(word), findsOneWidget, reason: word);
    }
    expect(find.text('Locked'), findsNWidgets(2));
  });

  testWidgets('an error keeps the old facts and goes away again', (
    tester,
  ) async {
    final server = FakeServer();
    await _open(tester, server);
    server.broken = () => http.Response('no', 500);
    await tester.pump(pollEvery);
    await tester.pump();
    expect(find.text('HTTP 500'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    server.broken = null;
    await tester.pump(pollEvery);
    await tester.pump();
    expect(find.text('HTTP 500'), findsNothing);
  });

  testWidgets('no server and a strange answer have their own words', (
    tester,
  ) async {
    final server = FakeServer()
      ..broken = () => throw http.ClientException('refused');
    await _open(tester, server);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('Loading…'), findsNothing);
    server
      ..broken = null
      ..status = {'snapshot': null};
    await tester.pump(pollEvery);
    await tester.pump();
    expect(find.text('Unreadable'), findsOneWidget);
    expect(find.text('Health'), findsOneWidget);
  });

  testWidgets('a hidden page asks nothing, and a seen one at once', (
    tester,
  ) async {
    final server = FakeServer();
    await _open(tester, server);
    server.asked.clear();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(pollEvery * 3);
    expect(server.asked, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(server.asked, hasLength(3));
  });

  testWidgets('a narrow window cuts nothing off', (tester) async {
    final server = FakeServer()
      ..decisions = decisionsJson([
        {
          'timestamp': '2027-01-01T17:45:07.648273+00:00',
          'locked': false,
          'reason': 'early_bird_auto_upgraded',
        },
      ]);
    await _open(tester, server);
    tester.view.physicalSize = const Size(360, 1200);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
