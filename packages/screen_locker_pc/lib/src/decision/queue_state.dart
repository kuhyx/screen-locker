/// Who holds the screen while this lock waits for it: `queue_state.json`.
///
/// A lock that waits for the alarm looks like one that hangs, and cannot be
/// asked. So it writes this file, and no file means that nothing waits.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart' show utcIsoText;
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// Reads and writes the wait.
class QueueState {
  /// Over the file of [home].
  const new(this.home);

  /// The file and the clock.
  final LockerHome home;

  StateFile get _file =>
      StateFile(home, home.queueState, label: 'Wait for the screen');

  /// Says that the lock has waited [seconds] for [blockedBy]; nobody means
  /// that the wait is over.
  void publish(List<String> blockedBy, double seconds) {
    if (blockedBy.isEmpty) return clear();
    _file.write({
      'blocked_by': blockedBy,
      'elapsed_seconds': (seconds * 10).roundToDouble() / 10,
      'updated': utcIsoText(home.now()),
    }, indent: null);
  }

  /// Ends the wait.
  void clear() {
    try {
      if (home.queueState.existsSync()) home.queueState.deleteSync();
    } on FileSystemException catch (error) {
      home.warn('The status may still say that the lock waits: $error');
    }
  }

  /// The wait of now, or null.
  Map<String, Object?>? read() {
    final state = _file.read();
    return state.isEmpty ? null : state;
  }
}

/// The names in a [wait] that hold the screen.
List<Object?> holdersIn(Map<String, Object?> wait) =>
    switch (wait['blocked_by']) {
      final List<Object?> names => names,
      _ => const [],
    };
