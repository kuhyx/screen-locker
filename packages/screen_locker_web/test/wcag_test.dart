// The status page holds WCAG 2.2 AAA: a good day, every warning, and no server.

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/status_page.dart';

import 'answers.dart';

Future<void> _check(WidgetTester tester, FakeServer server) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      home: StatusPage(api: server.api),
    ),
  );
  await tester.pump();
  await tester.pump();
  await expectWcagAaa(tester);
  await tester.pumpWidget(const SizedBox());
}

void main() {
  testWidgets('a good day holds WCAG AAA', (tester) async {
    await _check(tester, FakeServer());
  });

  testWidgets('every warning holds WCAG AAA', (tester) async {
    final server = FakeServer()
      ..status = statusJson(
        fired: true,
        compliance: 'block',
        workout: false,
        degraded: true,
        running: true,
        queue: {
          'blocked_by': ['diet-guard'],
          'elapsed_seconds': 300,
        },
      )
      ..health = healthJson(
        armed: false,
        disarmed: true,
        timers: [
          {'name': 'workout-locker.timer', 'enabled': true, 'armed': true},
          {'name': 'full-gate.timer', 'enabled': false, 'armed': false},
        ],
      )
      ..decisions = decisionsJson([
        {
          'local_time': '2026-12-31T08:00:00',
          'local_last_time': '2026-12-31T09:00:00',
          'locked': true,
          'reason': 'No workout today',
          'also': 'sick day refused',
          'weekly_count': 2,
          'weekly_required': 5,
          'repeat_count': 3,
        },
        {'local_time': '2026-12-30T08:00:00', 'reason': 'Skipped'},
      ]);
    await _check(tester, server);
  });

  testWidgets('unchecked timers and no server hold WCAG AAA', (tester) async {
    await _check(tester, FakeServer()..health = healthJson(checked: false));
    await _check(tester, FakeServer()..broken = () => http.Response('no', 500));
  });
}
