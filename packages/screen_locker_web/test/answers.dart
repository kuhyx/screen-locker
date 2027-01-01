/// Made-up answers of the server.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:screen_locker_web/src/answers.dart';
import 'package:screen_locker_web/src/status_api.dart';

Json statusJson({
  bool fired = false,
  String compliance = 'ok',
  Json? queue,
  bool? running,
  bool workout = true,
  bool degraded = false,
  String reason = 'Workout already logged today.',
}) => {
  'snapshot': {
    'week': {'counted_count': 4, 'minimum': 5},
    'lock_explanation': {
      'fired': fired,
      'stage': fired ? 'would_lock' : 'already_logged',
      'reason': reason,
      'sources_degraded': degraded,
    },
  },
  'compliance_state': compliance,
  'gaming': {'workout_today': workout},
  'queue_wait': queue,
  'locker_running': running,
};

Json healthJson({
  bool armed = true,
  bool checked = true,
  bool disarmed = false,
  List<Json> timers = const [],
}) => {
  'timers_checked': checked,
  'timers': timers,
  'armed': armed,
  'disarmed': disarmed,
  'disarm_marker': '/state/DISARMED',
  'log_age_seconds': 7200.5,
  'last_decision_age_seconds': null,
};

Json decisionsJson([List<Json> decisions = const []]) => {
  'total': 3000,
  'returned': decisions.length,
  'decisions': decisions,
};

/// A server whose answers a test can change.
class FakeServer {
  Json status = statusJson();
  Json health = healthJson();
  Json decisions = decisionsJson();

  /// What it does in place of an answer; null for a good one.
  http.Response Function()? broken;

  final List<String> asked = [];

  late final StatusApi api = StatusApi(
    MockClient((request) async {
      asked.add('${request.url}');
      final failing = broken;
      if (failing != null) return failing();
      final answer = switch (request.url.path) {
        '/api/status' => status,
        '/api/health' => health,
        '/api/decisions' => decisions,
        final other => throw StateError('Nobody serves $other'),
      };
      return http.Response.bytes(utf8.encode(jsonEncode(answer)), 200);
    }),
    Uri.parse('http://127.0.0.1:8770/'),
  );
}
