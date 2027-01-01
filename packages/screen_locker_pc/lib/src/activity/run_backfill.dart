/// Writes the exported runs and walks of a day into the log.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/activity/run_exports.dart';
import 'package:screen_locker_pc/src/ledger/progress.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// Gets each workout that is new in the log, and the entries its day had
/// before it.
typedef OnWritten = Future<void> Function(
  Map<String, Object?> data,
  List<Entry> before,
);

/// An activity that is a workout of its own, and when it ended.
typedef _Extra = ({int end, Activity activity});

/// Fills the log of [home].
class RunBackfill {
  /// Creates it for one pass; [onWritten] pays what is new.
  new(this.home, {this.onWritten});

  /// The log, the exports and the clock.
  final LockerHome home;

  /// Pays what is new.
  final OnWritten? onWritten;

  late final RunExports _exports = RunExports(home);

  /// Fills each day of this week up to today; says how many days got one.
  Future<int> fillWeek() async {
    if (!_exports.isHere) return 0;
    final today = home.today();
    var filled = 0;
    for (var day = today - (today.weekday - 1); day <= today; day += 1) {
      if (await fillDay(day)) filled++;
    }
    return filled;
  }

  /// Writes the workouts of [day] that the log does not have; says whether
  /// there were any.
  Future<bool> fillDay(Day day) async {
    final log = LogFile(home.log, warn: home.warn).load();
    final found = _exports.endingOn(day, credited: _creditedEnds(log));
    if (found.isEmpty) return false;
    final (:first, :extras) = _split(day, found, log['$day'] ?? const []);
    final sum = ActivityDay.of(first);
    if (!sum.qualifies) {
      home.warn('The runs of $day do not count yet: ${sum.shortfall}');
      await recordProgress(WorkoutLedger(home), day, sum);
      return false;
    }
    var isFilled = await _write(day, _dataOf(sum));
    for (final (:end, :activity) in extras) {
      final data = _dataOf(ActivityDay.of([activity]));
      data['workout_id'] = '$runnerUpType:$day#$end';
      isFilled = await _write(day, data) || isFilled;
    }
    return isFilled;
  }

  Future<bool> _write(Day day, Map<String, Object?> data) async {
    final (:isNew, :before) = await LogWriter(home).add(day, data);
    if (!isNew) return false;
    home.tell('Wrote a run of $day down: ${data['source']}');
    await onWritten?.call(data, before);
    return true;
  }

  static Map<String, Object?> _dataOf(ActivityDay sum) => {
    'type': runnerUpType,
    'source': 'Auto-scanned: ${sum.message}',
    'distance_km': double.parse(pythonFixed(sum.km, 2)),
    'duration_minutes': double.parse(pythonFixed(sum.movingMinutes, 1)),
    'completed_at': sum.completedAt,
    if (sum.allWalks) 'activity': 'walking',
  };

  /// The day under which the log has each end of a run.
  Map<double, String> _creditedEnds(WorkoutLog log) {
    final ends = <double, String>{};
    for (final MapEntry(key: day, value: entries) in log.entries) {
      for (final entry in entries) {
        final data = dataOf(entry);
        if (data?['type'] != runnerUpType) continue;
        final end = _endOf(data);
        if (end != null) ends.putIfAbsent(end, () => day);
      }
    }
    return ends;
  }

  double? _endOf(Map<String, Object?>? data) => switch (data?['completed_at']) {
    final num end => end.toDouble(),
    final String end => pythonFloatOf(end),
    _ => null,
  };

  /// The activities of the first workout of [day], and those that are long
  /// enough to be a workout of their own. Shorter ones only add up. The one
  /// that made the first workout complete is never an extra.
  ({List<Activity> first, List<_Extra> extras}) _split(
    Day day,
    List<Activity> found,
    List<Entry> logged,
  ) {
    final firstEnd = '$day'.compareTo(extraRolloverFrom) < 0
        ? null
        : _loggedFirst(logged) ?? ActivityDay.of(found).completedAt;
    if (firstEnd == null) return (first: found, extras: const []);
    final first = <Activity>[];
    final extras = <int, Activity>{};
    for (final activity in found) {
      final end = activity.endedAt?.truncate();
      if (end == null ||
          end == firstEnd.truncate() ||
          !ActivityDay.of([activity]).qualifies) {
        first.add(activity);
      } else {
        extras.putIfAbsent(end, () => activity);
      }
    }
    return (
      first: first,
      extras: [
        for (final end in extras.keys.toList()..sort())
          (end: end, activity: extras[end]!),
      ],
    );
  }

  /// When the run ended that the log has as the first workout of a day.
  double? _loggedFirst(List<Entry> logged) {
    for (final entry in logged) {
      final data = dataOf(entry);
      if (data?['type'] == runnerUpType &&
          !pythonTruthOf(data?['workout_id'])) {
        return _endOf(data);
      }
    }
    return null;
  }
}
