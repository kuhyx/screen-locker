/// Whether the lock can come at all, for `/api/health`.
///
/// Each value is here because its absence once went unseen for days.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/decision/trail.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// What `/api/health` answers. [canAsk] says whether systemd can be asked.
Future<Map<String, Object?>> healthPayload(
  LockerHome home,
  ArmedState armed, {
  required bool canAsk,
}) async {
  final states = canAsk ? await armed.states() : const <UnitState>[];
  // scripts/disarm_guard.sh writes it.
  final marker = File('${home.home}/.local/share/screen_locker/DISARMED');
  final isOff = marker.existsSync();
  return {
    // "Not checked" must never look like "fine".
    'timers_checked': canAsk,
    'timers': [
      for (final state in states)
        {
          'name': state.name,
          'enabled': state.enabled,
          'scheduled': state.scheduled,
          'armed': state.armed,
          'describe': state.describe(),
        },
    ],
    'armed': canAsk && !isOff && states.every((state) => state.armed),
    'disarmed': isOff,
    'disarm_marker': marker.path,
    'log_file': home.log.path,
    'log_age_seconds': _logAge(home),
    'decision_log_file': home.decisions.path,
    'last_decision_age_seconds': _decisionAge(home),
  };
}

double? _logAge(LockerHome home) {
  final stat = home.log.statSync();
  if (stat.type == FileSystemEntityType.notFound) {
    home.warn('No workout log at ${home.log.path}; its age is unknown');
    return null;
  }
  return secondsOf(home.clock()) - secondsOf(stat.modified);
}

/// The age of the newest decision: a lock that stopped goes quiet, and nothing
/// else says so.
double? _decisionAge(LockerHome home) {
  final all = DecisionTrail(home).read();
  if (all.isEmpty) return null;
  final newest = all.last;
  // Of a repeated one `timestamp` is the first time, which may be hours ago.
  final stamp = newest.containsKey('last_timestamp')
      ? newest['last_timestamp']
      : newest['timestamp'];
  if (stamp is! String) return null;
  final moment = pythonInstantOf(stamp);
  if (moment == null) {
    home.warn('The newest decision has the time $stamp; its age is unknown');
    return null;
  }
  return secondsOf(home.clock()) - secondsOf(moment);
}
