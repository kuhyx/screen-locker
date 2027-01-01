import 'dart:async';
import 'dart:io';

import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/checks/hold.dart';
import 'package:screen_locker_pc/src/checks/morning.dart';
import 'package:screen_locker_pc/src/checks/temperature.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

/// 2027-01-01 at 09:00 in Warsaw.
const _nine = 1798790400.0;

void main() {
  group('the skip of the morning', () {
    const file = '.local/state/wake_alarm/morning_session.json';
    const day = {'date': '2027-01-01', 'outcome': 'completed'};
    const soon = '2027-01-01T11:00:00+01:00';
    const late = '2027-01-01T17:30:00+01:00';
    const past = '2027-01-01T08:00:00+01:00';
    final cases = <String, (Map<String, Object?>, bool)>{
      'for every gate': ({...day, 'exempt_until': soon}, true),
      'for this lock': (
        {...day, 'exempt_until': past, 'workout_exempt_until': late},
        true,
      ),
      'for both': (
        {...day, 'exempt_until': soon, 'workout_exempt_until': late},
        true,
      ),
      'that is over': (
        {...day, 'exempt_until': past, 'workout_exempt_until': past},
        false,
      ),
      'without a zone': (
        {...day, 'workout_exempt_until': '2027-01-01T17:30:00'},
        false,
      ),
      'that is not a time': ({...day, 'workout_exempt_until': 5}, false),
      'of yesterday': (
        {'date': '2026-12-31', 'outcome': 'x', 'workout_exempt_until': late},
        false,
      ),
    };
    for (final MapEntry(key: name, value: (entry, skips)) in cases.entries) {
      for (final signed in [true, false]) {
        test('$name, ${signed ? 'signed' : 'not signed'}', () async {
          final homes = TwinHomes(now: _nine);
          signed ? homes.seedSigned(file, entry) : homes.seed(file, entry);
          final skip = await Morning(homes.ours).skip(wait: false);
          expect(
            skip == null
                ? null
                : [skip.outcome, skip.exemptUntil.millisecondsSinceEpoch],
            homes.python('''
from screen_locker._morning_session import morning_skip_today
skip = morning_skip_today(wait=False)
out(skip and [skip.outcome, int(skip.exempt_until.timestamp() * 1000)])
'''),
          );
          expect(skip != null, signed && skips);
        });
      }
    }

    test('it waits for a late file only when asked', () async {
      final homes = TwinHomes(now: _nine);
      var naps = 0;
      final morning = Morning(
        homes.ours,
        sleep: (_) async {
          if (++naps == 3) {
            homes.seedSigned(file, {...day, 'workout_exempt_until': late});
          }
        },
      );
      expect(await morning.hasSkip(), isFalse);
      expect(naps, 0);
      expect(await morning.skip(wait: true), isNotNull);
      expect(naps, 3);
    });
  });

  test('a test hold, and a file that is broken', () {
    const file = '.local/share/holds/holds.json';
    const python = '''
from screen_locker._hold import workout_hold_active
out(workout_hold_active())
''';
    const add = '''
from datetime import datetime, timedelta
import holds
start = datetime.now().astimezone().replace(second=0, microsecond=0)
holds.add(start + timedelta(minutes=40), start + timedelta(hours=2), 'a proctored test of the twin')
''';
    for (final (now, active) in [(_nine, false), (_nine + 3600, true)]) {
      final homes = TwinHomes(now: now);
      for (final home in [homes.ours, homes.homeAt(homes.theirs)]) {
        final before = TwinHomes(now: _nine)..python(add);
        File('${before.theirs}/$file').copySync(
          (File('${home.home}/$file')..createSync(recursive: true)).path,
        );
      }
      expect(workoutHoldActive(homes.ours), active);
      expect(homes.python(python), active);
    }
    final homes = TwinHomes()..seed(file, '{');
    expect(workoutHoldActive(homes.ours), isFalse);
    expect(homes.python(python), isFalse);
    expect(homes.warnings, isNotEmpty);
  });

  group('what systemd says', () {
    for (final (name, answers) in [
      (
        'all armed',
        {
          'is-enabled': (0, 'enabled\n'),
          'is-active': (0, 'active\n'),
          'list-timers': (
            0,
            'Fri 2027 5min workout-locker.timer workout-locker.service\n'
                'Sat 2027 9h early-bird-workout-check.timer x.service\n',
          ),
        },
      ),
      (
        'one timer without a next run',
        {
          'is-enabled': (0, 'enabled\n'),
          'is-active': (3, 'inactive\n'),
          'list-timers': (
            0,
            'n/a n/a workout-locker.timer workout-locker.service\n'
                'Sat 2027 9h early-bird-workout-check.timer x.service\n',
          ),
        },
      ),
      ('no answer', <String, (int, String)>{}),
      ('disabled', {'is-enabled': (1, 'disabled\n'), 'list-timers': (0, '')}),
    ]) {
      test(name, () async {
        final armed = ArmedState((command, {limit = Duration.zero}) async {
          final (code, out) = answers[command[2]] ?? (1, '');
          return (code: code, out: out, err: '');
        });
        final table = [
          for (final MapEntry(key: verb, value: (code, text))
              in answers.entries)
            [verb, code, text],
        ];
        final homes = TwinHomes()..seed('answers.json', table);
        final states = await armed.states();
        expect(
          [
            await armed.lockerActive(),
            for (final state in states) [state.armed, state.describe()],
          ],
          homes.python('''
from screen_locker import _armed_state as a
table = {v: (c, t) for v, c, t in json.loads((_home / 'answers.json').read_text())}
a._run = lambda args: table.get(args[2], (1, ''))
out([a.locker_unit_active(), *[[s.armed, s.describe()] for s in a.collect_states()]])
'''),
        );
        expect(states.every((state) => state.armed), name == 'all armed');
      });
    }
  });

  group('a program', () {
    test('that runs, fails, is missing or hangs', () async {
      final homes = TwinHomes();
      final run = commandsOf(homes.ours);
      expect(await run(['sh', '-c', 'echo a; echo b >&2; exit 3']), (
        code: 3,
        out: 'a\n',
        err: 'b\n',
      ));
      expect(homes.warnings, isEmpty);
      expect((await run(['/no/such/program'])).code, isNull);
      final clock = Stopwatch()..start();
      final hung = await run([
        'sh',
        '-c',
        'sleep 20 & sleep 20',
      ], limit: const Duration(milliseconds: 200));
      expect(hung.code, isNull);
      expect(clock.elapsedMilliseconds, lessThan(3000));
      expect(homes.warnings, hasLength(2));
    });
  });

  group('the temperature', () {
    late HttpServer server;
    final warnings = <String>[];
    setUp(() async {
      server = await HttpServer.bind('127.0.0.1', 0);
      warnings.clear();
    });
    tearDown(() => server.close(force: true));

    Future<TemperatureCheck> ask(FutureOr<(int, String)> Function() say) {
      server.listen((request) async {
        final (status, text) = await say();
        request.response
          ..statusCode = status
          ..write(text);
        await request.response.close();
      });
      return fetchTemperature(
        Uri.parse('http://127.0.0.1:${server.port}/'),
        warn: warnings.add,
        limit: const Duration(milliseconds: 500),
      );
    }

    const hot = '{"current_condition": [{"temp_C": "34"}]}';
    test('is read', () async {
      expect(await ask(() => (200, hot)), (celsius: 34.0, timedOut: false));
      expect(warnings, isEmpty);
    });
    for (final (status, text) in [
      (500, hot),
      (200, '{'),
      (200, '{"current_condition": []}'),
      (200, '{"current_condition": [{"temp_C": "hot"}]}'),
    ]) {
      test('is not known after $status $text', () async {
        expect(await ask(() => (status, text)), (
          celsius: null,
          timedOut: false,
        ));
        expect(warnings, hasLength(1));
      });
    }
    test('is not waited for', () async {
      final never = Completer<(int, String)>();
      expect(await ask(() => never.future), (celsius: null, timedOut: true));
      expect(warnings, hasLength(1));
    });
  });
}
