import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/days/relaxed_day.dart';
import 'package:screen_locker_pc/src/decision/lock_decision.dart';
import 'package:screen_locker_pc/src/decision/queue_state.dart';
import 'package:screen_locker_pc/src/decision/today_state.dart';
import 'package:screen_locker_pc/src/decision/trail.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

const _trail = '.local/share/screen_locker/decisions.jsonl';
const _queue = '.local/share/screen_locker/queue_state.json';

const _today = '''
from screen_locker import _compliance_predicates as p
from screen_locker import _early_bird, _weekly_check as w
from screen_locker._auto_upgrade import AutoUpgradeMixin
from screen_locker._log_mixin import LogMixin
class App(AutoUpgradeMixin, LogMixin):
    log_file = LOG
marker = _c.EARLY_BIRD_PENDING_FILE
before = p.is_early_bird_pending(marker)
_early_bird.EarlyBirdMixin()._save_early_bird_pending()
out([p.has_logged_today(LOG), App()._phone_workout_logged_today(),
     p.is_relaxed_day_skipped_today(LOG), w.count_weekly_workouts(LOG),
     w.has_weekly_minimum(LOG), p.is_phone_due(LOG), before,
     p.is_early_bird_pending(marker)])
''';

void main() {
  test('the same facts about made-up days', () async {
    final random = seeded(7);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    final seen = <String>{};
    for (var round = 0; round < 40; round++) {
      final homes = TwinHomes(
        now: pick([kTwinNow, kTwinNow + 420, 1799233200.0, 1799233680.0]),
      );
      final today = homes.ours.today();
      Map<String, Object?> entry(String day) {
        final plain = {
          'timestamp': '${day}T10:00:00+00:00',
          'workout_data': {
            'type': pick([
              'phone_verified',
              'runnerup_verified',
              'manual_workout',
              'relaxed_day_skip',
            ]),
          },
        };
        return switch (random.nextInt(5)) {
          0 => plain,
          1 => {...plain, 'hmac': 'bad'},
          _ => {...plain, 'hmac': homes.ours.integrity.sign(plain)},
        };
      }

      homes.seed('code/log.json', {
        for (var back = 0; back < 7; back++)
          if (random.nextInt(3) > 0)
            '${today - back}': [
              for (var i = random.nextInt(2); i >= 0; i--)
                entry('${today - back}'),
            ],
      });
      final marker = {'date': '${today - random.nextInt(2)}'};
      if (random.nextBool()) {
        random.nextInt(4) == 0
            ? homes.seed('code/early_bird_pending.json', marker)
            : homes.seedSigned('code/early_bird_pending.json', marker);
      }
      final state = TodayState(RelaxedDay(homes.ours, DayPools(homes.ours)));
      final before = state.isEarlyBirdPending;
      state.savePending();
      final ours = [
        state.hasWorkout,
        state.hasPhoneWorkout,
        state.isRelaxedSkipped,
        state.weeklyCount,
        state.hasWeeklyMinimum,
        await state.isPhoneDue(),
        before,
        state.isEarlyBirdPending,
      ];
      expect(ours, homes.python(_today), reason: '$round');
      homes.expectSame('code/early_bird_pending.json');
      seen.addAll([for (final (place, fact) in ours.indexed) '$place $fact']);
    }
    for (final place in [0, 1, 2, 4, 5, 6]) {
      expect(seen, containsAll(['$place true', '$place false']));
    }
  });

  test('the same trail and the same wait', () async {
    final homes = TwinHomes()
      ..seed(_trail, '{"reason": "old"}\n\nbroken\n[1]\n')
      ..python('''
$fakePcPython
from screen_locker._decision_log import *
from screen_locker import _decision_log as log
from screen_locker import _queue_state as queue
one = LockDecision(True, 'enforced', "it's so", 2, 5,
                   {'also': 'a,b', 'x': None, 'y': True, 'z': 1.5})
for _ in range(3): record_decision(one)
record_decision(LockDecision(False, 'sick_day'))
log.record_no_decision('sync-only')
queue.publish_queue_wait(('wake_alarm', 'é'), 12.345)
for _ in range(2): log.record_no_decision('status')
log.record_run_aborted('no_display', 'none „here”')
''');
    final recorder = DecisionRecorder(
      homes.ours,
      ArmedState(FakePc(homes).runFailing),
    );
    const one = LockDecision(
      locked: true,
      reason: 'enforced',
      detail: "it's so",
      week: (count: 2, required: 5),
      extra: {'also': 'a,b', 'x': null, 'y': true, 'z': 1.5},
    );
    for (var i = 0; i < 3; i++) {
      recorder.decided(one);
    }
    expect(
      homes.told.last,
      '''
DECISION lock=yes reason=enforced weekly=2/5 also=a,b x=None y=True z=1.5 detail="it's so"''',
    );
    recorder.decided(const LockDecision(locked: false, reason: 'sick_day'));
    await recorder.noDecision('sync-only');
    QueueState(homes.ours).publish(['wake_alarm', 'é'], 12.345);
    for (var i = 0; i < 2; i++) {
      await recorder.noDecision('status');
    }
    recorder.aborted('no_display', 'none „here”');
    homes
      ..expectSame(_trail)
      ..expectSame(_queue);
    final trail = DecisionTrail(homes.ours);
    expect(trail.read(), hasLength(6));
    expect(trail.read()[1]['repeat_count'], 3);

    homes.ours.decisions.writeAsStringSync('{"reason": "old"}\n' * 3005);
    recorder.decided(one);
    expect(trail.read(), hasLength(maxDecisions));
    QueueState(homes.ours).publish([], 0);
    expect(QueueState(homes.ours).read(), isNull);
  });
}
