/// The status as the page, the bar and Claude get it. It reads files only.
///
/// steam-backlog-enforcer and the phone know these names, so none may change.
library;

import 'package:earned_time/earned_time.dart';
import 'package:gatelock/gatelock.dart' show utcIsoText;
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/decision/explain.dart';
import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/decision/queue_state.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';
import 'package:screen_locker_pc/src/earned/shutdown_target.dart';
import 'package:screen_locker_pc/src/earned/weekly_streak.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const _months = [
  ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
  ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
];

const _twoSystems =
    'Shutdown time and the screen lock are two separate systems: the lock '
    'decides whether you must log a workout right now; shutdown time only '
    'controls how late the PC stays on tonight.';

/// [day] as `Fri Jan 01`.
String dayLabel(Day day) =>
    '${_weekdays[day.weekday - 1]} ${_months[day.month - 1]} '
    '${'${day.day}'.padLeft(2, '0')}';

/// Reads the status.
class StatusReader {
  /// Over the files of [inputs] and the shutdown of [target].
  const new({
    required this.inputs,
    required this.config,
    required this.target,
    required this.armed,
    required this.degraded,
  });

  /// What the decision rests on.
  final DecisionInputs inputs;

  /// The shutdown times.
  final ShutdownConfig config;

  /// What a day starts with.
  final TargetReader target;

  /// What systemd says.
  final ArmedState armed;

  /// The sources that failed in this run.
  final DegradedSources degraded;

  LockerHome get _home => inputs.home;

  /// What `/api/status` answers.
  Future<Map<String, Object?>> payload() async {
    final today = _home.today();
    final credited = LogFile(_home.log, warn: _home.warn).credited();
    final sick = await inputs.pools.workoutOffDays();
    final days = [
      for (var day = mondayOf(today); day <= today; day += 1)
        _dayOf(day, credited['$day'] ?? const [], isSick: sick.contains(day)),
    ];
    final counted = countWeeklyWorkouts(
      credited,
      today: today,
      warn: _home.warn,
    );
    final why = explainLock(await inputs.facts(), degraded);
    final times = config.read();
    final earned = countDayCredits('$today', credited['$today'] ?? const []);
    final isShort = counted < weeklyWorkoutMinimum;
    return {
      'snapshot': {
        'today': days.last,
        'week': {
          'days': days,
          'counted_count': counted,
          'minimum': weeklyWorkoutMinimum,
          'remaining': isShort ? weeklyWorkoutMinimum - counted : 0,
          'extra': isShort ? 0 : counted - weeklyWorkoutMinimum,
        },
        'streak': WeeklyStreak(_home).streak,
        'early_bird_extended': WeeklyStreak(_home).isEarlyBirdLonger,
        'shutdown': {
          'tonight': switch (times) {
            null => null,
            (:final monWed, :final thuSun, :final morningEnd) => [
              ...[monWed, thuSun, morningEnd],
            ],
          },
          'rest_of_week': _bases(mondayOf(today), isGuess: false),
          'next_week_preview': _bases(mondayOf(today) + 7, isGuess: true),
          'explanation': _twoSystems,
        },
        'lock_explanation': _whyOf(why),
        'manual_workout_budget': _budget(today),
        'generated_at': utcIsoText(_home.now()),
        'week_rewards': WeeklyStreak(_home).messages,
      },
      // Else a lock that waits for the alarm looks like one that never ran.
      'queue_wait': QueueState(_home).read(),
      'locker_running': await armed.lockerActive(),
      'summary_line':
          '${isShort ? '…' : '✓'} $counted/$weeklyWorkoutMinimum workouts · '
          '${times == null ? '?' : hhmm(times.on(today))} tonight'
          '${sick.contains(today) ? ' · sick day' : ''}',
      'compliance_state': why.wouldLock
          ? 'lock'
          : isShort
          ? 'warn'
          : 'ok',
      // steam-backlog-enforcer knows the hours; this is only the fact.
      'gaming': {
        'workout_today': earned > 0,
        'credits_today': earned,
        'reason': earned > 0
            ? '$earned counted workout(s) logged today'
            : 'no counted workout logged today',
      },
    };
  }

  Map<String, Object?> _dayOf(
    Day day,
    List<Entry> entries, {
    required bool isSick,
  }) {
    List<String> texts(String key) => [
      for (final entry in entries)
        if (dataOf(entry) case final data? when data.containsKey(key))
          pythonStrOf(data[key]),
    ];
    final types = texts('type');
    return {
      'date': '$day',
      'label': dayLabel(day),
      'entry_types': [...types.where((type) => type.isNotEmpty)],
      'source': texts('source').where((name) => name.isNotEmpty).join(' · '),
      'counted': types.any(countedTypes.contains),
      'day_count': countDayCredits('$day', entries),
      'is_sick_day': isSick,
    };
  }

  /// What the seven days from [monday] on start with, each with its own
  /// penalties.
  List<Map<String, Object?>> _bases(Day monday, {required bool isGuess}) => [
    for (final (place, label) in _weekdays.indexed)
      {
        'label': label,
        'minutes': baseOf(monday + place),
        'speculative': isGuess,
      },
  ];

  /// The shutdown of [day] when nothing is earned.
  int baseOf(Day day) => target.gates.earned
      .baseFor(day, firstCredits: target.gates.firstCredits(day))
      .shutdownMinutes;

  static Map<String, Object?> _whyOf(LockExplanation why) => {
    'fired': why.wouldLock,
    'stage': why.stage,
    'reason': why.reason,
    'trace': [
      for (final (:name, :fired, :reason) in why.trace)
        {'name': name, 'fired': fired, 'reason': reason},
    ],
    'auto_upgrade': {
      'would_attempt': why.wouldUpgrade,
      'via': why.upgradeVia,
      'reason': why.upgradeReason,
    },
    'heat_skip_evaluated': false,
    'sources_degraded': why.sourcesDegraded,
  };

  Map<String, Object?> _budget(Day today) {
    final budget = ManualBudget.of(_home);
    return {
      'used_7d': budget.weekUpTo(today),
      'budget_7d': manualPerWeek,
      'used_30d': budget.monthUpTo(today),
      'budget_30d': manualPerMonth,
      'exhausted': budget.isSpent(today),
    };
  }
}
