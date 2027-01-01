/// Takes the workouts by hand that are due into the log.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';
import 'package:screen_locker_pc/src/manual/manual_draft.dart';
import 'package:screen_locker_pc/src/manual/manual_pending.dart';
import 'package:screen_locker_pc/src/python_repr.dart';
import 'package:screen_locker_pc/src/sync/session_ingest.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';

/// Takes them.
class ManualIngest {
  /// Into the log of [home].
  const new(this.home);

  /// The files, the key and the clock.
  final LockerHome home;

  /// Checks each record again on this PC and writes it under its own day; see
  /// [Ingest]. One for a later day waits, and holds its place in the budget.
  Future<List<String>> ingest(
    Iterable<SyncedRecord> records, {
    OnIngested? onIngested,
  }) async {
    final batch = [...records];
    if (batch.isEmpty) return [];
    final ahead = ManualPending(home).daysAhead(batch);
    final taken = <String>[];
    for (final (id, payload) in batch) {
      final ready = _ready(id, payload);
      if (ready == null) continue;
      final (:day, :draft) = ready;
      final pending = {...ahead}..remove(id);
      final over = ManualBudget.of(
        home,
        pending: pending.values,
      ).problemOn(day);
      if (over != null) {
        home.tell('The manual workout $id does not count: $over');
        continue;
      }
      final data = {
        ...draft.toData(),
        'sync_record_id': id,
        // Its own id, as the day of a record can have been put right later:
        // a new one would count it twice.
        'workout_id': id,
      };
      final (:isNew, :before) = await LogWriter(home).add(day, data);
      if (!isNew) continue;
      taken.add(id);
      await onIngested?.call(data, before);
    }
    return taken;
  }

  /// The day and the draft of a record that is due, good and new.
  ({Day day, ManualDraft draft})? _ready(String id, Payload payload) {
    final day = _dueDay(id, payload);
    if (day == null || _isLogged(id)) return null;
    final draft = draftOf(home, id, payload);
    final problem = draft?.problem;
    if (problem != null) {
      home.warn('The manual record $id does not count: $problem');
    }
    return draft == null || problem != null ? null : (day: day, draft: draft);
  }

  Day? _dueDay(String id, Payload payload) {
    if (!isManualPayload(payload)) return null;
    final text = payload['date'];
    final day = text is String ? typedDay(text) : null;
    if (day == null) {
      home.warn(
        'The manual record $id has the date ${pythonReprOfAny(text)}, so it '
        'does not count',
      );
      return null;
    }
    if (day <= home.today()) return day;
    home.tell('The manual workout $id counts from $day on');
    return null;
  }

  /// Whether the log knows [id]; also as a walk that gave way, which would be
  /// paid again.
  bool _isLogged(String id) =>
      idsIn(LogFile(home.log, warn: home.warn).load(withSuperseded: true))
          .contains(id);
}
