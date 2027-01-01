/// Adds a workout to the signed log. Every writer goes through here, so the
/// signed ledger misses none.
library;

import 'package:gatelock/gatelock.dart' show utcIsoText;
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/file_lock.dart';
import 'package:screen_locker_pc/src/ledger/settle.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// Whether the workout was new, and the entries that its day had before it. One
/// that is not new earns nothing.
typedef Recorded = ({bool isNew, List<Entry> before});

/// Writes the log of [home].
class LogWriter {
  /// Creates it.
  const new(this.home);

  /// The files, the key and the clock.
  final LockerHome home;

  /// Signs [data] and adds it to [day], unless the log has it on any day. The
  /// id names the day, and a copy may come back under another day.
  ///
  /// It holds the lock of the log: two passes that see one run missing would
  /// both pay it.
  Future<Recorded> add(Day day, Map<String, Object?> data) =>
      withFileLockIfFree(home.log, () => _add('$day', data), warn: home.warn);

  Future<Recorded> _add(String day, Map<String, Object?> data) async {
    // With the walks that gave way: this writes the whole file again.
    final log = LogFile(home.log, warn: home.warn).load(withSuperseded: true);
    final walks = WalkRule(home.warn);
    final entries = log.putIfAbsent(day, () => []);
    final before = walks.drop(log)[day] ?? const <Entry>[];
    final id = workoutIdOf(day, data);
    if (id != null && _hasId(log, id)) return (isNew: false, before: before);
    final entry = <String, Object?>{
      'timestamp': utcIsoText(home.now()),
      'workout_data': data,
      'workout_id': ?id,
    };
    if (home.integrity.sign(entry) case final signature?) {
      entry['hmac'] = signature;
    } else {
      home.warn('No signing key; the workout of $day is saved unsigned');
    }
    entries.add(entry);
    final file = StateFile(home, home.log, label: 'Workout log');
    if (file.write(log)) {
      final counted = walks.drop(log)[day] ?? const <Entry>[];
      if (counted.isNotEmpty) {
        await WorkoutLedger(home).recordNewest(day, counted);
      }
      final settle = Settle(home);
      await settle.replacedWalks(log);
      await settle.movedExtras(log);
    }
    return (isNew: true, before: before);
  }

  static bool _hasId(WorkoutLog log, String id) => log.entries.any(
    (day) => day.value.any((entry) => _idOfEntry(day.key, entry) == id),
  );

  /// The id of [entry]; old ones have none, so it is worked out again.
  static String? _idOfEntry(String day, Entry entry) {
    final stored = entry['workout_id'];
    if (pythonTruthOf(stored)) return pythonStrOf(stored);
    if (!entry.containsKey('workout_data')) return null;
    final data = dataOf(entry);
    return data == null ? null : workoutIdOf(day, data);
  }
}

/// The id of the workout [data] of [day]: its own, for a manual one its start,
/// and else its type, as a check finds one workout a day.
String? workoutIdOf(String day, Map<String, Object?> data) {
  final own = data['workout_id'];
  if (pythonTruthOf(own)) return pythonStrOf(own);
  final type = data['type'];
  if (!pythonTruthOf(type)) return null;
  if (type == manualType && data.containsKey('start_time')) {
    final start = pythonStrip(pythonStrOf(data['start_time']));
    if (start.isNotEmpty) return 'manual:${day}T$start';
  }
  return '${pythonStrOf(type)}:$day';
}
