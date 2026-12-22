@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/services/extra_rollover.dart';

/// Shared with `screen_locker/tests/test_extra_rollover_fixture.py`, so the
/// phone and the PC cannot drift apart on which day a workout counts for.
final _fixture =
    jsonDecode(
          File(
            '../../screen_locker/tests/fixtures/extra_rollover.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

Map<String, dynamic> _manual(String day, String start, [String? end]) => {
  'kind': 'manual_workout',
  'date': day,
  'start_time': start,
  'end_time': ?end,
};

ExtraRollover _of(List<Map<String, dynamic>> payloads) =>
    ExtraRollover.of(payloads, DateTime(2027, 1, 20, 9));

void main() {
  test('matches the locker on the shared fixture', () {
    final result = ExtraRollover.of(
      (_fixture['payloads'] as List).cast(),
      DateTime.parse(_fixture['today'] as String),
    );
    expect(result.countedDays.toList()..sort(), _fixture['counted_days']);
    for (final m in (_fixture['moved'] as List).cast<Map<String, dynamic>>()) {
      final slot = creditSlot({...m, 'kind': 'manual_workout'});
      expect(result.movedTo(m['date'] as String, slot), m['to']);
    }
    expect(result.movedTo('2026-12-22', kSessionSlot), isNull);
  });

  test('an extra crosses month and year ends', () {
    final result = _of([
      _manual('2026-12-31', '10:00'),
      _manual('2026-12-31', '18:00'),
    ]);
    expect(result.countedDays, {'2026-12-31', '2027-01-01'});
  });

  test('the workout that ended later is the extra, whatever the order', () {
    final result = _of([
      _manual('2027-01-11', '18:00', '19:00'),
      {
        'kind': 'runnerup_verified',
        'date': '2027-01-11',
        'completed_at': DateTime(2027, 1, 11, 8).millisecondsSinceEpoch / 1000,
      },
    ]);
    expect(result.movedTo('2027-01-11', 'runnerup_verified'), isNull);
    expect(result.movedTo('2027-01-11', 'manual_workout:18:00'), '2027-01-12');
  });

  test('plans, stubs, config records and bad dates count for nothing', () {
    final result = _of([
      _manual('2027-01-21', '10:00'),
      {'kind': 'manual_workout', 'date': '2027-01-11'},
      {'kind': 'manual_budget', 'date': '2027-01-11'},
      {'kind': 'runnerup_verified'},
      {'date': '2027-01-11', 'exercises': <Object>[], 'duration_seconds': 9000},
    ]);
    expect(result.countedDays, isEmpty);
  });

  test('a second run of a day moves on its own', () {
    final first = DateTime(2026, 12, 22, 2, 33);
    final second = DateTime(2026, 12, 22, 20, 31);
    num endOf(DateTime t) => t.millisecondsSinceEpoch / 1000 + 3000;
    final result = ExtraRollover.of([
      {
        'kind': 'runnerup_verified',
        'date': '2026-12-22',
        'completed_at': endOf(first),
      },
      {
        'kind': 'runnerup_verified',
        'date': '2026-12-22',
        'completed_at': endOf(second),
        'workout_id': 'runnerup_verified:2026-12-22#1',
      },
    ], DateTime(2026, 12, 22));
    expect(result.runMovedTo(first), isNull);
    expect(result.runMovedTo(second), '2026-12-23');
    expect(result.countedDays, {'2026-12-22', '2026-12-23'});
  });
}
