/// `screen_locker_gate [--demo]`: the lock that asks for a workout.
///
/// Only `screen_locker` starts it. The code 0 means that the day is settled;
/// for any other one systemd starts the lock again.
library;

import 'dart:io';

import 'package:gatelock_window/gatelock_window.dart';
import 'package:screen_locker_gate/src/lock_program.dart';
import 'package:screen_locker_pc/gate_window.dart';

void main(List<String> arguments) => runLock(lockerErrors(), (run) {
  final user = Platform.environment['HOME'] ?? '/';
  final home = LockerHome(user, code: '$user/src/screen-locker/screen_locker');
  return LockProgram(
    LockerParts(home),
    isDemo: arguments.contains('--demo'),
    screen: GtkXScreen(),
  ).run(run.show);
});
