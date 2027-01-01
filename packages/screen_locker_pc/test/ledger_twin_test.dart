import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/file_lock.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _ledger = '.local/share/workout_locker/ledger.json';
const _rows = '''
from screen_locker._workout_ledger import append_rows, credit_row, rest_row
days = json.loads((_home / 'days.json').read_text())
rows = [credit_row(d, e, i) for d, e in days.items() for i in range(len(e))]
plain = json.loads(json.dumps(rows))
out([plain, [append_rows([r]) for r in rows if r]])
''';

Entry _entry(Random random, int place) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  final type = pick([
    'runnerup_verified',
    'phone_verified',
    'pc_workout_verified',
    'manual_workout',
    'sick_day',
  ]);
  const times = <Object?>[
    1798800000,
    1798800000.5,
    '1798800123.25',
    '07:45',
    '7:5',
    '25:00',
    '2027-01-01T10:20:30',
    '2027-01-01T10:20:30+05:00',
    '2027-01-01',
    'soon',
    '',
    null,
    true,
    '.5',
    '1.',
    '1.2.3',
  ];
  return {
    if (random.nextInt(8) > 0) 'timestamp': pick(times),
    if (random.nextInt(5) > 0) 'workout_id': pick(['w$place', 'same', '', 7]),
    'workout_data': {
      'type': type,
      if (random.nextInt(3) == 0) 'completed_at': pick(times),
      if (random.nextInt(3) == 0) 'end_time': pick(times),
      if (random.nextInt(2) == 0) 'sync_record_id': pick([...times, 'w0']),
      if (random.nextInt(2) == 0) 'duration_minutes': pick([30, '41.5', 'x']),
    },
  };
}

void main() {
  for (var seed = 0; seed < 4; seed++) {
    test('the same rows for made-up days, $seed', () async {
      final random = seeded(seed);
      final homes = TwinHomes();
      final days = {
        for (var day = 0; day < 60; day++)
          '${const Day(2026, 11, 1) + day}': [
            for (var i = 0; i <= random.nextInt(4); i++) _entry(random, i),
          ],
      };
      homes.seed('days.json', days);
      final ledger = WorkoutLedger(homes.ours);
      final rows = [
        for (final MapEntry(key: day, value: entries) in days.entries)
          for (var i = 0; i < entries.length; i++)
            ledger.creditRow(day, entries, i),
      ];
      final plain = asJson(rows);
      final added = [
        for (final row in rows)
          if (row != null) await ledger.append([row]),
      ];
      expect([plain, added], homes.python(_rows));
      expect(added, contains(1));
      homes.expectSame(_ledger);
    });
  }

  test('a broken ledger is left alone', () async {
    for (final text in ['{', '[]', '{"entries": 4}']) {
      final homes = TwinHomes()..seed(_ledger, text);
      final ledger = WorkoutLedger(homes.ours);
      expect(
        await ledger.append([ledger.restRow(const Day(2027, 1, 3), 1)]),
        0,
      );
      expect(homes.ours.workoutLedger.readAsStringSync(), text);
      expect(homes.warnings, isNotEmpty);
    }
  });

  test('without a key nothing is written', () async {
    final homes = TwinHomes();
    final ledger = WorkoutLedger(homes.ours);
    for (final key in ['\n', null]) {
      final file = homes.ours.integrity.keyFile;
      key == null ? file.deleteSync() : file.writeAsStringSync(key);
      expect(
        await ledger.append([ledger.restRow(const Day(2027, 1, 3), 1)]),
        0,
      );
    }
    expect(homes.ours.workoutLedger.existsSync(), isFalse);
  });

  test('the lock file holds off Python, and Python holds off Dart', () async {
    final homes = TwinHomes();
    final state = File('${homes.ours.code}/state.json');
    const attempt = '''
import fcntl
with open(_home / 'code' / 'state.lock', 'a') as handle:
    try:
        fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        out('free')
    except BlockingIOError:
        out('held')
''';
    final held = await withFileLock(
      state,
      () async => homes.pythonOnOurs(attempt),
    );
    expect([held, homes.pythonOnOurs(attempt)], ['held', 'free']);

    const holder = '''
import fcntl, sys, time
handle = open(sys.argv[1], 'a')
fcntl.flock(handle, fcntl.LOCK_EX)
print('ready', flush=True)
time.sleep(0.5)
''';
    final python = await Process.start('/usr/bin/python3', [
      '-c',
      holder,
      '${homes.ours.code}/state.lock',
    ]);
    await python.stdout.first;
    final waited = Stopwatch()..start();
    await withFileLock(state, () async {});
    expect(waited.elapsedMilliseconds, greaterThan(300));
  });
}
