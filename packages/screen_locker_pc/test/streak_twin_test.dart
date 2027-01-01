import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/earned/weekly_streak.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _file = 'code/extra_benefits_state.json';
const _ask = '''
from screen_locker._extra_benefits import *
from screen_locker._extra_benefits import current_streak
state = _c.EXTRA_BENEFITS_FILE
def look():
    return [current_streak(state), has_extended_early_bird(state),
            list(week_rewards(state))]
out([look(), process_week_transition(LOG, state), look(),
     process_week_transition(LOG, state)])
''';

void main() {
  test('the same streak for made-up weeks', () {
    final random = seeded(3);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    var rewards = 0;
    for (var round = 0; round < 40; round++) {
      // A Friday, or the Monday after it.
      final homes = TwinHomes(now: kTwinNow + pick([0, 3]) * 86400);
      final today = homes.ours.today();
      homes.seed('code/log.json', {
        for (var back = 0; back < 16; back++)
          if (random.nextInt(8) < 6)
            '${today - back}': [
              {
                'timestamp': '${today - back}T12:00:00+00:00',
                'workout_data': {'type': 'phone_verified'},
              },
            ],
      });
      if (random.nextInt(5) > 0) {
        homes.seed(_file, {
          'consecutive_5plus_weeks': random.nextInt(4),
          'last_processed_iso_week': pick(['2026-W52', '2026-W53', null]),
          if (random.nextBool())
            'extended_early_bird_iso_weeks': ['2026-W53', '2026-W50'],
          if (random.nextBool()) 'weekly_shutdown_bonus_hours': {'2026-W52': 1},
          if (random.nextBool()) 'another': 'é',
          if (random.nextBool())
            'week_rewards': {
              'iso_week': pick(['2026-W53', '2026-W52']),
              'messages': ['hi', 4],
            },
        });
      }
      final streak = WeeklyStreak(homes.ours);
      List<Object?> look() => [
        streak.streak,
        streak.isEarlyBirdLonger,
        streak.messages,
      ];
      final ours = [look(), streak.processWeek(), look(), streak.processWeek()];
      expect(asJson(ours), homes.python(_ask));
      homes.expectSame(_file);
      if ('$ours'.contains('streak')) rewards++;
    }
    expect(rewards, greaterThan(5));
  });

  test('the name of a week is that of its Thursday', () {
    expect(weekName(const Day(2027, 1, 3)), '2026-W53');
    expect(weekName(const Day(2027, 1, 4)), '2027-W01');
  });
}
