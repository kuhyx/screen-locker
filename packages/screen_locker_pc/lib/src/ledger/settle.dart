/// What a change of the workout log does to the files that keep their own
/// state: the signed ledger, and the deleted records of the sync.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync_io.dart' show loadDeviceIdentity;
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/file_lock.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/signed/signed_rows.dart';
import 'package:screen_locker_pc/src/sync/tombstones.dart';

/// The name that every PC had in the sync before each got its own.
const legacyDeviceId = 'pc';

/// Which records were deleted, and which rows left the ledger.
typedef Retired = ({List<String> deleted, List<String> rows});

/// Settles a log. Each pass is safe to repeat.
class Settle {
  /// Over the files of [home].
  new(this.home);

  /// The files, the key and the warnings.
  final LockerHome home;

  late final _rows = SignedRows(
    home,
    home.workoutLedger,
    label: 'Workout ledger',
  );

  /// Retires each manual walk of [log] that a GPS walk replaced: the phone gets
  /// the manual slot back, and the ledger pays it no more.
  ///
  /// [log] must have these walks still in it. This is never undone.
  Future<Retired> replacedWalks(WorkoutLog log) async {
    final replaced = WalkRule(home.warn).supersededIds(log);
    return (
      deleted: await _delete(replaced),
      rows: await _removeRows(replaced.keys.toSet()),
    );
  }

  Future<List<String>> _delete(Map<String, String> replaced) async {
    if (replaced.isEmpty) return [];
    final String deviceId;
    try {
      final device = await loadDeviceIdentity(
        home.deviceId,
        legacyId: legacyDeviceId,
      );
      deviceId = device.deviceId;
    } on FileSystemException catch (error) {
      home.warn('No sync name; the phone still counts $replaced: $error');
      return [];
    }
    final deleted = Tombstones(home);
    final fresh = <String>[];
    for (final id in replaced.keys.toList()..sort(compareByCodePoint)) {
      final reason = 'manual walk superseded by the GPS walk ${replaced[id]}';
      if (!deleted.add(id, deviceId, reason: reason)) continue;
      home.warn('Deleted $id in the sync: $reason');
      fresh.add(id);
    }
    return fresh;
  }

  Future<List<String>> _removeRows(Set<String> ids) async {
    if (ids.isEmpty) return [];
    return await _change((rows) {
      bool isGone(Object? row) =>
          row is SignedRow &&
          row['kind'] == 'credit' &&
          ids.contains(row['entry_id']);
      final gone = [
        for (final row in rows)
          if (isGone(row)) pythonStrOf((row! as SignedRow)['entry_id']),
      ];
      rows.removeWhere(isGone);
      return gone;
    });
  }

  /// Gives each row of the ledger whose workout counts for another day now that
  /// day. The other apps read the time in the row, so it moves too.
  Future<List<String>> movedExtras(WorkoutLog log) async {
    final wanted = rowsOf(WalkRule(home.warn).drop(log));
    if (wanted.isEmpty || !home.hasKey) return [];
    return await _change((rows) {
      final moved = <String>[];
      for (final (place, row) in rows.indexed) {
        final want = row is SignedRow ? wanted[row['entry_id']] : null;
        if (want == null || (row! as SignedRow)['day'] == want['day']) continue;
        if (!_rows.sign(want)) return [];
        rows[place] = want;
        moved.add(pythonStrOf(want['entry_id']));
      }
      return moved;
    });
  }

  /// The row, without signature, of each credit since the extras move on.
  /// [log] has each workout on the day it was done, the row has the day it
  /// counts for.
  Map<String, SignedRow> rowsOf(WorkoutLog log) {
    final landing = Map<Entry, String>.identity();
    for (final MapEntry(key: day, value: entries) in rollExtras(
      log,
      warn: home.warn,
    ).entries) {
      for (final entry in entries) {
        landing[entry] = day;
      }
    }
    final ledger = WorkoutLedger(home);
    final rows = <String, SignedRow>{};
    for (final MapEntry(key: day, value: entries) in log.entries) {
      if (day.compareTo(extraRolloverFrom) < 0) continue;
      for (final (place, entry) in entries.indexed) {
        final row = ledger.creditRow(day, entries, place);
        final id = row?['entry_id'];
        if (row == null || id is! String || rows.containsKey(id)) continue;
        final lands = landing[entry]!;
        rows[id] = lands == day ? row : _landed(row, Day.parse(lands));
      }
    }
    return rows;
  }

  /// [row] as the credit of [day]. One minute past midnight, so that it never
  /// touches the day before.
  static SignedRow _landed(SignedRow row, Day day) => {
    ...row,
    'day': '$day',
    'detail': {
      ...row['detail']! as Map<String, Object?>,
      'completed_at': pythonFloat(
        secondsOf(DateTime(day.year, day.month, day.day, 0, 1)),
      ),
      'moved_from': row['day'],
    },
  };

  /// Writes the ledger again if [change] names rows that it changed. A failure
  /// is only reported: the log stays the truth, and the next pass tries again.
  Future<List<String>> _change(
    List<String> Function(List<Object?> rows) change,
  ) async {
    if (!_rows.file.existsSync()) return [];
    try {
      return await withFileLock(_rows.file, () async {
        final rows = _rows.read();
        if (rows == null) return [];
        final copy = [...rows];
        final changed = change(copy);
        if (changed.isEmpty || !_rows.write(copy)) return [];
        home.tell('Workout ledger: changed ${changed.join(', ')}');
        return changed;
      });
    } on FileSystemException catch (error) {
      home.warn('Workout ledger ${_rows.file.path} NOT updated: $error');
      return [];
    }
  }
}
