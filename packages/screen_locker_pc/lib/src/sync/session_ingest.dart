/// Takes finished StrongLifts sessions of the sync into the log.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/python_repr.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';

/// Gets each workout that the log did not have, with the entries that its day
/// had before, so the caller can pay it.
typedef OnIngested = Future<void> Function(
  Map<String, Object?> entry,
  List<Entry> before,
);

/// Takes records into the log; returns the ids of the new ones.
typedef Ingest = Future<List<String>> Function(
  Iterable<SyncedRecord> records, {
  required OnIngested onIngested,
});

/// Whether a session counts, and why not or how long it was.
typedef SessionCheck = ({bool counts, String reason});

/// Checks [payload] again on this PC, which is the one that pays.
SessionCheck checkSession(Payload payload) {
  final exercises = payload['exercises'];
  if (exercises is! List<Object?> || exercises.isEmpty) {
    return (counts: false, reason: 'no exercises in the session payload');
  }
  final raw = payload.containsKey('duration_seconds')
      ? payload['duration_seconds']
      : 0;
  final seconds = _numberOf(raw);
  if (seconds == null) {
    return (
      counts: false,
      reason: 'duration_seconds is not a number: ${pythonReprOfAny(raw)}',
    );
  }
  final minutes = seconds / 60;
  if (minutes < acceptedMinutes) {
    // Cut, not rounded: 24:59 would show the hidden length.
    final told = minutes.truncate();
    return (
      counts: false,
      reason: 'only $told min logged, need at least $workoutMinutes min',
    );
  }
  return (counts: true, reason: '${pythonFixed(minutes, 0)} min');
}

/// What the log keeps of a session that counts.
Map<String, Object?> sessionEntry(Payload payload, String reason) {
  final end = pythonTruthOf(payload['succeeded']) ? 'all succeeded' : 'partial';
  final type = payload.containsKey('workout_type')
      ? pythonStrOf(payload['workout_type'])
      : '?';
  final minutes = (_numberOf(payload['duration_seconds']) ?? 0) / 60;
  return {
    'type': pcWorkoutType,
    'source': 'StrongLifts workout $type ($reason, $end)',
    'duration_minutes': pythonFixed(minutes, 1),
    'sync_record_id': payload.containsKey('start_time')
        ? pythonStrOf(payload['start_time'])
        : '',
  };
}

/// The day of [payload], if it has one that can be in the log.
Day? sessionDay(Payload payload) => switch (payload['date']) {
  final String date => Day.tryParse(date),
  _ => null,
};

/// Takes finished sessions.
class SessionIngest {
  /// Into the log of [home].
  const new(this.home);

  /// The files, the key and the clock.
  final LockerHome home;

  /// Writes each session that counts under its own day; see [Ingest]. One that
  /// the log has already changes nothing.
  Future<List<String>> ingest(
    Iterable<SyncedRecord> records, {
    required OnIngested onIngested,
  }) async {
    final ingested = <String>[];
    for (final (id, payload) in records) {
      final day = sessionDay(payload);
      if (day == null) {
        home.warn(
          'Synced session $id has no usable date '
          '(${pythonReprOfAny(payload['date'])}), so it never counts',
        );
        continue;
      }
      final (:counts, :reason) = checkSession(payload);
      if (!counts) {
        home.warn('Synced session $id of $day does not count: $reason');
        continue;
      }
      final entry = sessionEntry(payload, reason);
      final (:isNew, :before) = await LogWriter(home).add(day, entry);
      if (!isNew) continue;
      ingested.add(id);
      await onIngested(entry, before);
    }
    return ingested;
  }
}

double? _numberOf(Object? value) => switch (value) {
  final num number when number.isFinite => number.toDouble(),
  final bool flag => flag ? 1 : 0,
  _ => null,
};
