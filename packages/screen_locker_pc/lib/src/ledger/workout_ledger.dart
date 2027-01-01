/// The workout's signed credits, which `earned_time` reads in every app.
///
/// One row for each credit of the log, and one for each rest day. A row that is
/// there already is never written again.
library;

import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/file_lock.dart';
import 'package:screen_locker_pc/src/ledger/workout_time.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/signed/signed_rows.dart';

const Map<String, String> _sources = {
  runnerUpType: 'runnerup_tcx',
  phoneWorkoutType: 'stronglifts',
  pcWorkoutType: 'stronglifts',
  manualType: 'manual',
};

/// Writes the ledger.
class WorkoutLedger {
  /// Over the ledger of [home].
  new(this.home);

  /// The files, the key and the warnings.
  final LockerHome home;

  late final _rows = SignedRows(
    home,
    home.workoutLedger,
    label: 'Workout ledger',
  );

  /// The row, without signature, for the entry at [place] of [day]; null when
  /// it earns nothing.
  ///
  /// Entries that share a credit share the row: its id is that of the first.
  SignedRow? creditRow(String day, List<Entry> entries, int place) {
    final siblings = dayWorkoutIndex(entries);
    final slot = creditSlot(day, place, entries[place], siblings);
    if (slot == null) return null;
    final members = [
      for (final (at, entry) in entries.indexed)
        if (creditSlot(day, at, entry, siblings) == slot) entry,
    ];
    final owner = members.first;
    final time = WorkoutTime(home);
    final on = Day.parse(day);
    // The session of the PC knows how long it was; its copy from the phone
    // does not.
    final ends = [for (final entry in members) ?time.realEnd(entry, on)];
    final done = ends.isEmpty ? time.doneAt(owner, on) : ends.reduce(min);
    if (done == null) {
      home.warn('Workout on $day has no usable time; no ledger row');
      return null;
    }
    final id = owner['workout_id'];
    final type = dataOf(owner)?['type'];
    return {
      'kind': 'credit',
      'entry_id': pythonTruthOf(id) ? pythonStrOf(id) : '${slot.$1}:${slot.$2}',
      'day': day,
      'detail': {
        'completed_at': pythonFloat(done),
        'source': _sources[type] ?? pythonStrOf(type),
      },
    };
  }

  /// The row, without signature, for the rest day [day].
  SignedRow restRow(Day day, double declaredAt) => {
    'kind': 'credit',
    'entry_id': 'rest:$day',
    'day': '$day',
    'detail': {
      'completed_at': pythonFloat(secondsOf(day.start)),
      'declared_at': pythonFloat(declaredAt),
      'source': 'rest_day',
    },
  };

  /// Signs and appends each of [rows] that is not there; says how many were
  /// new.
  ///
  /// The credit in the log stands even if this fails.
  Future<int> append(Iterable<SignedRow> rows) async {
    if (!home.hasKey) return 0;
    try {
      _rows.file.parent.createSync(recursive: true);
      return await withFileLock(_rows.file, () async => _append(rows));
    } on Exception catch (error) {
      home.warn('Workout ledger ${_rows.file.path} NOT updated: $error');
      return 0;
    }
  }

  int _append(Iterable<SignedRow> rows) {
    final existing = _rows.read();
    if (existing == null) return 0;
    final fresh = _notIn(existing, rows);
    if (fresh.isEmpty || !fresh.every(_rows.sign)) return 0;
    return _rows.write([...existing, ...fresh]) ? fresh.length : 0;
  }

  /// Those of [rows] that are not there; all of them if it cannot be read.
  List<SignedRow> missing(Iterable<SignedRow> rows) =>
      _notIn(_rows.read() ?? const [], rows);

  static List<SignedRow> _notIn(
    List<Object?> existing,
    Iterable<SignedRow> rows,
  ) {
    final seen = {
      for (final row in existing.whereType<Entry>()) row['entry_id'],
    };
    return [
      for (final row in rows)
        if (seen.add(row['entry_id'])) row,
    ];
  }

  /// Writes the newest entry of [day] down, if it earns a credit.
  Future<void> recordNewest(String day, List<Entry> entries) async {
    final row = creditRow(day, entries, entries.length - 1);
    if (row != null) await append([row]);
  }
}
