/// Where the files are and what the clock says, for every part of the PC side.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';

/// The folders of screen_locker under one home folder, with clock and key.
class LockerHome {
  /// Creates it; tests pass folders of their own and a clock that stands.
  new(
    this.home, {
    required this.code,
    this.clock = DateTime.now,
    this.warn = warnOnStderr,
    File? keyFile,
  }) : integrity = LogIntegrity(keyFile: keyFile, warn: warn);

  /// The home folder of who runs this.
  final String home;

  /// The folder with the Python code: the log and its state lie next to it.
  final String code;

  /// The time now.
  final DateTime Function() clock;

  /// Where a warning goes.
  final GateLog warn;

  /// What signs the entries.
  final LogIntegrity integrity;

  /// All workouts, by day.
  File get log => File('$code/log.json');

  /// What a missed alarm costs, signed by wake-alarm.
  File get workdayPenalty =>
      File('$home/.local/state/wake_alarm/workday_penalty.json');

  /// The folder of the shared sick days.
  Directory get sickDays => Directory('$home/.local/share/sickdays');

  /// The folder of the shared free days.
  Directory get freeDays => Directory('$home/.local/share/freedays');

  /// The time now, in local time.
  DateTime now() => clock().toLocal();

  /// The local calendar day, the key of every file that is kept by day.
  Day today() => Day.of(clock());
}
