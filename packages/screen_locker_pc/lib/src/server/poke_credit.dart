/// Pays workouts that came straight from the phone or through the stream.
///
/// They go the same way as a workout of the sync; no reward is worked out here.
library;

import 'package:screen_locker_pc/src/credit/workout_credit.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';
import 'package:screen_locker_pc/src/earned/tonight.dart';
import 'package:screen_locker_pc/src/earned/weekly_streak.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/python_repr.dart';
import 'package:screen_locker_pc/src/sync/session_ingest.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';

/// What one workout from the phone brought; the phone shows the [reason].
class PokeOutcome {
  /// Creates it.
  const new(
    this.reason, {
    this.isOk = true,
    this.isCredited = false,
    this.isDuplicate = false,
  });

  /// Whether the workout counts.
  final bool isOk;

  /// Whether it earned time.
  final bool isCredited;

  /// Whether the log had it before.
  final bool isDuplicate;

  /// What happened, as a sentence.
  final String reason;
}

/// What a batch brought: the ids that are new, and how many earned time.
typedef BatchOutcome = ({List<String> ingested, int credited});

/// Pays what arrives. The caller lets only one call run at a time.
class PokeCredit {
  /// Pays through [credit]. [manual] takes workouts that were written down by
  /// hand, [takeDue] those of this PC whose day has come.
  new(this.credit, {required this.manual, required this.takeDue});

  /// What pays a workout.
  final WorkoutCredit credit;

  /// Takes the workouts that were written down by hand.
  final Ingest manual;

  /// Takes those of this PC that were written down ahead, without a network.
  final Future<void> Function() takeDue;

  Tonight get _tonight => credit.tonight;

  /// The files and the clock.
  LockerHome get home => _tonight.config.home;

  late final Ingest _sessions = SessionIngest(home).ingest;

  /// The shutdown of today as `HH:MM`; null when the config cannot be read.
  String? get shutdown => switch (_tonight.config.read()) {
    null => null,
    final times => hhmm(times.on(home.today())),
  };

  /// What the lock does first on a new day, in the same order.
  Future<void> _startDay() async {
    for (final message in WeeklyStreak(home).processWeek()) {
      home.tell('Weekly reward: $message');
    }
    await _tonight.resetIfNewDay();
    await takeDue();
  }

  /// Takes one session of the phone.
  Future<PokeOutcome> one(String id, Payload payload) async {
    await _startDay();
    if (_problemOf(id, payload) case final problem?) {
      home.warn('Workout poke not credited: $problem');
      return PokeOutcome(problem, isOk: false);
    }
    final (:ingested, :results) = await _take(_sessions, [(id, payload)]);
    if (ingested.isEmpty) {
      final reason =
          "session $id is already in the PC's log (the sync or an earlier poke "
          'got there first); nothing new to credit';
      home.tell('Workout poke duplicate: $reason');
      return PokeOutcome(reason, isDuplicate: true);
    }
    final result = results.single;
    if (result.wasCounted) {
      final reason =
          "session $id was logged, but today's slot for it was already paid by "
          'another copy of the same workout; no extra time';
      home.warn('Workout poke not credited: $reason');
      return PokeOutcome(reason);
    }
    final reason = switch (result.movedTo) {
      null => 'workout credited',
      final day => 'today already has a workout; this one counts for $day',
    };
    home.tell('Workout poke session $id: $reason');
    return PokeOutcome(reason, isCredited: true);
  }

  /// Takes sessions from the stream.
  Future<BatchOutcome> sessions(Iterable<SyncedRecord> records) =>
      _batch(_sessions, records, 'session');

  /// Takes workouts from the stream that were written down by hand.
  Future<BatchOutcome> manuals(Iterable<SyncedRecord> records) =>
      _batch(manual, records, 'manual workout');

  Future<BatchOutcome> _batch(
    Ingest ingest,
    Iterable<SyncedRecord> records,
    String what,
  ) async {
    await _startDay();
    final (:ingested, :results) = await _take(ingest, records);
    final credited = results.where((result) => !result.wasCounted).length;
    if (results.length > credited) {
      home.warn(
        '${results.length - credited} streamed $what(s) were logged but earned '
        "no time: today's slot was already paid by another copy of the same "
        'workout',
      );
    }
    return (ingested: ingested, credited: credited);
  }

  Future<({List<String> ingested, List<CreditResult> results})> _take(
    Ingest ingest,
    Iterable<SyncedRecord> records,
  ) async {
    final results = <CreditResult>[];
    final ingested = await ingest(
      records,
      onIngested: (entry, before) async =>
          results.add(await credit.payWritten(before, entry)),
    );
    return (ingested: ingested, results: results);
  }

  /// Why a session can never count. The ingest only says which are new, so a
  /// refused one would look like one that the log has.
  static String? _problemOf(String id, Payload payload) {
    if (sessionDay(payload) == null) {
      final date = pythonReprOfAny(payload['date']);
      return 'session $id has no usable date ($date), so it cannot count';
    }
    final (:counts, :reason) = checkSession(payload);
    return counts ? null : 'session $id does not count: $reason';
  }
}
