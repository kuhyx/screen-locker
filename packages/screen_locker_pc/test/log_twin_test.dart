import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _ask = '''
from datetime import datetime, UTC, date, timedelta
from screen_locker._log_io import load_workout_log
from screen_locker._weekly_check import (
    load_credited_log, count_weekly_workouts, count_day_credits)
from screen_locker._walk_supersede import superseded_manual_ids
files = sorted((_home / 'logs').iterdir())
answers = []
for f in files:
    everything = load_workout_log(f, include_superseded=True)
    weeks = [count_weekly_workouts(f, today=datetime(2026, 12, 14, 12, tzinfo=UTC)
             + timedelta(days=n)) for n in range(24)]
    answers.append({
        'all': everything, 'plain': load_workout_log(f),
        'credited': sorted(load_credited_log(f).items()), 'weeks': weeks,
        'gone': sorted(superseded_manual_ids(everything)),
        'credits': {d: count_day_credits(d, e) for d, e in everything.items()},
    })
out(answers)
''';

Object? _answer(File file) {
  final warnings = <String>[];
  final reader = LogFile(file, warn: warnings.add);
  final everything = reader.load(withSuperseded: true);
  final credited = reader.credited();
  return asJson({
    'all': everything,
    'plain': reader.load(),
    'credited': [
      for (final day in credited.keys.toList()..sort()) [day, credited[day]],
    ],
    'weeks': [
      for (var n = 0; n < 24; n++)
        countWeeklyWorkouts(
          credited,
          today: const Day(2026, 12, 14) + n,
          warn: warnings.add,
        ),
    ],
    'gone': WalkRule(warnings.add).supersededIds(everything).keys.toList()
      ..sort(),
    'credits': {
      for (final MapEntry(key: day, value: entries) in everything.entries)
        day: countDayCredits(day, entries),
    },
  });
}

Object? _randomEntry(Random random, String day, List<String> ids) {
  T pick<T>(List<T> of) => of[random.nextInt(of.length)];
  if (random.nextInt(25) == 0) return pick<Object?>([null, 3, 'x', <Object>[]]);
  final type = pick([
    'phone_verified',
    'pc_workout_verified',
    'runnerup_verified',
    'runnerup_verified',
    'manual_workout',
    'manual_workout',
    'relaxed_day_skip',
    'heat_skip',
    '',
  ]);
  final id = '$type:$day:${random.nextInt(4)}';
  ids.add(id);
  return {
    'timestamp': '${day}T12:00:00+00:00',
    if (random.nextInt(5) > 0)
      'workout_data': {
        'type': type,
        if (random.nextBool())
          'activity_type': pick<Object?>(['Walk', 'long WALKING', 'run', null]),
        if (random.nextInt(3) == 0) 'sync_record_id': pick(ids),
        if (random.nextBool())
          'start_time': pick<Object?>([
            '08:00',
            '23:50',
            '${day}T00:10:00+01:00',
            '2026-12-22T23:30:00+00:00',
            7,
            null,
          ]),
        if (random.nextBool())
          'started_at': pick<Object?>([
            1798000000,
            1797980000.5,
            '2026-12-23T22:30:00Z',
            true,
            'bad',
          ]),
      }
    else if (random.nextBool())
      'workout_data': pick<Object?>([null, 'text', 4]),
    if (random.nextInt(4) > 0) 'workout_id': pick<Object?>([id, id, id, 5, '']),
  };
}

Map<String, Object?> _randomLog(Random random) {
  final ids = <String>[];
  final log = <String, Object?>{};
  for (var n = random.nextInt(14); n > 0; n--) {
    final day = random.nextInt(20) == 0
        ? ['2026-13-40', 'x', '20261225', '2026-12-5'][random.nextInt(4)]
        : '${const Day(2026, 12, 16) + random.nextInt(20)}';
    final entries = [
      for (var i = random.nextInt(5); i >= 0; i--)
        _randomEntry(random, day, ids),
    ];
    log[day] = random.nextInt(8) == 0 ? entries.first : entries;
  }
  return log;
}

void main() {
  test('300 made-up logs give the same workouts in Dart and Python', () {
    final homes = TwinHomes();
    final random = seeded(1);
    for (var i = 0; i < 300; i++) {
      homes.seed('logs/${'$i'.padLeft(3, '0')}.json', _randomLog(random));
    }
    homes
      ..seed('logs/a_broken.json', '{"2026-12-24": [')
      ..seed('logs/b_list.json', [1, 2]);
    _compare(homes);
  });

  test('a copy of the real log gives the same workouts', () {
    final home = Platform.environment['HOME']!;
    final real = File('$home/src/screen-locker/screen_locker/log.json');
    if (!real.existsSync()) return markTestSkipped('no real log here');
    final homes = TwinHomes()..seed('logs/real.json', real.readAsStringSync());
    _compare(homes);
  });
}

void _compare(TwinHomes homes) {
  final files = Directory('${homes.ours.home}/logs').listSync().cast<File>()
    ..sort((a, b) => a.path.compareTo(b.path));
  final theirs = homes.python(_ask)! as List<Object?>;
  expect(theirs, hasLength(files.length));
  for (final (i, file) in files.indexed) {
    expect(_answer(file), theirs[i], reason: file.readAsStringSync());
  }
}
