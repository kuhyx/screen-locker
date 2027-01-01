/// The weeks in a row with enough workouts: `extra_benefits_state.json`.
///
/// It is shown in the status window only, and earns no time.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/signed/rest_days.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// Counts the weeks.
class WeeklyStreak {
  /// Over the file of [home].
  const new(this.home);

  /// The files and the clock.
  final LockerHome home;

  StateFile get _file =>
      StateFile(home, home.extraBenefits, label: 'Streak state');

  /// Counts the last week, once a week; returns what to show about it.
  List<String> processWeek() {
    final today = home.today();
    final week = weekName(today);
    final state = _file.read();
    if (state['last_processed_iso_week'] == week) return [];
    final sunday = today - today.weekday;
    final workouts = countWeeklyWorkouts(
      LogFile(home.log, warn: home.warn).credited(),
      today: sunday,
      warn: home.warn,
    );
    final before = _streakIn(state);
    final isGood = workouts >= weeklyWorkoutMinimum;
    final streak = isGood ? before + 1 : 0;
    final early = _earlyWeeksIn(state);
    final messages = [
      if (isGood)
        '$workouts workouts in ${weekName(sunday)}! $streak-week streak'
      else if (before > 0)
        'Streak reset (was $before weeks of 5+ workouts)',
    ];
    // Other scripts keep fields of their own here. Only the map of the weekly
    // bonus, which is gone, is dropped.
    _file.write({
      ...state..remove('weekly_shutdown_bonus_hours'),
      'consecutive_5plus_weeks': streak,
      'last_processed_iso_week': week,
      'extended_early_bird_iso_weeks': [
        ...early,
        if (isGood && !early.contains(week)) week,
      ],
      'week_rewards': {'iso_week': week, 'messages': messages},
    });
    return messages;
  }

  /// How many weeks in a row had enough workouts.
  int get streak => _streakIn(_file.read());

  /// Whether the early bird may end at 9:00 this week.
  bool get isEarlyBirdLonger =>
      _earlyWeeksIn(_file.read()).contains(weekName(home.today()));

  /// What the last change of week had to say, until this week ends.
  List<String> get messages => switch (_file.read()['week_rewards']) {
    {'iso_week': final week, 'messages': final List<Object?> messages}
        when week == weekName(home.today()) =>
      [for (final message in messages) pythonStrOf(message)],
    _ => [],
  };

  static int _streakIn(Map<String, Object?> state) =>
      switch (state['consecutive_5plus_weeks']) {
        final num weeks => weeks.toInt(),
        _ => 0,
      };

  static List<Object?> _earlyWeeksIn(Map<String, Object?> state) =>
      switch (state['extended_early_bird_iso_weeks']) {
        final List<Object?> weeks => weeks,
        _ => const [],
      };
}

/// The ISO week of [day], as `2027-W01`.
String weekName(Day day) {
  final thursday = day - (day.weekday - 1) + 3;
  return '${thursday.year}-W${'${isoWeek(day)}'.padLeft(2, '0')}';
}
