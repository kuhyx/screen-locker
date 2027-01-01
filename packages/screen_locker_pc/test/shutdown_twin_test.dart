import 'dart:io';
import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

/// More of them find rarer days: `TWIN_DAYS=500 dart test`.
final int _days = int.parse(Platform.environment['TWIN_DAYS'] ?? '40');

/// The files that the steps change.
const List<String> _files = [
  shutdownConf,
  'code/shutdown_base.json',
  'code/grace_floor.json',
  'code/log.json',
  'code/sync_tombstones.json',
  '.local/share/workout_locker/ledger.json',
];

const _markSick =
    'import sickdays; '
    'sickdays.add_sick_day(sickdays.today(), keep=())';

/// One whole day in Python: each step, and the files after it.
const _day =
    '''
$fakePcPython
from datetime import date
import logging
from screen_locker import _shutdown_base as base
from screen_locker._log_mixin import LogMixin
from screen_locker._shutdown import ShutdownMixin
from screen_locker._workout_credit import WorkoutCreditMixin
class App(LogMixin, WorkoutCreditMixin, ShutdownMixin):
    log_file = LOG
app = App()
state = _c.SHUTDOWN_BASE_FILE
def credit(data):
    app.workout_data = data
    paid = app._apply_workout_credit()
    return [paid.shutdown_adjusted, paid.extra_bonus_delta, paid.weekly_count,
            paid.already_counted_today, paid.moved_to]
def later():
    for path in sorted((_home / 'later').rglob('*.json')):
        target = _home / path.relative_to(_home / 'later')
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(path.read_bytes())
def sick():
    $_markSick
steps = {
    'reset': lambda _: base.reset_to_base_if_new_day(state, app, LOG),
    'again': lambda _: base.reset_to_base_if_new_day(
        state, app, LOG, again=True),
    'pay': lambda _: base.apply_flat_bonuses_if_new(state, app),
    'later': lambda _: later(),
    'sick': lambda _: sick(),
    'credit': credit,
}
seen = []
for name, data in json.loads((_home / 'steps.json').read_text()):
    answer = steps[name](data)
    files = {}
    for f in json.loads((_home / 'files.json').read_text()):
        files[f] = (_home / f).read_text() if (_home / f).exists() else None
    seen.append([name, answer, commands, files])
    commands = []
out(seen)
''';

/// A made-up day with everything that can move its shutdown.
class _MadeUpDay {
  new(int seed) : random = seeded(seed) {
    final moments = [
      kTwinNow,
      // A Wednesday at noon, and just after its midnight.
      1799233200.0,
      1799190120.0,
      // Before a sick day was like any other, and before the extras moved on.
      1797764400.0,
      1792670400.0,
    ];
    now = moments[random.nextInt(moments.length)];
    homes = TwinHomes(now: now);
    today = homes.ours.today();
  }

  final Random random;
  late final double now;
  late final TwinHomes homes;
  late final Day today;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool oneIn(int count) => random.nextInt(count) == 0;

  /// A moment on [day], and never later than now on the day of today.
  double momentOn(Day day) {
    final start = secondsOf(day.start);
    final end = day == today ? now : secondsOf(day.end);
    return start + (end - start) * random.nextDouble();
  }

  Map<String, Object?> _signed(Map<String, Object?> row) => {
    ...row,
    'hmac': homes.ours.integrity.sign(row),
  };

  Map<String, Object?> _credit(Earner gate, Day day, int place) {
    final at = momentOn(day);
    final row = _signed({
      'kind': 'credit',
      'entry_id': '${gate.name}:$day:$place',
      'day': '$day',
      'amount': 1,
      'detail': {
        'source': gate.name,
        'submitted_at': '$at',
        'ended_at': '$at',
        'completed_at': '$at',
        'bonus': pick(['1', '1', '0']),
        'anki_day': '$day',
        'minutes': pick([5, 20, 70]),
        'active_min': pick([5, 20, 70]),
      },
    });
    return oneIn(15) ? {...row, 'amount': 2} : row;
  }

  Map<String, Object?> _progress(Earner gate) => _signed({
    'kind': 'progress',
    'entry_id': 'progress:${gate.name}:$today',
    'day': '$today',
    'amount': 0,
    'detail': {
      'source': gate.progressSource ?? gate.name,
      'for_day': '$today',
      'done': '${random.nextInt(4)}',
      'target': '3',
    },
  });

  /// The ledgers of the morning, and under `later/` those of the evening.
  void _seedLedgers() {
    for (final gate in [leetcode, reading, anki, automation, tutor, cs2]) {
      if (oneIn(6)) continue;
      final rows = <Object?>[
        for (var i = random.nextInt(4); i > 0; i--)
          _credit(gate, today - 1 - random.nextInt(120), i),
        if (oneIn(3)) _progress(gate),
        if (oneIn(3)) _credit(gate, today, 10),
        if (oneIn(20)) 4,
      ];
      homes
        ..seed(gate.ledger!, oneIn(25) ? '{broken' : {'entries': rows})
        ..seed('later/${gate.ledger!}', {
          'entries': [
            ...rows,
            if (oneIn(2)) _progress(gate),
            for (var i = random.nextInt(3); i > 0; i--)
              _credit(gate, today, 20 + i),
          ],
        });
    }
  }

  void _seedFacts(String folder) {
    if (oneIn(2)) return;
    homes.seedSigned('$folder.local/share/screen_locker/gate_facts.json', {
      'devices': {
        'laptop': {
          'kind': 'gate_facts',
          'day': '$today',
          'gates': {
            for (final gate in ['leetcode', 'reading', 'cs2', 'tutor'])
              if (oneIn(2))
                gate: {
                  'answer': random.nextInt(3),
                  'first_credit': '${today - random.nextInt(60)}',
                  'done': random.nextInt(4),
                  'target': 3,
                },
          },
        },
      },
    });
  }

  void _seedState() {
    String time(int from) => '${from + random.nextInt(24) * 10}';
    final conf = [
      'MON_WED_MINUTES=${time(1080)}',
      'THU_SUN_MINUTES=${time(1080)}',
      if (oneIn(5)) 'MORNING_END_HOUR=5' else 'MORNING_END_MINUTES=330',
    ];
    homes.seed(shutdownConf, '${conf.join('\n')}\n');
    if (oneIn(12)) homes.seed(shutdownConf, 'MON_WED_HOUR=20\n');
    final day = pick([today, today - 1]);
    if (!oneIn(3)) {
      homes.seed('code/shutdown_base.json', {
        'last_reset_date': '$day',
        if (oneIn(3)) 'leetcode_bonus_date': '$day',
        if (oneIn(3)) 'reading_bonus_minutes': {'date': '$day', 'minutes': 20},
        if (oneIn(3)) 'cs2_bonus_units': {'date': '$day', 'units': 5},
      });
    }
    if (oneIn(2)) {
      homes.seed('code/grace_floor.json', {
        'date': '$day',
        'lift': pick([0, 30, 150]),
      });
    }
    if (oneIn(4)) {
      final declared = today - 2;
      final row = {
        'kind': 'rest_day',
        'day': '$today',
        'declared_on': '$declared',
        'declared_at': secondsOf(declared.start).toInt(),
      };
      homes.seed('code/rest_days.json', {
        'entries': [_signed(row)],
      });
    }
  }

  Map<String, Object?> _workout(int place) {
    final type = pick([
      'phone_verified',
      'pc_workout_verified',
      'runnerup_verified',
      'runnerup_verified',
      'manual_workout',
      'manual_workout',
      'heat_skip',
    ]);
    return {
      'type': type,
      if (!oneIn(4)) 'source': 'made up $place',
      if (oneIn(2)) 'activity_type': pick(['Walk', 'run']),
      if (type == 'manual_workout')
        'start_time': pick(['08:00', '09:30'])
      else if (type == 'runnerup_verified') ...{
        'started_at': momentOn(today),
        'workout_id': 'run:${random.nextInt(3)}',
      },
      if (oneIn(3)) 'completed_at': '${momentOn(today)}',
      if (oneIn(3)) 'sync_record_id': 'manual:${today}T08:00',
    };
  }

  /// The steps of the day, in a made-up order.
  List<(String, Map<String, Object?>?)> _steps() {
    final sick = random.nextInt(6);
    return [
      if (oneIn(2)) ('credit', _workout(0)),
      ('reset', null),
      if (oneIn(2)) ('pay', null),
      for (var i = random.nextInt(4); i > 0; i--) ('credit', _workout(i)),
      if (sick == 0) ('sick', null),
      ('later', null),
      ('pay', null),
      if (oneIn(2)) ('credit', _workout(9)),
      if (sick == 1) ('sick', null),
      ('pay', null),
      ('reset', null),
      if (oneIn(2)) ('again', null),
      ('pay', null),
    ];
  }

  /// Runs the day on both sides; returns the Dart side.
  Future<List<Object?>> compare() async {
    _seedState();
    _seedLedgers();
    _seedFacts('');
    _seedFacts('later/');
    final steps = _steps();
    homes
      ..seed('.local/share/screen_locker/.device_id', 'pc-of-the-tests')
      ..seed('files.json', _files)
      ..seed('steps.json', [
        for (final (name, data) in steps) [name, data],
      ]);
    final theirs = homes.python(_day)! as List<Object?>;
    final pc = FakePc(homes);
    final ours = <Object?>[];
    for (final (place, (name, data)) in steps.indexed) {
      final answer = await _take(pc, name, data);
      ours.add(
        asJson([
          name,
          answer,
          pc.commands,
          {for (final file in _files) file: _read(homes.ours, file)},
        ]),
      );
      pc.commands.clear();
      expect(
        ours[place],
        theirs[place],
        reason: 'step $place, $name, of $today\n${homes.warnings.join('\n')}',
      );
    }
    return ours;
  }

  static String? _read(LockerHome home, String name) {
    final file = File('${home.home}/$name');
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  Future<Object?> _take(
    FakePc pc,
    String name,
    Map<String, Object?>? data,
  ) async {
    switch (name) {
      case 'reset':
        return await pc.tonight.resetIfNewDay();
      case 'again':
        return await pc.tonight.resetIfNewDay(again: true);
      case 'pay':
        await pc.tonight.applyBonuses();
      case 'sick':
        homes.pythonOnOurs(_markSick);
      case 'later':
        final from = Directory('${homes.ours.home}/later');
        if (!from.existsSync()) return null;
        for (final file in from.listSync(recursive: true).whereType<File>()) {
          File('${homes.ours.home}${file.path.substring(from.path.length)}')
            ..createSync(recursive: true)
            ..writeAsBytesSync(file.readAsBytesSync());
        }
      case _:
        final paid = await pc.credit.add(data!);
        return [
          paid.isPaid,
          paid.extraMinutes,
          paid.weeklyCount,
          paid.wasCounted,
          paid.movedTo,
        ];
    }
    return null;
  }
}

void main() {
  final told = StringBuffer();
  for (var seed = 0; seed < _days; seed++) {
    test('the same shutdown after each step of a made-up day, $seed', () async {
      final day = _MadeUpDay(seed);
      expect(await day.compare(), isNotEmpty);
      told.writeAll([...day.homes.told, ...day.homes.warnings], '\n');
    });
  }

  test('the made-up days had every kind of step', () {
    for (final part in [
      'rest day)',
      '; sick day',
      'Sick day: shutdown',
      'LeetCode bonus: +20m',
      'Tutor bonus: ',
      'counts for 20',
      'Workout ledger: changed',
      'Deleted manual:',
      'was paid already',
      'state could not be checked',
      'has not all its values',
    ]) {
      expect('$told', contains(part));
    }
  });
}
