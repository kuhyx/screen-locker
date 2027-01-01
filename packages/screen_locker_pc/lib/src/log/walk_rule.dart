/// A planned manual walk gives way to the GPS walk that really happened.
///
/// A manual walk of day D does not count when a RunnerUp credit covers D: it is
/// filed under D, or under the next day but started on D. This is worked out on
/// each read and never stored. The signed log keeps both entries.
library;

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';

/// One entry of the log, as it is in the file.
typedef Entry = Map<String, Object?>;

/// The entries of each day.
typedef WorkoutLog = Map<String, List<Entry>>;

/// The type of a workout that was typed in by hand.
const manualType = 'manual_workout';

/// The type of a GPS run or walk.
const runnerUpType = 'runnerup_verified';

final RegExp _dayShape = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// The `workout_data` of [entry], if it is an object.
Map<String, Object?>? dataOf(Entry entry) {
  final data = entry['workout_data'];
  return data is Map<String, Object?> ? data : null;
}

/// Whether [data] is a manual workout whose activity is a walk.
bool isManualWalk(Object? data) =>
    data is Map<String, Object?> &&
    data['type'] == manualType &&
    (data.containsKey('activity_type')
            ? pythonStrOf(data['activity_type'])
            : '')
        .toLowerCase()
        .contains('walk');

/// The id of a manual entry in the sync: its own, or one made from its start.
String manualRecordId(String day, Entry entry) {
  final stored = entry['workout_id'];
  if (stored is String && stored.isNotEmpty) return stored;
  final data = dataOf(entry);
  final start = data != null && data.containsKey('start_time')
      ? pythonStrOf(data['start_time'])
      : '';
  return 'manual:${day}T$start';
}

/// The walk rule, with the place where a warning goes.
class WalkRule {
  /// Creates it.
  const new(this.warn);

  /// Where a warning goes.
  final GateLog warn;

  /// For each day that a GPS walk or run covers, the id of that credit. A key
  /// that is no date covers itself only.
  Map<String, String> walkedDays(WorkoutLog log) {
    final covered = <String, String>{};
    for (final MapEntry(key: day, value: entries) in log.entries) {
      for (final entry in entries) {
        final data = dataOf(entry);
        if (data == null || data['type'] != runnerUpType) continue;
        final stored = entry['workout_id'];
        final gps = stored is String && stored.isNotEmpty
            ? stored
            : '$runnerUpType:$day';
        covered.putIfAbsent(day, () => gps);
        final own = _dayOf(day);
        final start = own == null ? null : _startDay(data);
        // Only the day right before: a walk over two midnights is bad data.
        if (start != null && start == own! - 1) {
          covered.putIfAbsent('$start', () => gps);
        }
      }
    }
    return covered;
  }

  /// The id of each manual walk that gives way, with the credit it yields to.
  Map<String, String> supersededIds(WorkoutLog log) {
    final covered = walkedDays(log);
    return {
      for (final MapEntry(key: day, value: entries) in log.entries)
        if (covered[day] case final gps?)
          for (final entry in entries)
            if (isManualWalk(entry['workout_data']))
              manualRecordId(day, entry): gps,
    };
  }

  /// A copy of [log] without these walks; a day that gets empty goes.
  WorkoutLog drop(WorkoutLog log) {
    final covered = walkedDays(log);
    final kept = <String, List<Entry>>{};
    for (final MapEntry(key: day, value: entries) in log.entries) {
      if (!covered.containsKey(day)) {
        kept[day] = [...entries];
        continue;
      }
      final left = [
        for (final entry in entries)
          if (!isManualWalk(entry['workout_data'])) entry,
      ];
      if (left.isNotEmpty) kept[day] = left;
    }
    return kept;
  }

  /// [drop] for the entries of one day.
  List<Entry> dropOfDay(List<Entry> entries, [String day = 'day']) =>
      drop({day: entries})[day] ?? const [];

  Day? _dayOf(String text) {
    if (!_dayShape.hasMatch(text)) return null;
    final day = Day.tryParse(text);
    if (day == null) {
      warn(
        'Log day ${pythonReprOf(text)} is shaped like a date but is not one; '
        'its GPS walk covers only that key',
      );
    }
    return day;
  }

  /// The day the activity began: its end less the time in motion.
  Day? _startDay(Map<String, Object?> data) {
    final end = _number(data['completed_at'], 'completed_at');
    final minutes = _number(data['duration_minutes'], 'duration_minutes');
    if (end == null || minutes == null) return null;
    return dayOfSeconds(end - minutes * 60);
  }

  double? _number(Object? value, String field) {
    if (value is num) return value.toDouble();
    if (value is! String) return null;
    final number = double.tryParse(value.trim());
    if (number == null) {
      warn(
        'RunnerUp $field ${pythonReprOf(value)} is not a number; the credit '
        'covers only the day it is filed under',
      );
    }
    return number;
  }
}
