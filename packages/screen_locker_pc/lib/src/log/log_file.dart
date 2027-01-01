/// Reads `log.json`, the signed log of all workouts.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// The log in [file]. A log that cannot be read counts as empty, so the lock
/// comes; [warn] says so.
class LogFile {
  /// Creates it.
  const new(this.file, {required this.warn});

  /// Where it is.
  final File file;

  /// Where a warning goes.
  final GateLog warn;

  /// What is in the file: a day has one entry (old) or a list of them.
  Map<String, Object?> raw() {
    if (!file.existsSync()) return {};
    final Object? read;
    try {
      read = pythonJsonDecodeBytes(file.readAsBytesSync());
    } on Exception catch (error) {
      warn(
        'Could not read the workout log at ${file.path} ($error): treating it '
        'as EMPTY, so NO workouts count and the lock will fire until it is '
        'readable',
      );
      return {};
    }
    if (read is Map<String, Object?>) return read;
    warn(
      'Workout log at ${file.path} is not an object of dates: treating it as '
      'EMPTY, so NO workouts count',
    );
    return {};
  }

  /// The entries of each day, done on that day. Without [withSuperseded] the
  /// manual walks that gave way are left out; a writer needs them.
  WorkoutLog load({bool withSuperseded = false}) {
    final log = {
      for (final MapEntry(key: day, :value) in raw().entries)
        if (value is List)
          day: [...value.whereType<Entry>()]
        else if (value is Entry)
          day: [value],
    };
    return withSuperseded ? log : WalkRule(warn).drop(log);
  }

  /// The entries of each day that they COUNT for.
  WorkoutLog credited() => rollExtras(load(), warn: warn);
}
