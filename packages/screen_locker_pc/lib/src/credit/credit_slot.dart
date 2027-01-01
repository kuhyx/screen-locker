/// What a new workout earns, by the same count as the daily reset.
library;

import 'package:collection/collection.dart';
import 'package:gatelock/gatelock.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// What the newest entry of a day earns.
enum NewCredit {
  /// Nothing: it is no workout that counts.
  none,

  /// The first credit of the day.
  first,

  /// One more, after the first.
  further,

  /// Nothing: another entry of the day is the same workout.
  taken,
}

/// What [data] earns on a day that had the entries [before].
///
/// A manual walk and the GPS walk that replaces it are one, whichever came
/// first.
NewCredit newCreditOf(
  List<Entry> before,
  Map<String, Object?> data, {
  required GateLog warn,
}) {
  // Both counts are of one day, so its name does not matter.
  const day = 'day';
  final walks = WalkRule(warn);
  final entry = <String, Object?>{'workout_data': data};
  final old = walks.dropOfDay(before);
  final count = countDayCredits(day, old);
  final now = countDayCredits(day, walks.dropOfDay([...old, entry]));
  if (now != count) return count == 0 ? NewCredit.first : NewCredit.further;
  return countDayCredits(day, [entry]) == 1 ? NewCredit.taken : NewCredit.none;
}

/// The day that got one more workout through [data], which [log] has.
///
/// On a day that an earlier extra had covered, the workout stays, and the extra
/// moves on: the day it moves to gains. Null if no day did.
String? dayThatGained(
  WorkoutLog log,
  Map<String, Object?> data, {
  required GateLog warn,
}) {
  const equality = DeepCollectionEquality();
  final without = {
    for (final MapEntry(key: day, value: entries) in log.entries)
      day: [
        for (final entry in entries)
          if (!equality.equals(entry['workout_data'], data)) entry,
      ],
  };
  if (log.keys.every((day) => without[day]!.length == log[day]!.length)) {
    warn('The new workout is not in the log; it counts for its own day');
    return null;
  }
  final before = rollExtras(without, warn: warn);
  final after = rollExtras(log, warn: warn);
  final gained = [
    for (final MapEntry(key: day, value: entries) in after.entries)
      if (countDayCredits(day, entries) >
          countDayCredits(day, before[day] ?? const []))
        day,
  ];
  return gained.isEmpty ? null : gained.min;
}
