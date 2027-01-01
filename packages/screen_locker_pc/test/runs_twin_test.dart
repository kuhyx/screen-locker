import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/run_backfill.dart';
import 'package:screen_locker_pc/src/activity/run_check.dart';
import 'package:screen_locker_pc/src/activity/tcx.dart';
import 'package:screen_locker_pc/src/phone/clock_check.dart';
import 'package:screen_locker_pc/src/sync/run_records.dart';
import 'package:test/test.dart';

import 'made_up_track.dart';
import 'twin_homes.dart';

/// More of them find rarer days: `TWIN_DAYS=200 dart test`.
final int _rounds = int.parse(Platform.environment['TWIN_DAYS'] ?? '12');

const _folder = 'data/cloud/RunnerUp';
const _ledger = '.local/share/workout_locker/ledger.json';

const _python = '''
from screen_locker._runnerup_verification import RunnerUpVerificationMixin
from screen_locker import _runnerup_verification
_runnerup_verification.check_clock_skew = lambda: (True, '')
class App(RunnerUpVerificationMixin):
    def _has_adb_device(self): return False
app, paid = App(), []
def pay(data, before): paid.append([data, before])
''';

/// The bodies of two files that two clocks wrote at the same moment.
void _expectSameLog(TwinHomes homes) {
  for (final name in ['code/log.json', _ledger]) {
    final isThere = File('${homes.theirs}/$name').existsSync();
    expect(File('${homes.ours.home}/$name').existsSync(), isThere);
    if (isThere) homes.expectSame(name);
  }
}

void main() {
  test('the exports of a week fill the log as in Python', () async {
    for (var round = 0; round < _rounds; round++) {
      final random = seeded(round);
      final homes = TwinHomes(
        // Any weekday, before and after a further run got a day of its own.
        now: kTwinNow - random.nextInt(20) * 86400,
      );
      final now = homes.ours.now();
      homes.seed('$_folder/note.txt', 'not a run');
      for (var i = random.nextInt(9); i >= 0; i--) {
        final minutes = 3 + random.nextInt(70);
        final start = now
            .subtract(Duration(minutes: minutes + random.nextInt(9 * 1440)))
            .toUtc();
        final started = start.toLocal();
        final name =
            'RunnerUp_${Day.of(started)}-${started.hour}-$i'
            '_${random.nextInt(5) == 0 ? 'Walking' : 'Running'}.tcx';
        final text = random.nextInt(12) == 0
            ? '<broken'
            : madeUpTcx(random, start, minutes);
        homes.seed('$_folder/$name', text);
        // The same run may lie in both folders for a moment.
        if (random.nextInt(4) == 0) {
          homes.seed('$_folder/processed/$name', text);
        }
      }
      // A second pass over one day less finds what the first one wrote.
      for (final pass in [1, 2]) {
        final theirs = homes.python('''
$_python
filled = app._scan_and_fill_week_runnerup(LOG, pay)
found = app._verify_runnerup_workout()
out([filled, paid, found[0], found[1] if found[0] != 'not_verified' else ''])
''');
        final paid = <Object?>[];
        final filled = await RunBackfill(
          homes.ours,
          onIngested: (data, before) async => paid.add([data, before]),
        ).fillWeek();
        final (:status, :message) = await RunCheck(
          homes.ours,
          ClockCheck(homes.ours, () async => 12),
        ).today();
        expect(
          asJson([
            filled,
            paid,
            status.code,
            if (status.code == 'not_verified') '' else message,
          ]),
          theirs,
          reason: 'round $round, pass $pass',
        );
        _expectSameLog(homes);
      }
    }
  });

  test('the runs of another PC come in as in Python', () async {
    final homes = TwinHomes();
    const good = {
      'date': '2026-12-31',
      'source': 'Auto-scanned: Running: 5.0 km in 40 min',
      'distance_km': 5.0,
      'duration_minutes': 40.5,
      'completed_at': 1798700000.0,
      'secret': 'not copied',
    };
    final records = [
      ('runnerup_verified:2026-12-31', good),
      ('runnerup_verified:2026-12-31', good),
      ('runnerup_verified:2026-12-31#1798710000', {...good, 'activity': 'x'}),
      ('short', {...good, 'distance_km': 1, 'duration_minutes': 9}),
      ('no numbers', {...good, 'distance_km': '5'}),
      ('tomorrow', {...good, 'date': '2027-01-02'}),
      ('bad date', {...good, 'date': '31.12.2026'}),
      ('no date', {'distance_km': 5, 'duration_minutes': 40}),
      ('walk', {...good, 'date': '2027-01-01', 'distance_km': 3.34}),
    ];
    homes.seed('records.json', [
      for (final (id, payload) in records) [id, payload],
    ]);
    final theirs = homes.python('''
from screen_locker._run_sync import ingest_run_records
paid = []
ids = ingest_run_records(LOG, json.loads((_home / 'records.json').read_text()),
    on_ingested=lambda data, before: paid.append([data, before]))
out([ids, paid])
''');
    final paid = <Object?>[];
    final ids = await ingestRuns(
      homes.ours,
      records,
      onIngested: (data, before) async => paid.add([data, before]),
    );
    expect(asJson([ids, paid]), theirs);
    expect(ids, hasLength(3));
    _expectSameLog(homes);
  });

  test('a file that is no run counts for nothing, with a warning', () {
    final homes = TwinHomes()
      ..seed('a.tcx', '<broken')
      ..seed('b.tcx', '<Empty/>')
      ..seed(
        'c.tcx',
        '<Activity><Trackpoint><Time>soon</Time><DistanceMeters>far'
            '</DistanceMeters></Trackpoint></Activity>',
      );
    for (final name in ['a', 'b', 'gone']) {
      final file = File('${homes.ours.home}/$name.tcx');
      expect(readTcx(file, warn: homes.warnings.add), isNull);
    }
    final empty = readTcx(
      File('${homes.ours.home}/c.tcx'),
      warn: homes.warnings.add,
    );
    expect(empty?.endedAt, isNull);
    expect(empty?.movingSeconds, 0);
    expect(homes.warnings, hasLength(4));
  });

  test('without the folder of the runs there is nothing to ask', () async {
    final homes = TwinHomes();
    final clock = ClockCheck(homes.ours, () async => null);
    expect((await RunCheck(homes.ours, clock).today()).status.code, 'no_phone');
    expect(await RunBackfill(homes.ours).fillWeek(), 0);
  });
}
