import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/signed/gate_facts.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const _file = '.local/share/screen_locker/gate_facts.json';
const _gates = ['leetcode', 'reading', 'cs2', 'tutor'];

const _ask = '''
from datetime import date
import earned_time
from screen_locker import _gate_facts as g
key = _c.HMAC_KEY_FILE
day = date(2027, 1, 1)
answers = []
for name in ['leetcode', 'reading', 'cs2', 'tutor']:
    for own in (None, earned_time.Progress(1, 3)):
        best = g.better_progress(name, day, key, own)
        answers.append(best and [best.done, best.target])
    for own in (None, date(2026, 11, 5)):
        first = g.earliest_credit(name, day, key, own)
        answers.append(first and str(first))
    answers.append(int(g.shared_units(name, day, key)))
out(answers)
''';

List<Object?> _answers(TwinHomes homes) {
  const day = Day(2027, 1, 1);
  final facts = GateFacts(homes.ours);
  return [
    for (final gate in _gates) ...[
      for (final own in [null, (done: 1, target: 3)])
        switch (facts.betterProgress(gate, day, own)) {
          null => null,
          final best => [best.done, best.target],
        },
      for (final own in [null, const Day(2026, 11, 5)])
        facts.earliestCredit(gate, day, own)?.toString(),
      facts.units(gate, day),
    ],
  ];
}

void main() {
  test('the same answers for made-up results, good and bad', () {
    final random = seeded(11);
    T pick<T>(List<T> from) => from[random.nextInt(from.length)];
    Object? fact() => random.nextInt(25) == 0
        ? pick([null, 3, 'x'])
        : {
            'answer': pick(<Object?>[0, 1, 2, -1, 1.0, true, '2', null]),
            if (random.nextInt(2) == 0)
              'first_credit': pick<Object?>([
                '2026-10-02',
                '2027-01-01',
                '2027-02-01',
                null,
                if (random.nextInt(8) == 0) 'never',
              ]),
            if (random.nextInt(3) > 0) 'done': pick<Object?>([0, 1, 2, 5]),
            if (random.nextInt(3) > 0) 'target': pick<Object?>([0, 2, 3, '3']),
          };
    Object? device() => {
      'kind': random.nextInt(12) == 0 ? 'other' : 'gate_facts',
      if (random.nextInt(12) > 0)
        'day': pick(['2027-01-01', '2027-01-01', '2026-12-31']),
      'gates': {
        for (final gate in _gates)
          if (random.nextInt(4) > 0) gate: fact(),
      },
    };
    for (var round = 0; round < 25; round++) {
      final homes = TwinHomes()
        ..seedSigned(_file, {
          'devices': {for (var i = 0; i < 3; i++) 'pc$i': device()},
        });
      expect(_answers(homes), homes.python(_ask));
    }
  });

  test('a file that is broken or not signed counts for nothing', () {
    final nothing = _answers(TwinHomes());
    const good = {
      'devices': {
        'a': {
          'kind': 'gate_facts',
          'day': '2027-01-01',
          'gates': {
            'cs2': {'answer': 2},
          },
        },
      },
    };
    expect(_answers(TwinHomes()..seedSigned(_file, good)), isNot(nothing));
    for (final text in <Object>[good, '{', '[]']) {
      final homes = TwinHomes()..seed(_file, text);
      expect(_answers(homes), nothing);
      expect(homes.python(_ask), nothing);
      expect(homes.warnings, isNotEmpty);
    }
  });

  test('the same file, and the same facts back', () {
    final homes = TwinHomes();
    final devices = {
      'pc-é': const DeviceFacts(
        day: Day(2027, 1, 1),
        gates: {
          'cs2': Fact(answer: 1, firstCredit: Day(2026, 9, 1)),
          'tutor': Fact(progress: (done: 2, target: 5)),
        },
      ),
      'other': const DeviceFacts(day: Day(2026, 12, 31), gates: {}),
    };
    expect(GateFacts(homes.ours).save(devices), isTrue);
    homes
      ..python('''
from datetime import date
from earned_time import Progress
from screen_locker._gate_facts import DeviceFacts, Fact, save
save({
    'pc-é': DeviceFacts(date(2027, 1, 1), {
        'cs2': Fact(1, date(2026, 9, 1)),
        'tutor': Fact(progress=Progress(2, 5)),
    }),
    'other': DeviceFacts(date(2026, 12, 31), {}),
}, _c.HMAC_KEY_FILE)
''')
      ..expectSame(_file);
    final back = GateFacts(homes.ours).load();
    expect(
      asJson({for (final MapEntry(:key, :value) in back.entries) key: value}),
      asJson(devices),
    );
  });
}
