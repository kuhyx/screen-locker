import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/checks/morning.dart';
import 'package:screen_locker_pc/src/decision/ladder.dart';
import 'package:screen_locker_pc/src/decision/ladder_jobs.dart';
import 'package:screen_locker_pc/src/decision/lock_decision.dart';
import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

/// More of them find rarer days: `TWIN_DAYS=500 dart test`.
final int _days = int.parse(Platform.environment['TWIN_DAYS'] ?? '60');

const List<String> _files = [
  shutdownConf,
  '.local/share/screen_locker/decisions.jsonl',
  'code/log.json',
  'code/shutdown_base.json',
  'code/early_bird_pending.json',
  'code/extra_benefits_state.json',
];

const _run =
    '''
$fakePcPython
import tkinter, types
from pathlib import Path
from screen_locker import _auto_upgrade, _startup_checks, _night_lockdown
from screen_locker import _degraded_sources
from screen_locker._early_bird import EarlyBirdMixin
from screen_locker._log_mixin import LogMixin
from screen_locker._shutdown import ShutdownMixin
from screen_locker._workout_credit import WorkoutCreditMixin
from screen_locker._heat_skip import HeatSkipMixin
from screen_locker._temperature import TemperatureCheck
_night_lockdown.NIGHT_LOCKDOWN_STAMP = _home / 'lockdown'
from screen_locker import _morning_session
_morning_session.MORNING_RETRY_SECONDS = 0
said = types.SimpleNamespace(**json.loads((_home / 'said.json').read_text()))
jobs = []
def temperature(city):
    jobs.append('temperature')
    return TemperatureCheck(said.celsius, said.timed_out)
_startup_checks.fetch_current_temp_with_status = temperature
class App(_auto_upgrade.AutoUpgradeMixin, EarlyBirdMixin, HeatSkipMixin,
          LogMixin, WorkoutCreditMixin, ShutdownMixin,
          _startup_checks.StartupChecksMixin):
    log_file = LOG
    workout_data = {}
    _relaxed_day_mode = False
    def _ingest_synced_manual_workouts(self):
        jobs.append('ingest')
        if said.degraded:
            _degraded_sources._record_degraded('Firebase', 'HTTP 401')
    def _auto_fill_week_runnerup_bonus(self):
        jobs.append('backfill')
    def _verify_phone_workout(self):
        jobs.append('upgrade')
        return ('verified' if said.upgrade else 'no_phone', 'made up')
    def _verify_runnerup_workout(self):
        return ('no_phone', 'made up')
    def _is_scheduled_skip_today(self):
        from screen_locker._compliance_predicates import is_scheduled_skip_today
        return is_scheduled_skip_today()
    def _show_heat_skip_dialog(self, temp):
        jobs.append('offer')
        if said.skips is None:
            raise tkinter.TclError('no display')
        return said.skips
app = App()
try:
    app._check_early_exits()
    end = 'offer' if app._relaxed_day_mode else 'lock'
except SystemExit:
    end = 'stop'
out([end, jobs])
''';

const _prepare = '''
import sickdays, freedays
if said['sick']: sickdays.add_sick_day(sickdays.today(), keep=())
if said['kept']: sickdays.add_sick_day(sickdays.today(), keep=('workout',))
if said['free']: freedays.mark(freedays.today())
''';

class _MadeUpRun {
  new(int seed) : random = seeded(seed) {
    now = pick([
      // Friday, and a Wednesday at noon and in the morning.
      ...[kTwinNow, kTwinNow - 7 * 3600, 1799233200.0, 1799221800.0],
    ]);
    homes = TwinHomes(now: now);
    today = homes.ours.today();
  }

  final Random random;
  late final double now;
  late final TwinHomes homes;
  late final Day today;

  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  bool oneIn(int count) => random.nextInt(count) == 0;

  Map<String, Object?> _entry(Day day, String type) {
    final plain = {
      'timestamp': '${day}T10:00:00+00:00',
      'workout_data': {'type': type, 'source': '$type of $day'},
    };
    return {...plain, 'hmac': homes.ours.integrity.sign(plain)};
  }

  void _seed(Map<String, Object?> said) {
    homes
      ..seed(shutdownConf, 'MON_WED_MINUTES=1200\nTHU_SUN_MINUTES=1200\n')
      ..seed('said.json', said)
      ..seed('code/log.json', {
        for (var back = 6; back > 0; back--)
          if (!oneIn(3))
            '${today - back}': [_entry(today - back, 'phone_verified')],
        if (oneIn(4))
          '$today': [
            _entry(
              today,
              pick(['phone_verified', 'manual_workout', 'relaxed_day_skip']),
            ),
          ],
      });
    if (oneIn(3)) {
      homes.seedSigned('code/early_bird_pending.json', {'date': '$today'});
    }
    if (oneIn(4)) {
      homes.seedSigned('.local/state/wake_alarm/morning_session.json', {
        'date': '$today',
        'outcome': 'completed',
        'exempt_until': '${today}T${pick(['10', '23'])}:00:00+01:00',
      });
    }
    if (oneIn(5)) {
      homes.seed('lockdown', '${(now - pick([60, 20000, 90000])).toInt()}\n');
    }
    if (oneIn(8)) {
      for (final over in [homes.python, homes.pythonOnOurs]) {
        over('''
from datetime import datetime, timedelta
import holds
start = datetime.now().astimezone().replace(second=0, microsecond=0)
holds.add(start - timedelta(minutes=5), start + timedelta(hours=1),
          'a proctored test of the twin', now=start - timedelta(hours=1))
''');
      }
    }
    if ([said['sick'], said['kept'], said['free']].contains(true)) {
      for (final over in [homes.python, homes.pythonOnOurs]) {
        over("said = json.loads((_home / 'said.json').read_text())\n$_prepare");
      }
    }
  }

  /// Runs it on both sides; returns the last decision.
  Future<String> compare() async {
    final kind = random.nextInt(24);
    final celsius = pick<double?>([null, 20.5, 32.96, 33, 34.25]);
    final said = {
      'celsius': celsius,
      'timed_out': celsius == null && oneIn(2),
      'skips': pick([true, false, null]),
      'upgrade': oneIn(2),
      'degraded': oneIn(5),
      'sick': kind == 0,
      'kept': kind == 1,
      'free': kind == 2,
    };
    _seed(said);
    final pc = FakePc(homes);
    final jobs = <String>[];
    final degraded = DegradedSources();
    final inputs = DecisionInputs(
      homes.ours,
      morning: Morning(homes.ours, retry: Duration.zero),
      lockdownStamp: File('${homes.ours.home}/lockdown'),
    );
    final ladder = LockLadder(
      inputs: inputs,
      tonight: pc.tonight,
      recorder: DecisionRecorder(homes.ours, ArmedState(pc.runFailing)),
      degraded: degraded,
      jobs: LadderJobs(
        ingest: () async {
          jobs.add('ingest');
          if (said['degraded']! as bool) degraded.add('Firebase', 'HTTP 401');
        },
        backfill: () async => jobs.add('backfill'),
        upgrade: () async {
          jobs.add('upgrade');
          if (!(said['upgrade']! as bool)) return false;
          await pc.credit.add({
            'type': 'phone_verified',
            'source': 'made up',
            'after_early_bird': 'true',
          });
          return true;
        },
        temperature: (_) async {
          jobs.add('temperature');
          return (celsius: celsius, timedOut: said['timed_out']! as bool);
        },
        offerHeatSkip: (_) async {
          jobs.add('offer');
          return said['skips'] as bool?;
        },
      ),
    );
    final end = await ladder.run();
    final theirs = homes.python(_run);
    final reason = '$today $said\n${homes.warnings.join('\n')}';
    expect([end.name, jobs], theirs, reason: reason);
    for (final file in _files) {
      expect(
        _read(homes.ours.home, file),
        _read(homes.theirs, file),
        reason: '$file, $reason',
      );
    }
    return (await File('${homes.ours.home}/${_files[1]}').readAsLines()).last;
  }

  static String? _read(String home, String name) {
    final file = File('$home/$name');
    return file.existsSync() ? file.readAsStringSync() : null;
  }
}

void main() {
  test('the same end for made-up runs', () async {
    final reasons = <String>{};
    for (var seed = 0; seed < _days; seed++) {
      final last = await _MadeUpRun(seed).compare();
      reasons.add(RegExp('"reason": "([a-z_]+)"').firstMatch(last)![1]!);
    }
    printOnFailure('$reasons');
    expect(reasons.length, greaterThan(8));
  }, timeout: const Timeout.factor(20));
}
