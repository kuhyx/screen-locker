/// How many workouts written down by hand still fit.
///
/// Two counts limit them: the calendar week from Monday to Sunday, and any 30
/// days in a row. Both go by the day of the workout, not by today: a full week
/// can still plan the next one, and a workout of tomorrow is not free.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// So many fit into a calendar week.
const manualPerWeek = 2;

/// So many fit into any [_monthDays] days in a row.
const manualPerMonth = 10;

/// A workout can be planned for so many days ahead.
const manualDaysAhead = 7;

const _monthDays = 30;

/// How full the week and the fullest month around a day are.
typedef BudgetUsage = ({int week, int month});

/// The day of a workout as somebody typed it, or null.
Day? typedDay(String text) => dayOfKey(pythonStrip(text));

/// Why no workout can be written down for [text], or null. A day in the past
/// would be the easiest way to make up a missed week.
String? dayProblem(String text, {required Day today}) {
  final day = typedDay(text);
  if (day == null) return 'Workout date must be YYYY-MM-DD';
  final ahead = day.since(today);
  if (ahead < 0) {
    return 'Workout date ${pythonStrip(text)} is in the past -- only today or '
        'up to $manualDaysAhead days ahead';
  }
  if (ahead > manualDaysAhead) {
    return 'Workout date ${pythonStrip(text)} is $ahead days ahead -- at most '
        '$manualDaysAhead days';
  }
  return null;
}

/// The budget over one reading of the log.
class ManualBudget {
  /// Over these [days], one for each workout by hand.
  const new(this.days);

  /// Reads the log of [home], and adds the [pending] workouts: one that is
  /// planned holds its place from then on.
  factory of(LockerHome home, {Iterable<Day> pending = const []}) =>
      ManualBudget([
        ...manualDays(LogFile(home.log, warn: home.warn).load()),
        ...pending,
      ]);

  /// The day of each workout.
  final List<Day> days;

  int _between(Day first, Day last) =>
      days.where((day) => day >= first && day <= last).length;

  /// How many there are this week, up to [today].
  int weekUpTo(Day today) => _between(mondayOf(today), today);

  /// How many there are in the month that ends [today].
  int monthUpTo(Day today) => _between(today - (_monthDays - 1), today);

  /// Whether [today] is at a limit.
  bool isSpent(Day today) =>
      weekUpTo(today) >= manualPerWeek || monthUpTo(today) >= manualPerMonth;

  /// The budget as the lock shows it.
  String summary(Day today) =>
      '≡ ${weekUpTo(today)}/$manualPerWeek · '
      '${monthUpTo(today)}/$manualPerMonth';

  ({int used, Day first}) _week(Day day) {
    final monday = mondayOf(day);
    return (used: _between(monday, monday + 6), first: monday);
  }

  /// The fullest month that holds [day], the earliest of them.
  ({int used, Day first}) _month(Day day) {
    var best = (used: -1, first: day);
    for (var back = _monthDays - 1; back >= 0; back--) {
      final first = day - back;
      final used = _between(first, first + (_monthDays - 1));
      if (used > best.used) best = (used: used, first: first);
    }
    return best;
  }

  /// How full it is around [day].
  BudgetUsage usageOn(Day day) =>
      (week: _week(day).used, month: _month(day).used);

  /// Why one more workout on [day] does not fit, or null.
  String? problemOn(Day day) {
    final (used: inWeek, first: monday) = _week(day);
    if (inWeek >= manualPerWeek) {
      return 'Manual-workout budget: $inWeek already counted/scheduled between '
          '$monday and ${monday + 6}, max $manualPerWeek per calendar week';
    }
    final (used: inMonth, :first) = _month(day);
    if (inMonth < manualPerMonth) return null;
    return 'Manual-workout budget: $inMonth already counted/scheduled between '
        '$first and ${first + (_monthDays - 1)}, max $manualPerMonth per '
        '$_monthDays days';
  }

  /// Whether no day that could be planned from [today] on has a place.
  bool isClosed(Day today) =>
      [for (var ahead = 0; ahead <= manualDaysAhead; ahead++) today + ahead]
          .every((day) => problemOn(day) != null);
}

/// The Monday of the week of [day].
Day mondayOf(Day day) => day - (day.weekday - 1);

/// The day of each workout by hand that [log] pays. A synced copy of one that
/// is there already is the same workout.
List<Day> manualDays(WorkoutLog log) => [
  for (final MapEntry(key: text, value: entries) in log.entries)
    if (dayOfKey(text) case final day?)
      for (final _ in {
        for (final (place, entry) in entries.indexed)
          if (creditSlot(text, place, entry, dayWorkoutIndex(entries))
              case final slot? when slot.$1 == manualType)
            slot,
      })
        day,
];
