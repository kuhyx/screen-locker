/// The shutdown time of the PC: `/etc/shutdown-schedule.conf`.
library;

import 'dart:io';
import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// The shutdown from Monday to Wednesday, that of the other days, and the end
/// of the morning, in minutes after midnight.
typedef ShutdownTimes = ({int monWed, int thuSun, int morningEnd});

/// How [ShutdownTimes] differ by day.
extension TimesOfDay on ShutdownTimes {
  /// The shutdown of [day].
  int on(Day day) => day.weekday <= DateTime.wednesday ? monWed : thuSun;

  /// Both shutdowns moved by [change], which gets the old time.
  ShutdownTimes moved(int Function(int) change) =>
      (monWed: change(monWed), thuSun: change(thuSun), morningEnd: morningEnd);
}

/// Reads and writes the time. Only the helper script, as root, may write it.
class ShutdownConfig {
  /// The config of this PC. The script lies next to the state files.
  new(this.home, {required this.run, File? file, File? script})
    : file = file ?? File('/etc/shutdown-schedule.conf'),
      script = script ?? File('${home.code}/adjust_shutdown_schedule.sh');

  /// Where a warning goes.
  final LockerHome home;

  /// How to run the script.
  final RunCommand run;

  /// The config, which everybody may read.
  final File file;

  /// What writes it.
  final File script;

  /// The times; null, with a warning, when they cannot be read.
  ShutdownTimes? read() {
    final List<String> lines;
    try {
      lines = file.readAsLinesSync();
    } on FileSystemException catch (error) {
      home.warn('The shutdown config cannot be read: $error');
      return null;
    }
    final found = <String, int>{};
    for (final line in lines) {
      final text = line.trim();
      final cut = text.indexOf('=');
      final value = cut < 0 ? '' : text.substring(cut + 1).trim();
      if (RegExp(r'^[0-9]{1,9}$').hasMatch(value)) {
        found[text.substring(0, cut)] = int.parse(value);
      }
    }
    // A file of the old kind has whole hours only.
    int? time(String name) =>
        found['${name}_MINUTES'] ??
        switch (found['${name}_HOUR']) {
          null => null,
          final hour => hour * 60,
        };
    if ((time('MON_WED'), time('THU_SUN'), time('MORNING_END')) case (
      final monWed?,
      final thuSun?,
      final morningEnd?,
    )) {
      return (monWed: monWed, thuSun: thuSun, morningEnd: morningEnd);
    }
    home.warn('The shutdown config has not all its values');
    return null;
  }

  /// Writes [times]; false, with a warning, when that fails.
  Future<bool> write(ShutdownTimes times) async {
    if (!script.existsSync()) {
      home.warn('The shutdown script is missing: ${script.path}');
      return false;
    }
    final result = await run([
      '/usr/bin/sudo',
      script.path,
      '--restore',
      hhmm(times.monWed),
      hhmm(times.thuSun),
      hhmm(times.morningEnd),
    ], limit: const Duration(minutes: 1));
    if (result.code == 0) return true;
    home.warn('The shutdown config was NOT written: ${result.err.trim()}');
    return false;
  }
}

/// The latest time that any write may ask for; the script has the same one.
const int hardCeiling = 23 * 60;

/// The latest shutdown of a day whose own ceiling is [ceiling].
int boundedCeiling(int ceiling) => min(hardCeiling, ceiling);
