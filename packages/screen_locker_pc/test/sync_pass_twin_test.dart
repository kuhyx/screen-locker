import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:screen_locker_pc/src/earned/path_unit.dart';
import 'package:screen_locker_pc/src/stream/device_logs.dart' show devicesPath;
import 'package:screen_locker_pc/src/sync/gate_share.dart';
import 'package:screen_locker_pc/src/sync/sync_pass.dart';
import 'package:screen_locker_pc/src/sync/sync_retry.dart';
import 'package:screen_locker_pc/src/sync/synced_workouts.dart';
import 'package:screen_locker_pc/src/sync/workout_push.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'fake_store.dart';
import 'twin_homes.dart';

const List<String> _files = [
  shutdownConf,
  'code/shutdown_base.json',
  'code/log.json',
  'code/manual_pending.json',
  'code/sync_tombstones.json',
  '.local/share/workout_locker/ledger.json',
  '.local/share/screen_locker/gate_facts.json',
];

/// Only the spaces differ here, and both sides read it as JSON.
const _syncState = '.local/share/screen_locker/sync_state.json';

const _unit = '.config/systemd/user/$pathUnitName';

const _pass =
    '''
$fakePcPython
from screen_locker import _runnerup_verification, _startup_checks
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
App().sync_now()
said = [c for c in commands if c[0] != 'adb']
''';

Future<void> _noPause(Duration _) async {}

/// One pass of the Dart side; returns its commands.
Future<List<List<String>>> _dartPass(TwinStore store) async {
  final pc = FakePc(store.homes);
  final access = store.access();
  final gates = pc.tonight.target.gates;
  await SyncPass(
    home: store.homes.ours,
    synced: SyncedWorkouts(access, pause: _noPause),
    push: WorkoutPush(access, pause: _noPause),
    credit: pc.credit,
    share: GateShare(access, gates, params: cheapKey),
    unit: PathUnit(gates, pc.run),
  ).run();
  return pc.commands;
}

/// A store and a PC with something of everything.
class _MadeUp {
  new(this.random, this.homes);

  final Random random;
  final TwinHomes homes;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  String day([int last = 0]) =>
      '${homes.ours.today() - (random.nextInt(9) - last)}';

  Map<String, Object?> _manual(String day) => {
    'kind': 'manual_workout',
    'date': day,
    'sport': 'other',
    'start_time': '1${random.nextInt(9)}:00',
    'end_time': '20:30',
    'location_name': 'Pool',
    'transport_method': 'bike',
    'cost': '20',
    'rpe': 6,
    'activity_type': 'swimming',
    for (final key in [
      'activity_details',
      'went_well',
      'to_improve',
      'overall_feeling',
    ])
      key: 'I swam for a long time, and then a little more, é.',
  };

  Map<String, Object?> _session(String day) => {
    'date': day,
    'exercises': ['squat'],
    'duration_seconds': pick([1200, 4000, 5000]),
    'workout_type': 'A',
    'succeeded': true,
    'start_time': '${day}T1${random.nextInt(9)}:00:00',
  };

  Map<String, Object?> _run(String day) => {
    'kind': 'runnerup_verified',
    'date': day,
    'source': 'Run of $day',
    'distance_km': 5.25,
    'duration_minutes': pick([20, 45, 70]),
    'completed_at': '${day}T1${random.nextInt(9)}:00:00+00:00',
    'activity': pick(['running', 'walking']),
  };

  Map<String, Object?> _record(String id, Object? payload, int second) => {
    'id': id,
    'fields': {
      'payload': [payload, '2026-12-31T10:00:${10 + second}.000Z-0000-phone'],
    },
    'deleted': false,
    'deleted_hlc': null,
  };

  String deviceLog() {
    if (random.nextInt(9) == 0) return '{broken';
    final log = <String, Object?>{};
    void add(String id, Object? payload) =>
        log[id] = _record(id, payload, log.length);
    for (var i = random.nextInt(4); i > 0; i--) {
      add('manual:$i${random.nextInt(4)}', _manual(day(4)));
    }
    for (var i = random.nextInt(3); i > 0; i--) {
      add('session:$i${random.nextInt(4)}', _session(day()));
    }
    for (var i = random.nextInt(3); i > 0; i--) {
      final at = day();
      add(pick(['runnerup_verified:$at', 'run$i']), _run(at));
    }
    if (random.nextInt(3) == 0) {
      log['plan0'] = {
        'id': 'plan0',
        'fields': <String, Object?>{},
        'deleted': true,
        'deleted_hlc': '2027-01-01T14:00:00.000Z-0000-phone',
      };
    }
    return jsonEncode(log);
  }

  Map<String, Object?> facts() => {
    'kind': 'gate_facts',
    'day': day(),
    'gates': {
      for (final gate in ['leetcode', 'reading', 'cs2', 'tutor', 'anki'])
        if (random.nextBool())
          gate: {
            'answer': random.nextInt(3),
            'first_credit': '${homes.ours.today() - random.nextInt(60)}',
            'done': random.nextInt(4),
            'target': 3,
          },
    },
  };

  void seedPc() {
    final today = homes.ours.today();
    Map<String, Object?> signed(Map<String, Object?> row) => {
      ...row,
      'hmac': homes.ours.integrity.sign(row),
    };
    homes
      ..seed(
        shutdownConf,
        'MON_WED_MINUTES=1260\nTHU_SUN_MINUTES=1290\nMORNING_END_MINUTES=330\n',
      )
      ..seed('code/shutdown_base.json', {
        'last_reset_date': '${today - random.nextInt(2)}',
      })
      ..seed('code/log.json', {
        for (var back = 20; back > 0; back--)
          if (random.nextInt(5) == 0)
            '${today - back}': [
              signed({
                'timestamp': pick<Object?>([
                  '${today - back}T12:00:00.123456+00:00',
                  '${today - back}T12:00:00+00:00',
                  'never',
                ]),
                'workout_data': {
                  'type': pick(['phone_verified', 'early_bird', 'sick_day']),
                  'source': 'log $back',
                },
              }),
            ],
      })
      ..seed('code/manual_pending.json', {
        for (var i = 0; i < 3; i++)
          'plan$i': {
            'payload': _manual('${today + random.nextInt(3)}'),
            'hlc': i == 2 && random.nextBool()
                ? 'never'
                : '2026-12-30T10:00:00.000Z-0000-desk-1',
            'scheduled_at': '2026-12-30T10:00:00+00:00',
          },
      })
      ..seed('code/sync_tombstones.json', {
        'manual:11': {
          'deleted_hlc': '2026-12-31T11:00:00.000Z-0000-desk-1',
          'reason': 'a test',
          'tombstoned_at': '2026-12-31T11:00:00+00:00',
        },
      })
      ..seed('.local/share/screen_locker/seen.txt', '');
    if (random.nextBool()) homes.seed(_unit, 'an old one');
  }
}

/// Runs a pass on both sides and compares all that came of it.
Future<Set<String>> _comparePasses(TwinStore store) async {
  final homes = store.homes;
  final commands = await _dartPass(store);
  final ours = store.oursAfter(commands)! as List;
  final theirs = store.python(_pass)! as List;
  expect(ours[0], theirs[0], reason: 'commands');
  expect(ours[1], theirs[1], reason: 'written paths');
  expect(ours[2], theirs[2], reason: 'the store');
  Object? stateIn(String home) {
    final file = File('$home/$_syncState');
    return file.existsSync() ? jsonDecode(file.readAsStringSync()) : null;
  }

  expect(stateIn(homes.ours.home), stateIn(homes.theirs));
  final written = <String>{};
  for (final name in _files) {
    final isThere = File('${homes.theirs}/$name').existsSync();
    expect(File('${homes.ours.home}/$name').existsSync(), isThere);
    if (!isThere) continue;
    written.add(name);
    homes.expectSame(name);
  }
  return written;
}

void main() {
  for (var seed = 0; seed < 12; seed++) {
    test(
      'the same store, files and shutdown after two passes, $seed',
      () async {
        final random = seeded(seed);
        final homes = TwinHomes(
          now: kTwinNow - (seed.isEven ? 0 : random.nextInt(9) * 86400),
        );
        final made = _MadeUp(random, homes)..seedPc();
        final store = TwinStore(
          homes,
          files: {
            for (final device in ['phone-a', 'laptop-7', 'phone-b'])
              '$devicesPath/$device/log.json': made.deviceLog(),
          },
          gates: {
            'laptop-7': made.facts(),
            'old-pc': random.nextInt(4) == 0 ? '{broken' : made.facts(),
          },
        );
        expect(await _comparePasses(store), containsAll(_files.take(6)));
        await _comparePasses(store);
        expect(store.degraded.all, isEmpty);
      },
    );
  }

  for (final mood in [StoreMood.refused, StoreMood.broken]) {
    test('a store that is ${mood.name} changes nothing but this PC', () async {
      final homes = TwinHomes();
      _MadeUp(seeded(3), homes).seedPc();
      final store = TwinStore(homes)..ours.mood = mood;
      final before = {...store.ours.files};
      await _comparePasses(store);
      expect(store.ours.files, before);
      expect(homes.warnings, isNotEmpty);
      expect(store.degraded.all.isEmpty, mood == .broken);
    });
  }

  test('without a config the sync is off, and that is no failure', () async {
    final homes = TwinHomes();
    final store = TwinStore(homes);
    homes.ours.firebaseConfig.deleteSync();
    final (store: open, :reason) = await store.access().connect();
    expect(open, isNull);
    expect(reason, contains('no Firebase config'));
    expect(store.degraded.all, isEmpty);
  });

  test('a request waits longer each time, and fails after four', () async {
    final waits = <int>[];
    final warnings = <String>[];
    var turns = 0;
    Future<int> ask(int good) => withRetry(
      () async => ++turns < good ? throw RemoteSyncError('down') : turns,
      what: 'ask',
      warn: warnings.add,
      pause: (time) async => waits.add(time.inSeconds),
    );
    expect(await ask(3), 3);
    expect(waits, [2, 4]);
    turns = 0;
    await expectLater(ask(9), throwsA(isA<RemoteSyncError>()));
    expect(turns, 4);
    expect(waits, [2, 4, 2, 4, 8]);
    expect(warnings, hasLength(5));
  });
}
