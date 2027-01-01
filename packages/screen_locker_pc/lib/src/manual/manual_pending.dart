/// The workouts by hand that this PC holds for a later day.
///
/// The log must not have them before, as every counter would count them. This
/// file keeps them in the sync until their day.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:gatelock/gatelock.dart' show utcIsoText;
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';
import 'package:screen_locker_pc/src/state_file.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';
import 'package:screen_locker_pc/src/sync/tombstones.dart';

/// Reads and writes them.
class ManualPending {
  /// Over the files of [home].
  const new(this.home);

  /// The files and the clock.
  final LockerHome home;

  StateFile get _file =>
      StateFile(home, home.manualPending, label: 'Planned manual workouts');

  Map<String, Map<String, Object?>> _load() => {
    for (final MapEntry(key: id, value: row) in _file.read().entries)
      if (row is Map<String, Object?>) id: row,
  };

  bool _save(Map<String, Object?> rows) =>
      _file.write(rows, sortKeys: true, end: '\n');

  /// Holds [payload] as [id]; false when it is held already or the file cannot
  /// be written.
  bool add(String id, Payload payload, String deviceId) {
    final rows = _load();
    if (rows.containsKey(id)) return false;
    final now = home.now();
    return _save({
      ...rows,
      id: {
        'payload': payload,
        'hlc': Hlc.newTick(
          deviceId,
          wallTimeMsOverride: now.millisecondsSinceEpoch,
        ).toStr(),
        'scheduled_at': utcIsoText(now),
      },
    });
  }

  /// Those that are not deleted. They count on their day without a network too.
  List<SyncedRecord> waiting() {
    final deleted = Tombstones(home).records();
    return [
      for (final MapEntry(key: id, value: row) in _load().entries)
        if (row['payload'] case final Payload payload
            when !deleted.containsKey(id))
          (id, payload),
    ];
  }

  /// All of them, for a push. One without a good time is left out: it could
  /// lose against an old copy.
  Map<String, Record> records() {
    final found = <String, Record>{};
    for (final MapEntry(key: id, value: row) in _load().entries) {
      final Hlc stamp;
      try {
        stamp = Hlc.fromStr('${row['hlc']}');
      } on FormatException catch (error) {
        home.warn(
          'The planned workout $id has no good time (${error.message}), so the '
          'phone will not see it',
        );
        continue;
      }
      if (row['payload'] case final Payload payload) {
        found[id] = Record(id: id, fields: {'payload': (payload, stamp)});
      }
    }
    return found;
  }

  /// Drops those that the log has or that somebody deleted, as the sync says in
  /// [deleted]; returns their ids.
  List<String> settle([Iterable<String> deleted = const []]) {
    final rows = _load();
    if (rows.isEmpty) return [];
    final gone = {
      ...deleted,
      ...Tombstones(home).records().keys,
      ..._loggedIds(),
    };
    final settled = [...rows.keys.where(gone.contains)];
    if (settled.isEmpty) return [];
    settled.forEach(rows.remove);
    if (!_save(rows)) return [];
    home.tell('No longer planned: ${settled.join(', ')}');
    return settled;
  }

  /// The day of each of [records] that is still to come, by its id.
  Map<String, Day> daysAhead(Iterable<SyncedRecord> records) {
    final today = home.today();
    final logged = _loggedIds();
    return {
      for (final (id, payload) in records)
        if (isManualPayload(payload) && !logged.contains(id))
          if (payload['date'] case final String text)
            if (typedDay(text) case final day? when day > today) id: day,
    };
  }

  /// The ids in the log, also of the records that came from the sync.
  Set<String> _loggedIds() =>
      idsIn(LogFile(home.log, warn: home.warn).load(withSuperseded: true));
}

/// Every id that [log] knows a workout by.
Set<String> idsIn(WorkoutLog log) => {
  for (final MapEntry(key: day, value: entries) in log.entries)
    for (final entry in entries) ...[
      ?idOfEntry(day, entry),
      if (dataOf(entry)?['sync_record_id'] case final synced
          when pythonTruthOf(synced))
        pythonStrOf(synced),
    ],
};
