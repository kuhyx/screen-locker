/// Takes the runs and walks that another PC checked from the sync.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/activity/run_backfill.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// A record of the sync: its id, and what it holds.
typedef SyncedRecord = (String id, Map<String, Object?> payload);

const _copied = [
  'source',
  'distance_km',
  'duration_minutes',
  'completed_at',
  'activity',
];

/// Writes each of [records] into the log that is long enough and not there
/// yet; returns the ids of those.
///
/// They come oldest first, so the first run of a day is written before its
/// extra one.
Future<List<String>> ingestRuns(
  LockerHome home,
  Iterable<SyncedRecord> records, {
  OnWritten? onWritten,
}) async {
  final taken = <String>[];
  for (final (id, payload) in records) {
    final date = payload['date'];
    final day = date is String ? Day.tryParse(date) : null;
    if (day == null || day > home.today()) {
      home.warn('The synced run $id has the date $date: it does not count');
      continue;
    }
    final why = _problem(payload);
    if (why != null) {
      home.warn('The synced run $id of $day does not count: $why');
      continue;
    }
    final data = <String, Object?>{
      'type': runnerUpType,
      for (final key in _copied)
        if (payload.containsKey(key)) key: payload[key],
      'origin': 'sync',
      // The first run of a day has no id of its own, as on the other PC.
      if (id != '$runnerUpType:$day') 'workout_id': id,
    };
    final (:isNew, :before) = await LogWriter(home).add(day, data);
    if (!isNew) continue;
    taken.add(id);
    await onWritten?.call(data, before);
  }
  return taken;
}

/// Why this PC does not take the run, or null: it holds it to the same rule.
String? _problem(Map<String, Object?> payload) {
  final (km, minutes) = (payload['distance_km'], payload['duration_minutes']);
  if (km is! num || minutes is! num) {
    return 'it has no distance_km and duration_minutes to check';
  }
  if (farEnough(km.toDouble()) || longEnough(minutes.toDouble())) return null;
  return '$km km in $minutes min is too short';
}
