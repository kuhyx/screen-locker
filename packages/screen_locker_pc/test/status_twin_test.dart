import 'dart:convert';
import 'dart:io';

import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/status/health.dart';
import 'package:screen_locker_pc/src/status/snapshot.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

const _status =
    '''
$fakePcPython
from screen_locker import _status_data, _web_payload
_status_data.gather_status.__kwdefaults__['log_file'] = LOG
_web_payload.LOG_FILE = LOG
out(_web_payload.build_status_payload())
''';

const _health =
    '''
$fakePcPython
from screen_locker import _web_payload
_web_payload.LOG_FILE = LOG
os.utime(LOG, (_now - 90, _now - 90))
out(_web_payload.build_health_payload())
''';

StatusReader _readerOf(FakePc pc) => StatusReader(
  inputs: DecisionInputs(
    pc.homes.ours,
    lockdownStamp: File('${pc.homes.ours.home}/no-lockdown'),
  ),
  config: pc.tonight.config,
  target: pc.tonight.target,
  armed: ArmedState(pc.runFailing),
  degraded: DegradedSources(),
);

void _seedLog(TwinHomes homes, int seed) {
  final random = seeded(seed);
  final today = homes.ours.today();
  Map<String, Object?> entry(int place) {
    const types = [
      ...['phone_verified', 'runnerup_verified', 'manual_workout'],
      ...['early_bird', 'sick_day', 'heat_skip', 'relaxed_day_skip'],
    ];
    final row = {
      'timestamp': '2027-01-01T12:00:00+00:00',
      'workout_id': 'w$place${random.nextInt(3)}',
      'workout_data': {
        'type': types[random.nextInt(types.length)],
        if (random.nextBool()) 'source': 'source $place, é',
      },
    };
    return {...row, 'hmac': homes.ours.integrity.sign(row)};
  }

  homes
    ..seed(
      shutdownConf,
      seed == 1
          ? 'broken'
          : 'MON_WED_MINUTES=1260\nTHU_SUN_MINUTES=1290\n'
                'MORNING_END_MINUTES=330\n',
    )
    ..seed('code/log.json', {
      for (var back = 32; back >= 0; back--)
        if (random.nextInt(3) > 0)
          '${today - back}': [
            for (var i = random.nextInt(4); i > 0; i--) entry(i),
          ],
    })
    ..seed('code/extra_benefits_state.json', {
      'consecutive_5plus_weeks': seed,
      'extended_early_bird_iso_weeks': ['2026-W53'],
      'week_rewards': {
        'iso_week': '2026-W53',
        'messages': ['one', 'two'],
      },
    });
}

void main() {
  for (var seed = 0; seed < 8; seed++) {
    test('the status is that of Python, $seed', () async {
      final homes = TwinHomes(now: kTwinNow - seed * 86400);
      _seedLog(homes, seed);
      if (seed.isOdd) {
        homes.seed('.local/share/screen_locker/queue_state.json', {
          'blocked_by': ['wake_alarm'],
          'elapsed_seconds': 4.5,
        });
      }
      final ours = await _readerOf(FakePc(homes)).payload();
      expect(asJson(ours), homes.python(_status));
    });
  }

  for (final stamps in [
    <Map<String, Object?>>[],
    [
      {'timestamp': '2027-01-01T10:00:00+00:00', 'locked': false},
    ],
    [
      {
        'timestamp': '2027-01-01T10:00:00+00:00',
        'last_timestamp': '2027-01-01T14:00:00+00:00',
      },
    ],
    [
      {'timestamp': 'never'},
    ],
  ]) {
    test('the health is that of Python for the decisions $stamps', () async {
      final homes = TwinHomes()
        ..seed('code/log.json', const <String, Object?>{})
        ..seed(
          '.local/share/screen_locker/decisions.jsonl',
          stamps.map((row) => '${jsonEncode(row)}\n').join(),
        );
      homes.ours.log.setLastModifiedSync(
        homes.ours.clock().subtract(const Duration(seconds: 90)),
      );
      final ours = await healthPayload(
        homes.ours,
        ArmedState(FakePc(homes).runFailing),
        canAsk: false,
      );
      final theirs = homes.python(_health)! as Map<String, Object?>;
      // The folders differ, and Dart reads the time of a file in seconds.
      final age = ours.remove('log_age_seconds')! as double;
      expect(age, closeTo(theirs.remove('log_age_seconds')! as double, 1));
      for (final key in ['disarm_marker', 'log_file', 'decision_log_file']) {
        expect(
          (ours.remove(key)! as String).replaceFirst(homes.ours.home, ''),
          (theirs.remove(key)! as String).replaceFirst(homes.theirs, ''),
        );
      }
      expect(asJson(ours), theirs);
    });
  }

  test('a marker, or a timer that is off, is not armed', () async {
    final homes = TwinHomes()..seed('code/log.json', '{}');
    final armed = ArmedState(FakePc(homes).runFailing);
    final ours = await healthPayload(homes.ours, armed, canAsk: true);
    expect(ours['timers'], hasLength(3));
    expect(ours['armed'], isFalse);
  });
}
