import 'dart:io';

import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

const List<String> _files = [
  'code/log.json',
  'code/shutdown_base.json',
  'code/extra_benefits_state.json',
  '.local/share/workout_locker/ledger.json',
  shutdownConf,
];

const _credit =
    '''
$fakePcPython
from screen_locker import _poke_credit as poke
_real = poke._headless_locker
def _ours(cls):
    locker = _real(cls)
    locker.log_file = LOG
    return locker
poke._headless_locker = _ours
seen = []
for name, records in json.loads((_home / 'steps.json').read_text()):
    if name == 'one':
        (rid, payload), = records
        got = poke.credit_session(rid, payload)
        answer = [got.ok, got.credited, got.duplicate, got.reason]
    else:
        got = poke.credit_sessions([tuple(r) for r in records])
        answer = [list(got.ingested), got.credited]
    files = {f: (_home / f).read_text() if (_home / f).exists() else None
             for f in json.loads((_home / 'files.json').read_text())}
    seen.append([name, answer, poke.current_shutdown(), commands, files])
    commands = []
out(seen)
''';

void main() {
  final reasons = <String>{};

  for (var seed = 0; seed < 8; seed++) {
    test('the same credit for the sessions of a phone, $seed', () async {
      final random = seeded(seed);
      final homes = TwinHomes();
      final today = homes.ours.today();
      T pick<T>(List<T> from) => from[random.nextInt(from.length)];

      Payload session() => {
        'date': pick<Object?>([
          for (var i = 0; i < 9; i++) '$today',
          for (var back = 1; back < 4; back++) '${today - back}',
          '',
        ]),
        'exercises': ['squat'],
        'duration_seconds': pick([3600, 4200, 5400, 5400, 900]),
        'workout_type': pick(['A', 'B']),
        'succeeded': random.nextBool(),
        'start_time': pick(['${today}T08:00', '${today}T12:30']),
      };

      final steps = [
        for (var i = 0; i < 7; i++)
          (
            pick(['one', 'one', 'batch']),
            [('s${random.nextInt(5)}', session())],
          ),
      ];
      homes
        ..seed(shutdownConf, '''
MON_WED_MINUTES=1260
THU_SUN_MINUTES=1260
MORNING_END_MINUTES=300
''')
        ..seed('.local/share/screen_locker/.device_id', 'pc-of-the-tests')
        ..seed('files.json', _files)
        ..seed('steps.json', [
          for (final (name, records) in steps)
            [
              name,
              [
                for (final (id, payload) in records) [id, payload],
              ],
            ],
        ]);
      final theirs = homes.python(_credit)! as List<Object?>;
      final pc = FakePc(homes);
      final poke = PokeCredit(
        pc.credit,
        manual: (_, {required onIngested}) async => [],
        takeDue: () async {},
      );
      for (final (place, (name, records)) in steps.indexed) {
        final Object answer;
        if (name == 'one') {
          final (id, payload) = records.single;
          final got = await poke.one(id, payload);
          reasons.add(got.reason);
          answer = [got.isOk, got.isCredited, got.isDuplicate, got.reason];
        } else {
          final got = await poke.sessions(records);
          answer = [got.ingested, got.credited];
        }
        final ours = [
          name,
          answer,
          poke.shutdown,
          pc.commands,
          {
            for (final file in _files)
              file: switch (File('${homes.ours.home}/$file')) {
                final file when file.existsSync() => file.readAsStringSync(),
                _ => null,
              },
          },
        ];
        expect(
          asJson(ours),
          theirs[place],
          reason: 'step $place\n${homes.warnings.join('\n')}',
        );
        pc.commands.clear();
      }
    });
  }

  test('the made-up phones had every kind of answer', () {
    for (final part in [
      'workout credited',
      'nothing new to credit',
      'does not count: only 15 min',
      'no usable date',
    ]) {
      expect(reasons, contains(contains(part)));
    }
  });
}
