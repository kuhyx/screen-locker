/// The status of this week as text, for a terminal.
///
/// Claude runs it after a workout, so it also takes the runs that are new.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/run_backfill.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';
import 'package:screen_locker_pc/src/earned/weekly_streak.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart' show mondayOf;
import 'package:screen_locker_pc/src/status/snapshot.dart' show dayLabel;

const _heatSkip = 'heat_skip';

/// So many characters of a source fit into a line.
const _sourceLength = 45;

/// Writes the status.
class StatusText {
  /// Writes each line with [emit]; [runs] pays the runs that it finds.
  const new({
    required this.config,
    required this.pools,
    required this.runs,
    required this.emit,
  });

  /// The shutdown times.
  final ShutdownConfig config;

  /// The sick days.
  final DayPools pools;

  /// Takes the runs of this week.
  final RunBackfill runs;

  /// Writes one line.
  final void Function(String line) emit;

  LockerHome get _home => config.home;

  LogFile get _log => LogFile(_home.log, warn: _home.warn);

  /// Writes all of it.
  Future<void> write() async {
    final today = _home.today();
    final log = _log.credited();
    final sick = await pools.workoutOffDays();
    emit('=== Weekly Workout Status ===');
    for (var day = mondayOf(today); day <= today; day += 1) {
      _dayLines(
        day,
        log['$day'] ?? const [],
        isSick: sick.contains(day),
      ).forEach(emit);
    }
    emit('');
    final count = await _takeRuns(_countIn(log), today);
    emit('');
    final streak = WeeklyStreak(_home);
    final early = streak.isEarlyBirdLonger ? 'Yes — until 09:00' : 'No';
    emit('  Streak (5+ wks)     : ${streak.streak}');
    emit('  Early-bird extended : $early');
    emit('  Heat skips (month)  : ${_heatSkips(log, today)}');
    emit('');
    emit('  ${_distance(count)}');
    if (_tonight(today) case final time?) {
      emit('  Shutdown tonight    : $time');
    }
  }

  int _countIn(WorkoutLog log) =>
      countWeeklyWorkouts(log, today: _home.today(), warn: _home.warn);

  String? _tonight(Day today) => switch (config.read()) {
    final times? => hhmm(times.on(today)),
    null => null,
  };

  static Iterable<String> _dayLines(
    Day day,
    List<Entry> entries, {
    required bool isSick,
  }) {
    final label = '  ${dayLabel(day)}';
    if (entries.isEmpty) {
      return ['$label  ${isSick ? '✗  sick_day' : '—  no entry'}'];
    }
    return entries.map((entry) {
      final data = dataOf(entry) ?? const {};
      final type = data.containsKey('type') ? pythonStrOf(data['type']) : '?';
      final source = pythonTruthOf(data['source'])
          ? pythonStrOf(data['source'])
          : '';
      final short = String.fromCharCodes(source.runes.take(_sourceLength));
      final mark = countedTypes.contains(type) ? '✓' : '✗';
      return '$label  $mark  $type${short.isEmpty ? '' : '  ($short)'}';
    });
  }

  /// Takes the runs that the log does not have; returns the workouts of this
  /// week, which were [before].
  Future<int> _takeRuns(int before, Day today) async {
    final filled = await runs.fillWeek();
    if (filled == 0) {
      emit('  No new workouts found via RunnerUp scan.');
      return before;
    }
    emit('  Auto-filled $filled workout(s) from RunnerUp exports.');
    if (_tonight(today) case final time?) emit('  Shutdown tonight: $time.');
    return _countIn(_log.credited());
  }

  /// How often the heat was an excuse this month, and when last.
  static String _heatSkips(WorkoutLog log, Day today) {
    final month = '$today'.substring(0, 7);
    final skips = [
      for (final MapEntry(key: day, value: entries) in log.entries)
        if (day.startsWith(month))
          for (final entry in entries)
            if (dataOf(entry) case final data? when data['type'] == _heatSkip)
              (day: day, degrees: data['temperature_celsius'] ?? '?'),
    ];
    if (skips.isEmpty) return '0';
    final last = skips.reduce(
      (best, skip) => skip.day.compareTo(best.day) > 0 ? skip : best,
    );
    final degrees = pythonStrOf(last.degrees);
    return '${skips.length} (last: ${last.day}, $degrees°C)';
  }

  static String _distance(int count) {
    const minimum = weeklyWorkoutMinimum;
    if (count < minimum) {
      return 'Need ${minimum - count} more to reach the minimum '
          '($minimum).';
    }
    return count > minimum
        ? '$count/$minimum — ${count - minimum} above minimum!'
        : 'Weekly minimum met exactly ($minimum/$minimum).';
  }
}
