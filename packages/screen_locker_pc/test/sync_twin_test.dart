import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/sync/session_ingest.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _union = '''
from screen_locker._sync_records import (merge_device_texts, _manual_records,
    _session_records, _run_records)
texts = json.loads((_home / 'texts.json').read_text())
def ask(extract):
    union = merge_device_texts([tuple(t) for t in texts], extract, 'x')
    return [[i, p, h.to_str()] for i, (p, h) in union.items()]
out([ask(_manual_records), ask(_session_records), ask(_run_records)])
''';

const _ingest = '''
from screen_locker._session_sync import ingest_session_records
records = json.loads((_home / 'records.json').read_text())
paid = []
done = ingest_session_records(LOG, [tuple(r) for r in records],
    on_ingested=lambda entry, before: paid.append([entry, before]))
out([done, paid])
''';

/// The text of one device log; now and then a broken one.
String _deviceLog(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  if (random.nextInt(8) == 0) {
    return pick(['', '[]', '{', '{"a": 1}', '{"a": {"id": "a"}}', 'null']);
  }
  String stamp() =>
      '2026-12-3${random.nextInt(2)}T10:00:0${random.nextInt(4)}.000Z-'
      '000${random.nextInt(3)}-${pick(['pc', 'phone'])}';
  return jsonEncode({
    for (var i = 0; i < 6; i++)
      'row$i': {
        'id': 'r${random.nextInt(9)}',
        'fields': {
          if (random.nextInt(12) > 0)
            'payload': [
              pick<Object?>([
                {'kind': 'manual_workout', 'n': random.nextInt(100)},
                {'kind': 'runnerup_verified', 'n': random.nextInt(100)},
                {'exercises': <Object?>[], 'n': random.nextInt(100)},
                {'exercises': 'none', 'kind': 'x'},
                'text',
                null,
              ]),
              if (random.nextInt(90) == 0) 'no clock' else stamp(),
            ],
        },
        'deleted': pick<Object?>([false, false, false, false, 0, true, 1]),
        if (random.nextBool()) 'deleted_hlc': pick([null, stamp()]),
      },
  });
}

Payload _session(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  return {
    if (random.nextInt(15) > 0)
      'date': pick<Object?>([
        for (var day = 20; day < 31; day++) '2026-12-$day',
        if (random.nextInt(4) == 0) ...[null, '', 7],
      ]),
    if (random.nextInt(15) > 0)
      'exercises': random.nextInt(10) == 0
          ? pick<Object?>([<Object?>[], 'many', null])
          : ['squat'],
    if (random.nextInt(10) > 0)
      'duration_seconds': pick<Object?>([
        ...[0, 1499, 1499.99, 1500, 1530, 1590, 2130.0, 4321.5, 7020],
        ...['1800', null, true, -60],
      ]),
    if (random.nextInt(10) > 0) 'workout_type': pick<Object?>(['A', 'B', null]),
    if (random.nextInt(10) > 0) 'succeeded': pick<Object?>([true, false, 1]),
    if (random.nextInt(4) > 0)
      'start_time': pick<Object?>(['2026-12-20T10:00:00', 1798800000, null]),
  };
}

void main() {
  for (var seed = 0; seed < 5; seed++) {
    test('the same union of made-up devices, $seed', () {
      final random = seeded(seed);
      final homes = TwinHomes();
      final found = <int>[];
      for (var round = 0; round < 6; round++) {
        final texts = [
          for (var i = 0; i < 4; i++) ('devices/d$i', _deviceLog(random)),
        ];
        homes.seed('texts.json', [
          for (final (path, text) in texts) [path, text],
        ]);
        final ours = [
          for (final wanted in [
            isManualPayload,
            isSessionPayload,
            isRunPayload,
          ])
            [
              for (final MapEntry(key: id, value: (payload, stamp))
                  in unionOfDevices(homes.ours, texts, wanted, 'x').entries)
                [id, payload, stamp.toStr()],
            ],
        ];
        found.add(ours.expand((kind) => kind).length);
        expect(asJson(ours), homes.python(_union), reason: '$texts');
      }
      expect(found.sum, greaterThan(8));
    });

    test('the same log after made-up sessions, $seed', () async {
      final random = seeded(seed + 100);
      final homes = TwinHomes();
      final records = [for (var i = 0; i < 40; i++) ('s$i', _session(random))];
      homes.seed('records.json', [
        for (final (id, payload) in records) [id, payload],
      ]);
      final paid = <Object?>[];
      final done = await SessionIngest(homes.ours).ingest(
        records,
        onIngested: (entry, before) async => paid.add([entry, before]),
      );
      expect(asJson([done, paid]), homes.python(_ingest));
      expect(done, isNotEmpty);
      expect(homes.warnings, isNotEmpty);
      homes
        ..expectSame('code/log.json')
        ..expectSame('.local/share/workout_locker/ledger.json');
    });
  }

  test('no message tells the hidden length', () {
    for (var seconds = 0; seconds < acceptedMinutes * 60; seconds += 7) {
      final (:counts, :reason) = checkSession({
        'exercises': ['squat'],
        'duration_seconds': seconds,
      });
      expect(counts, isFalse);
      expect(reason, isNot(contains('$acceptedMinutes')));
    }
  });

  test('a day of a session is one that the calendar has', () {
    expect(sessionDay({'date': '2027-02-30'}), isNull);
    expect(sessionDay({'date': '2027-02-28'}), const Day(2027, 2, 28));
  });
}
