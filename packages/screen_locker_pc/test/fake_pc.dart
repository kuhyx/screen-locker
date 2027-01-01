/// A PC whose commands do nothing but get written down, in Dart and Python.
///
/// The real ones would move the shutdown of this PC.
library;

import 'dart:io';

import 'package:earned_time/earned_time.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/credit/credit_notify.dart';
import 'package:screen_locker_pc/src/credit/workout_credit.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/earned/gates.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';
import 'package:screen_locker_pc/src/earned/shutdown_target.dart';
import 'package:screen_locker_pc/src/earned/tonight.dart';

import 'python_twin.dart';
import 'twin_homes.dart';

/// The config, under the home folder.
const shutdownConf = 'shutdown.conf';

/// The same for Python: put it before any import of the app.
const fakePcPython = r'''
import subprocess
commands = []
def _config(args):
    names = ['MON_WED', 'THU_SUN', 'MORNING_END']
    text = ''
    for name, time in zip(names, args):
        hour, minute = time.split(':')
        text += f'{name}_MINUTES={int(hour) * 60 + int(minute)}\n'
    _c.SHUTDOWN_CONFIG_FILE.write_text(text)
def _run(command, **_):
    command = [str(part).split('/')[-1] for part in command]
    commands.append(command)
    if command[0] == 'sudo':
        _config(command[3:])
    ok = command[0] in ('sudo', 'notify-send')
    return subprocess.CompletedProcess(command, 0 if ok else 1, '', '')
subprocess.run = _run
import shutil
shutil.which = lambda name: '/usr/bin/' + name if name == 'notify-send' else None
_c.SHUTDOWN_CONFIG_FILE = _home / 'shutdown.conf'
''';

/// The Dart side.
class FakePc {
  /// Over the Dart home of [homes].
  new(this.homes);

  /// Both home folders.
  final TwinHomes homes;

  /// The commands so far, each without its folder.
  final List<List<String>> commands = [];

  late final EarnedTime _earned = EarnedTime(
    focus: (_) => null,
    lock: (_) => null,
    clock: homes.ours.clock,
    log: homes.warnings.add,
  );

  /// The shutdown of today.
  late final tonight = Tonight(
    ShutdownConfig(
      homes.ours,
      run: run,
      file: File('${homes.ours.home}/$shutdownConf'),
      script: File(
        '${repoRoot.path}/screen_locker/adjust_shutdown_schedule.sh',
      ),
    ),
    TargetReader(Gates(homes.ours, _earned, DayPools(homes.ours))),
  );

  /// What pays a workout.
  late final credit = WorkoutCredit(tonight, CreditNotify(run));

  /// Runs nothing.
  Future<CommandResult> run(
    List<String> command, {
    Duration limit = Duration.zero,
  }) async {
    final short = [for (final part in command) part.split('/').last];
    commands.add(short);
    if (short.first == 'sudo') {
      const names = ['MON_WED', 'THU_SUN', 'MORNING_END'];
      File('${homes.ours.home}/$shutdownConf').writeAsStringSync(
        [
          for (final (place, name) in names.indexed)
            '${name}_MINUTES=${_minutes(short[3 + place])}\n',
        ].join(),
      );
    }
    return (code: 0, out: '', err: '');
  }

  /// Every command fails without a word, as in Python.
  Future<CommandResult> runFailing(
    List<String> command, {
    Duration limit = Duration.zero,
  }) async => (code: 1, out: '', err: '');

  static int _minutes(String time) {
    final [hour, minute] = time.split(':').map(int.parse).toList();
    return hour * 60 + minute;
  }
}
