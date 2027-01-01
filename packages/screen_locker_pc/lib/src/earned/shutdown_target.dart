/// The shutdown of a day, worked out again from all that was earned.
///
/// Each live credit adds to the config, so the config is equal to this sum
/// until the next day begins.
library;

import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/earned/gates.dart';
import 'package:screen_locker_pc/src/ledger/workout_time.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/signed/rest_days.dart';

/// The result of a day, and whether it is a rest day.
typedef ShutdownTarget = ({Resolution resolution, bool restDay});

/// Reads what was earned. It writes nothing.
class TargetReader {
  /// Over the ledgers of [gates].
  new(this.gates) : rest = RestDays(gates.home);

  /// The gates and the home folder.
  final Gates gates;

  /// The rest days.
  final RestDays rest;

  LogFile get _log => LogFile(gates.home.log, warn: gates.home.warn);

  /// How many workouts count for [day].
  int workoutsOn(Day day) =>
      countDayCredits('$day', _log.credited()['$day'] ?? const []);

  /// The shutdown of [day]. A rest day stands in for the first workout, and
  /// never for a further one.
  Future<ShutdownTarget> of(Day day) async {
    final restDay = rest.contains(day);
    final workouts = workoutsOn(day);
    final resolution = gates.earned.resolve(
      {
        ...await gates.answers(day),
        workout.name: restDay ? max(workouts, 1) : workouts,
      },
      day: day,
      among: gates.earned.earnersFor(day),
      sick: await gates.pools.sick.isSickDay(day),
      firstCredits: gates.firstCredits(day),
      progress: await gates.progress(day),
    );
    return (resolution: resolution, restDay: restDay);
  }

  /// When the first thing of [day] was done, in unix seconds.
  Future<double?> firstDoneAt(Day day) async {
    final entries = _log.credited()['$day'] ?? const [];
    final siblings = dayWorkoutIndex(entries);
    final time = WorkoutTime(gates.home);
    final times = [
      for (final gate in gates.on(day)) ?await gates.firstCreditTime(gate, day),
      for (final (place, entry) in entries.indexed)
        if (creditSlot('$day', place, entry, siblings) != null)
          ?time.doneAt(entry, day),
      // The row of a rest day has the time of midnight: nothing was done then.
      if (!rest.contains(day)) ?await gates.firstCreditTime(workout, day),
    ].where((time) => dayOfSeconds(time) == day);
    return times.isEmpty ? null : times.reduce(min);
  }
}
