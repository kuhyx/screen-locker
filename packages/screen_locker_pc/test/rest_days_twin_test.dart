import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/signed/rest_days.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _read = '''
from screen_locker._rest_day import rest_day_declarations
out({str(d): t for d, t in rest_day_declarations().items()})
''';

String _declare(Day day) =>
    '''
from datetime import date
from screen_locker._rest_day import declare
result = declare(date.fromisoformat('$day'))
out([result.ok, result.reason])
''';

void main() {
  test('the same answers and the same files', () async {
    final homes = TwinHomes();
    final rest = RestDays(homes.ours);
    // 2027-01-01 is a Friday. Its week is 53 of 2026.
    const today = Day(2027, 1, 1);
    for (final ahead in [0, -1, 1, 1, 2, 9, 4, 5, 6, 365]) {
      final day = today + ahead;
      final result = await rest.declare(day);
      expect([result.ok, result.reason], homes.python(_declare(day)));
    }
    homes
      ..expectSame('code/rest_days.json')
      ..expectSame('.local/share/workout_locker/ledger.json');
    expect(rest.declarations(), hasLength(5));
  });

  test('the same days count in files that someone edited', () {
    final homes = TwinHomes();
    final random = seeded(5);
    Map<String, Object?> row(int at) {
      final day = const Day(2027, 1, 1) + random.nextInt(20);
      final entry = {
        'kind': random.nextInt(9) == 0 ? 'other' : 'rest_day',
        'day': random.nextInt(9) == 0 ? 'soon' : '$day',
        'declared_on': '${day - random.nextInt(3)}',
        'declared_at': 1798814745 + random.nextInt(4),
      };
      final signed = {...entry, 'hmac': homes.ours.integrity.sign(entry)};
      return random.nextInt(6) == 0 ? {...signed, 'day': '$day'} : signed;
    }

    for (var round = 0; round < 6; round++) {
      homes.seed('code/rest_days.json', {
        'entries': [for (var i = 0; i < 25; i++) row(i), 4, null],
      });
      final ours = {
        for (final MapEntry(key: day, value: at) in RestDays(
          homes.ours,
        ).declarations().entries)
          '$day': at,
      };
      expect(ours, homes.python(_read));
      expect(ours, isNotEmpty);
    }
  });

  test('a broken file holds no rest days and is not written over', () async {
    for (final text in ['{', '[]']) {
      final homes = TwinHomes()..seed('code/rest_days.json', text);
      final rest = RestDays(homes.ours);
      expect(rest.declarations(), isEmpty);
      final result = await rest.declare(const Day(2027, 1, 5));
      expect([
        result.ok,
        result.reason,
      ], homes.python(_declare(const Day(2027, 1, 5))));
      homes.expectSame('code/rest_days.json');
    }
  });

  test('the number of each week', () {
    final homes = TwinHomes();
    final ours = [
      for (var i = 0; i < 4000; i += 3) isoWeek(const Day(2020, 1, 1) + i),
    ];
    expect(
      ours,
      homes.python('''
from datetime import date, timedelta
first = date(2020, 1, 1)
out([(first + timedelta(i)).isocalendar()[1] for i in range(0, 4000, 3)])
'''),
    );
  });
}
