import 'dart:convert';
import 'dart:io';

import 'package:screen_locker_pc/src/cli/command_line.dart';
import 'package:screen_locker_pc/src/cli/program.dart';
import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'fake_store.dart';
import 'made_up_track.dart';
import 'twin_homes.dart';

/// Runs `call()` and keeps its exit code and what it printed.
const _spoken = r'''
import contextlib, io
def spoken(call):
    text = io.StringIO()
    with contextlib.redirect_stdout(text), \
            contextlib.redirect_stderr(io.StringIO()):
        try:
            code = call()
        except SystemExit as stop:
            code = stop.code
    return [code, text.getvalue().replace(str(_home), 'HOME')]
''';

const _status =
    '''
$fakePcPython
$_spoken
from screen_locker import _runnerup_verification, _startup_checks, _status
from screen_locker._log_mixin import LogMixin
from screen_locker._runnerup_verification import RunnerUpVerificationMixin
from screen_locker._shutdown import ShutdownMixin
from screen_locker._sync_mixin import SyncMixin
from screen_locker._workout_credit import WorkoutCreditMixin
_runnerup_verification.check_clock_skew = lambda: (True, '')
class App(SyncMixin, LogMixin, WorkoutCreditMixin, ShutdownMixin,
          RunnerUpVerificationMixin):
    log_file = LOG
    def _has_adb_device(self): return False
out(spoken(lambda: _status.run_status(App())))
''';

const _rest =
    '''
$_spoken
from screen_locker import _rest_day_cli
said = []
for offset, words in json.loads((_home / 'words.json').read_text()):
    _rest_day_cli._query_ntp_offset = lambda: offset
    said.append(spoken(lambda: _rest_day_cli.run_declare_rest_day(words)))
out(said)
''';

const _backfill =
    '''
$_spoken
from screen_locker._workout_ledger_cli import run_backfill
out([spoken(lambda: run_backfill(LOG, words))
     for words in json.loads((_home / 'words.json').read_text())])
''';

const _manual =
    '''
$_spoken
from screen_locker._manual_cli import run_manual_log
said = [spoken(lambda: run_manual_log(LOG, words))[0]
        for words in json.loads((_home / 'words.json').read_text())]
''';

const _ledger = '.local/share/workout_locker/ledger.json';

/// The program over the Dart home of a test.
class _Ours {
  new(this.pc, {this.store});

  final FakePc pc;
  final TwinStore? store;
  final List<String> mistakes = [];
  double? offset = 0;
  List<String> _lines = [];

  late final CommandLine _line =
      LockerParts(
        pc.homes.ours,
        // systemd answers nothing, as in Python.
        run: (command, {limit = Duration.zero}) =>
            command.first.endsWith('systemctl')
            ? pc.runFailing(command)
            : pc.run(command),
        config: pc.tonight.config,
        focus: (_) => null,
        cs2: (_) => null,
        inputs: DecisionInputs(
          pc.homes.ours,
          lockdownStamp: File('${pc.homes.ours.home}/no-lockdown'),
        ),
        ask: () async => offset,
        access: store == null ? null : (_) => store!.access(),
      ).commandLine(
        emit: (line) => _lines.add(line),
        complain: mistakes.add,
        lock: ({required isDemo}) async => isDemo ? 41 : 42,
        page: Directory('/nowhere'),
      );

  /// The exit code and the text, as Python gives them.
  Future<List<Object?>> say(List<String> words) async {
    _lines = [];
    final code = await _line.start(words);
    final text = [for (final line in _lines) '$line\n'].join();
    return [code, text.replaceAll(pc.homes.ours.home, 'HOME')];
  }

  /// The words of each mode, in turn.
  Future<List<Object?>> all(String mode, List<List<String>> words) async => [
    for (final some in words) await say([mode, ...some]),
  ];
}

void _seedLog(TwinHomes homes, int seed) {
  final random = seeded(seed);
  final today = homes.ours.today();
  Map<String, Object?> entry(Object day, int place) {
    const types = [
      ...['phone_verified', 'runnerup_verified', 'manual_workout'],
      ...['early_bird', 'sick_day', 'heat_skip', 'relaxed_day_skip'],
    ];
    final type = types[random.nextInt(types.length)];
    final row = {
      'timestamp': '${day}T12:00:0$place+00:00',
      'workout_id': 'w$place$day',
      'workout_data': {
        'type': type,
        if (random.nextBool()) 'source': 'é${'run $place '.padRight(50, 'x')}',
        if (type == 'heat_skip') 'temperature_celsius': 31.5,
      },
    };
    return {...row, 'hmac': homes.ours.integrity.sign(row)};
  }

  // Python shows the time of Monday at all times, so both are the same here.
  const times = 'MON_WED_MINUTES=1290\nTHU_SUN_MINUTES=1290\n';
  homes
    ..seed(shutdownConf, '${times}MORNING_END_MINUTES=330\n')
    ..seed('code/log.json', {
      for (var back = 32; back >= 0; back--)
        if (random.nextInt(3) > 0)
          '${today - back}': [
            for (var i = random.nextInt(4); i > 0; i--) entry(today - back, i),
          ],
    });
}

const _thought = 'I swam for a long time, and then a little more of it.';

List<String> _swim(Map<String, String?> other) => [
  for (final MapEntry(:key, :value) in {
    ...{'--sport': 'other', '--activity': 'swimming', '--start': '17:00'},
    ...{'--end': '19:00', '--location': 'Pool', '--transport': 'bike'},
    ...{'--cost': '20', '--rpe': '6', '--details': _thought},
    ...{'--went-well': _thought, '--to-improve': _thought},
    ...{'--feeling': _thought},
    ...other,
  }.entries)
    if (value != null) ...[key, value],
];

void main() {
  for (var seed = 0; seed < 6; seed++) {
    test('--status says and pays the same, $seed', () async {
      final homes = TwinHomes();
      _seedLog(homes, seed);
      if (seed.isOdd) {
        homes.seed(
          'data/cloud/RunnerUp/RunnerUp_2027-01-01-14-00-00_Running.tcx',
          steadyRun(DateTime.utc(2027, 1, 1, 13)),
        );
      }
      final pc = FakePc(homes);
      final ours = await _Ours(pc).say(['--status']);
      expect(ours, homes.python(_status));
      homes
        ..expectSame('code/log.json')
        ..expectSame(shutdownConf);
      expect(ours[1], contains(seed.isOdd ? 'Auto-filled 1' : 'No new'));
      expect(
        homes.ours.decisions.readAsStringSync(),
        File('${homes.theirs}/.local/share/screen_locker/decisions.jsonl')
            .readAsStringSync(),
      );
    });
  }

  test('--declare-rest-day says the same and signs the same', () async {
    final homes = TwinHomes();
    final calls = <(double?, List<String>)>[
      (0, []),
      (0, ['tomorrow']),
      (0, ['tomorrow']),
      (0, ['2027-01-01']),
      (0, ['2027-01-05']),
      (0, ['soon']),
      (0, ['20270107']),
      (null, ['2027-01-06']),
      (-900.5, ['2027-01-06']),
      (0, ['--list']),
      (0, ['2027-01-06', '--list']),
      (0, ['--lost']),
      (0, ['2027-01-06', 'and more']),
      (0, []),
    ];
    homes.seed('words.json', [
      for (final (offset, words) in calls) [offset, words],
    ]);
    final ours = _Ours(FakePc(homes));
    final said = <Object?>[];
    for (final (offset, words) in calls) {
      ours.offset = offset;
      said.add(await ours.say(['--declare-rest-day', ...words]));
    }
    expect(said, homes.python(_rest));
    expect(ours.mistakes, hasLength(2));
    homes
      ..expectSame('code/rest_days.json')
      ..expectSame(_ledger);
  });

  for (var seed = 0; seed < 4; seed++) {
    test('--backfill-workout-ledger fills in the same rows, $seed', () async {
      final homes = TwinHomes();
      _seedLog(homes, seed);
      final day = homes.ours.today();
      final words = [
        ['--dry-run'],
        <String>[],
        ['--from', '${day - 9}', '--to', '${day - 2}', '--dry-run'],
        ['--from', '${day - 9}', '--to', '${day - 2}'],
        ['--from', '${day - 20}', '--to=$day', '--dry-run'],
        ['--from', '${day - 20}', '--to=$day'],
        ['--from', '${day - 20}', '--to=$day'],
        ['--from', '$day', '--to', '${day - 1}'],
        ['--often'],
      ];
      homes.seed('words.json', words);
      final ours = _Ours(FakePc(homes));
      final said = await ours.all('--backfill-workout-ledger', words);
      expect(said, homes.python(_backfill));
      homes.expectSame(_ledger);
      // Python lets a day that is none crash; here it is a mistake.
      final odd = await ours.say(['--backfill-workout-ledger', '--to', 'soon']);
      expect(odd, [2, '']);
    });
  }

  test('--log-manual-workout takes and refuses the same', () async {
    final homes = TwinHomes()..seed('code/log.json', const <String, Object?>{});
    final words = [
      _swim({'--start': null}),
      _swim({'--sport': 'chess'}),
      _swim({'--rpe': 'hard'}),
      _swim({'--rpe': '11'}),
      _swim({'--details': 'swam'}),
      _swim({'--activity': null}),
      _swim({'--date': '2026-12-31'}),
      _swim({'--date': '2027-02-01'}),
      _swim({'--date': 'soon'}),
      _swim({'--date': '2027-01-02'}),
      _swim({}),
      _swim({}),
      _swim({'--start': '12:00', '--end': '13:00'}),
      _swim({'--start': '9:00', '--end': '10:00', '--date': '2027-01-03'}),
      _swim({'--start': '8:00', '--end': '9:00', '--date': '2027-01-06'}),
    ];
    homes.seed('words.json', words);
    final store = TwinStore(homes);
    final ours = _Ours(FakePc(homes), store: store);
    final said = await ours.all('--log-manual-workout', words);
    final codes = [for (final some in said) (some! as List).first];
    expect(store.oursAfter(codes), store.python(_manual));
    expect(codes.toSet(), {0, 1, 2});
    for (final name in ['log.json', 'manual_pending.json']) {
      homes.expectSame('code/$name');
    }
  });

  test('every mode is there, and a wrong one is refused', () async {
    final homes = TwinHomes();
    _seedLog(homes, 1);
    final ours = _Ours(FakePc(homes));
    expect(await ours.say(['--production']), [42, '']);
    expect(await ours.say(['--demo']), [41, '']);
    expect(await ours.say(['--production', '--status']), [2, '']);
    expect(await ours.say(['--prodution']), [2, '']);
    expect(await ours.say([]), [2, '']);
    for (final name in modes.keys) {
      final [code, text] = await ours.say([name, '--help']);
      expect(code, 0, reason: name);
      expect(text, startsWith('usage: screen_locker $name'));
      expect((await ours.say(['--help']))[1], contains('  $name '));
    }
  });

  test('the line, the word and the bonuses', () async {
    final homes = TwinHomes();
    _seedLog(homes, 1);
    final pc = FakePc(homes);
    final ours = _Ours(pc);
    expect(
      (await ours.say(['--summary']))[1],
      matches(r'^[…✓] \d/\d workouts · 21:30 tonight\n$'),
    );
    expect((await ours.say(['--state']))[1], matches(r'^(ok|warn|lock)\n$'));
    expect(homes.ours.decisions.existsSync(), isFalse);
    expect(await ours.say(['--apply-bonuses']), [0, '']);
    final last = jsonDecode(homes.ours.decisions.readAsStringSync()) as Map;
    expect(last['mode'], '--apply-bonuses');
    expect(
      (await ours.say(['path-unit']))[1],
      endsWith('[Install]\nWantedBy=default.target\n'),
    );
  });
}
