import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/days/relaxed_day.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

// Marks days through the real library, so both sides read a real pool.
const _mark = '''
from datetime import date
import sickdays, freedays
def sick(day, *keep):
    sickdays.add_sick_day(date.fromisoformat(day), keep=keep)
''';

const _penalty = '''
from screen_locker._weekly_check import is_relaxed_day
from screen_locker._workday_penalty import workday_penalty_today
out([workday_penalty_today(), is_relaxed_day()])
''';

/// Wednesday 2027-01-06, at noon in Warsaw.
const _wednesday = 1799233200.0;

void main() {
  group('the penalty of a missed alarm', () {
    Future<void> compare(
      Map<String, Object?> entry, {
      String sick = '',
      bool signed = true,
      List<bool>? expected,
    }) async {
      final homes = TwinHomes(now: _wednesday);
      const file = '.local/state/wake_alarm/workday_penalty.json';
      signed ? homes.seedSigned(file, entry) : homes.seed(file, entry);
      if (sick.isNotEmpty) {
        homes
          ..python('$_mark$sick')
          ..pythonOnOurs('$_mark$sick');
      }
      final day = RelaxedDay(homes.ours, DayPools(homes.ours));
      final ours = [await day.hasPenalty(), await day.isRelaxed()];
      expect(ours, homes.python(_penalty));
      if (expected != null) expect(ours, expected);
    }

    const entry = {'issued_date': '2027-01-06', 'penalty_date': '2027-01-06'};
    test('of today', () => compare(entry, expected: [true, false]));
    test('of another day', () => compare({'penalty_date': '2027-01-07'}));
    test(
      'without a signature',
      () => compare(entry, signed: false, expected: [false, true]),
    );
    test('of an old file', () => compare({'penalty_date': '2027-01-06'}));
    test(
      'with a bad date',
      () => compare({'issued_date': 4, 'penalty_date': '2027-01-06'}),
    );
    test(
      'on a sick day',
      () => compare(entry, sick: "sick('2027-01-06')", expected: [false, true]),
    );
    test(
      'on a sick day that keeps the alarm and the workout',
      () => compare(
        entry,
        sick: "sick('2027-01-06', 'alarm', 'workout')",
        expected: [true, false],
      ),
    );
    test(
      'on a sick day that keeps the alarm',
      () => compare(entry, sick: "sick('2027-01-06', 'alarm')"),
    );
  });

  group('the sick button', () {
    Future<void> compare(String before, {required bool ok}) async {
      final homes = TwinHomes(now: _wednesday)
        ..python('$_mark$before')
        ..pythonOnOurs('$_mark$before');
      final pools = DayPools(homes.ours);
      final result = await pools.markToday();
      const after = '''
from screen_locker._sick import (
    stands_down_workout, mark_today_sick, workout_standdown_dates)
import sickdays
def state():
    return [stands_down_workout(), sorted(map(str, workout_standdown_dates())),
            sorted(map(str, sickdays.kept_lockers(sickdays.today())))]
''';
      final theirs =
          homes.python('''
$after
done = mark_today_sick()
out([done.ok, done.message, state()])
''')!
              as List<Object?>;
      expect([result.ok, result.message], theirs.take(2));
      expect(result.ok, ok);
      expect(homes.pythonOnOurs('${after}out(state())'), theirs[2]);
      expect([
        await pools.workoutOff(),
        [for (final day in await pools.workoutOffDays()) '$day']..sort(),
      ], (theirs[2]! as List).take(2));
    }

    test('on a normal day', () => compare('', ok: true));
    test('on a sick day', () => compare("sick('2027-01-06')", ok: true));
    test(
      'on a sick day that keeps lockers',
      () => compare(
        "sick('2027-01-06', 'workout', 'alarm'); sick('2027-01-08', 'workout')",
        ok: true,
      ),
    );
    test(
      'on a free day',
      () => compare('freedays.mark(date(2027, 1, 6))', ok: false),
    );
    test('with a broken pool', () async {
      final homes = TwinHomes(now: _wednesday)
        ..seed('.local/share/sickdays/sick_days.json', '{broken');
      final pools = DayPools(homes.ours);
      expect((await pools.markToday()).ok, isFalse);
      expect(await pools.workoutOff(), isFalse);
      expect(
        homes.python('''
from screen_locker._sick import stands_down_workout, mark_today_sick
out([mark_today_sick().ok, stands_down_workout()])
'''),
        [false, false],
      );
    });
  });

  test('the sum of a day is the same for 400 made-up days', () {
    final random = seeded(2);
    final days = [
      for (var i = 0; i < 400; i++)
        [
          for (var n = random.nextInt(5); n > 0; n--)
            {
              'activity_id': ['a', 'b', 'c', '', null][random.nextInt(5)],
              'track_distance_m': random.nextDouble() * 3000,
              'moving_seconds': random.nextInt(60) * 15.0,
              'ended_at': random.nextInt(4) == 0
                  ? null
                  : 1799233200.0 + random.nextInt(5),
              'walking': random.nextBool(),
              'sport': random.nextInt(9),
            },
        ],
    ];
    final homes = TwinHomes()..seed('days.json', days);
    final theirs = homes.python('''
from dataclasses import asdict
from screen_locker._activity_day import activity_day, activity_shortfall
found = [activity_day(d) for d in json.loads((_home / 'days.json').read_text())]
out([[d.legs, d.metres, d.moving_seconds, d.completed_at, d.all_walks, d.sport,
      d.qualifies, d.message(), activity_shortfall(d)] for d in found])
''');
    expect(
      asJson([
        for (final day in days)
          if (ActivityDay.of([
                for (final each in day)
                  Activity(
                    id: each['activity_id'] as String?,
                    metres: each['track_distance_m']! as double,
                    movingSeconds: each['moving_seconds']! as double,
                    endedAt: each['ended_at'] as double?,
                    walking: each['walking']! as bool,
                    sport: each['sport']! as int,
                  ),
              ])
              case final sum)
            [
              sum.legs,
              sum.metres,
              sum.movingSeconds,
              sum.completedAt,
              sum.allWalks,
              sum.sport,
              sum.qualifies,
              sum.message,
              sum.shortfall,
            ],
      ]),
      theirs,
    );
  });

  test('a day starts at midnight of the local clock', () {
    expect(TwinHomes(now: 1799189999).ours.today(), const Day(2027, 1, 5));
    expect(TwinHomes(now: 1799190000).ours.today(), const Day(2027, 1, 6));
    expect(Platform.environment['TZ'], anyOf(isNull, isEmpty));
  });
}
