/// How far a workout got that is too short yet, as a row of the ledger.
library;

import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/signed/signed_rows.dart';

/// The further one of the distance and the time of [sum], as done and target;
/// the distance when both are as far. Null when nothing was done.
({int done, int target})? progressOf(ActivityDay sum) {
  const metres = minimumKm * 1000 ~/ 1;
  const seconds = workoutMinutes * 60;
  final far = min(max(sum.metres, 0).truncate(), metres);
  final long = min(max(sum.movingSeconds, 0).truncate(), seconds);
  final isFar = far * seconds >= long * metres;
  final progress = isFar
      ? (done: far, target: metres)
      : (done: long, target: seconds);
  return progress.done > 0 ? progress : null;
}

/// The row, without signature, of [progress] on [day].
SignedRow progressRow(Day day, ({int done, int target}) progress) => {
  'kind': 'progress',
  'entry_id': 'progress:$day:${progress.done}:${progress.target}',
  'day': '$day',
  'amount': 0,
  'detail': {
    'source': 'workout',
    'for_day': '$day',
    'done': '${progress.done}',
    'target': '${progress.target}',
  },
};

/// Writes down how far [sum] got on [day]. It earns nothing.
Future<void> recordProgress(
  WorkoutLedger ledger,
  Day day,
  ActivityDay sum,
) async {
  final progress = progressOf(sum);
  if (progress != null) await ledger.append([progressRow(day, progress)]);
}
