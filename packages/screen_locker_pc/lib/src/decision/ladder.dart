/// Decides whether the lock comes: the first reason against it wins.
///
/// What today earned is settled first, as a credit can be that reason.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/hold.dart';
import 'package:screen_locker_pc/src/decision/ladder_jobs.dart';
import 'package:screen_locker_pc/src/decision/lock_decision.dart';
import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/earned/tonight.dart';
import 'package:screen_locker_pc/src/earned/weekly_streak.dart';
import 'package:screen_locker_pc/src/local_iso.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';

/// From this temperature on, a workout may be skipped.
const heatLimit = 33;

/// Where it is measured.
const heatCity = 'Warsaw';

/// What a run does next.
enum LadderEnd {
  /// Nothing: there is a reason against the lock.
  stop,

  /// It offers the workout of a relaxed day, which can be waved away.
  offer,

  /// It locks.
  lock,
}

/// Walks the ladder.
class LockLadder {
  /// Creates it.
  const new({
    required this.inputs,
    required this.tonight,
    required this.recorder,
    required this.degraded,
    required this.jobs,
  });

  /// What is known.
  final DecisionInputs inputs;

  /// The shutdown of today.
  final Tonight tonight;

  /// Writes the decision down.
  final DecisionRecorder recorder;

  /// The sources that failed in this run.
  final DegradedSources degraded;

  /// The steps that need a phone, a network or a window.
  final LadderJobs jobs;

  LockerHome get _home => inputs.home;

  /// Every other reason against the lock that holds too. Without them, nobody
  /// could tell whether a skipped day also had its workout.
  Future<Map<String, Object?>> _others(String acting) async {
    final facts = await inputs.facts();
    final reasons = {
      'scheduled_skip_day': facts.isFreeDay,
      'early_bird_window_active': facts.isPending,
      'sick_day': facts.isSickDay,
      'workout_logged_today': facts.hasWorkout,
      'wake_alarm_skip': facts.hasMorningSkip,
      'relaxed_day': facts.isRelaxed,
      'weekly_minimum_met': facts.hasWeeklyMinimum,
      'evening_lockdown_today': facts.hadLockdown,
      'test_hold_active': facts.isHeld,
    };
    final others = [
      for (final MapEntry(:key, :value) in reasons.entries)
        if (value && key != acting) key,
    ];
    return {if (others.isNotEmpty) 'also': others.join(',')};
  }

  Future<void> _decide(
    String reason,
    String detail, {
    bool locked = false,
    Map<String, Object?> extra = const {},
  }) async => recorder.decided(
    LockDecision(
      locked: locked,
      reason: reason,
      detail: detail,
      week: (count: inputs.today.weeklyCount, required: weeklyWorkoutMinimum),
      extra: {
        ...await _others(reason),
        ...extra,
        // Then the count of the week is the least it can be, and no more.
        if (degraded.all.isNotEmpty)
          'unreadable_sources': [for (final source in degraded.all) source.name]
              .join(','),
      },
    ),
  );

  /// Settles what today earned, then decides.
  Future<LadderEnd> run() async {
    if (await inputs.isFreeDay()) {
      await _decide('scheduled_skip_day', 'Today is a scheduled skip day.');
      return LadderEnd.stop;
    }
    for (final message in WeeklyStreak(_home).processWeek()) {
      _home.tell('Weekly reward: $message');
    }
    await tonight.resetIfNewDay();
    await tonight.applyBonuses();
    await jobs.ingest();
    await jobs.backfill();
    if (await _isSettledToday()) return LadderEnd.stop;
    if (workoutHoldActive(_home)) {
      await _decide(
        holdReason,
        'A declared test hold is active — no workout prompt or lock window '
        'until it ends (credit and penalty bookkeeping already ran).',
      );
      return LadderEnd.stop;
    }
    if (await inputs.relaxed.isRelaxed()) return await _relaxedDay();
    return await _enforcedDay();
  }

  /// The reasons that lie in today itself. These say nothing of the week.
  Future<bool> _isSettledToday() async {
    final today = inputs.today;
    final isPending = today.isEarlyBirdPending;
    final skip = await inputs.morning.skip(wait: true);
    if (isPending &&
        skip == null &&
        !today.hasPhoneWorkout &&
        await today.isPhoneDue() &&
        await jobs.upgrade()) {
      _skipToday(
        'early_bird_auto_upgraded',
        'Auto-upgraded early_bird entry to phone_verified.',
      );
      return true;
    }
    if (isPending && skip != null) {
      _skipToday(
        'early_bird_window_active',
        'Morning-session carrot still in force: $skip.',
        {
          'recheck_by': 'workout-locker.timer',
          ...await _others('early_bird_window_active'),
        },
      );
    } else if (await inputs.pools.workoutOff()) {
      _skipToday(
        'sick_day',
        'Today is a sick day (sickdays pool); the workout lock is off.',
        await _others('sick_day'),
      );
    } else if (today.hasWorkout) {
      _skipToday(
        'workout_logged_today',
        'Workout already logged today.',
        await _others('workout_logged_today'),
      );
    } else if (skip != null) {
      // The run after the window then asks the phone before it locks.
      today.savePending();
      _skipToday('wake_alarm_skip', 'Morning session earned it: $skip.', {
        'exempt_until': localIso(skip.exemptUntil),
        'outcome': skip.outcome,
        ...await _others('wake_alarm_skip'),
      });
    } else {
      return false;
    }
    return true;
  }

  void _skipToday(
    String reason,
    String detail, [
    Map<String, Object?> extra = const {},
  ]) => recorder.decided(
    LockDecision(locked: false, reason: reason, detail: detail, extra: extra),
  );

  Future<LadderEnd> _relaxedDay() async {
    if (inputs.today.isRelaxedSkipped) {
      await _decide(
        'relaxed_day_already_skipped',
        'Relaxed day already dismissed via Skip — No Penalty today.',
      );
      return LadderEnd.stop;
    }
    await _decide(
      'relaxed_day',
      'Relaxed day (Tue-Thu) — showing the optional prompt.',
    );
    return LadderEnd.offer;
  }

  Future<LadderEnd> _enforcedDay() async {
    if (inputs.today.hasWeeklyMinimum) {
      await _decide(
        'weekly_minimum_met',
        'Weekly minimum of $weeklyWorkoutMinimum workouts met.',
      );
      return LadderEnd.stop;
    }
    // Only a mistake in this ladder gets here with a workout.
    if (inputs.today.hasWorkout) {
      _home.warn('BUG: the ladder would lock over a workout of today');
      await _decide(
        'workout_logged_today_guard',
        'A counted workout is already logged today but the exemption ladder '
            'fell through to enforcement — refusing to lock (ladder bug, see '
            'journal ERROR).',
      );
      return LadderEnd.stop;
    }
    if (inputs.lockdown() case final lockedAt?) {
      await _decide(
        'evening_lockdown_today',
        "Tonight's night lockdown already locked at "
            '${localIso(lockedAt).substring(11, 16)}; the workout lock does '
            'not re-arm after it.',
        extra: {'locked_at': localIso(lockedAt)},
      );
      return LadderEnd.stop;
    }
    final heat = await _heat();
    if (heat == null) return LadderEnd.stop;
    await _decide(
      'enforced',
      'No exemption applied — building the lock screen.',
      locked: true,
      extra: {'heat_check': heat},
    );
    return LadderEnd.lock;
  }

  /// What the weather said, or null when the heat was the reason to skip.
  Future<String?> _heat() async {
    final (:celsius, :timedOut) = await jobs.temperature(heatCity);
    if (timedOut) return 'timed_out';
    if (celsius == null) return 'fetch_failed';
    final shown = '${pythonFixed(celsius, 0)}C';
    if (celsius < heatLimit) {
      _home.tell('$heatCity has $shown, and the limit is $heatLimit°C');
      return '${shown}_under_threshold';
    }
    final isSkipped = await jobs.offerHeatSkip(celsius);
    if (isSkipped == null) return '${shown}_dialog_unavailable';
    if (!isSkipped) return '${shown}_skip_declined';
    await LogWriter(_home).add(_home.today(), {
      'type': 'heat_skip',
      'temperature_celsius': pythonFixed(celsius, 0),
      'city': heatCity,
    });
    await _decide(
      'heat_skip',
      'User skipped the workout due to heat (${pythonFixed(celsius, 0)}°C).',
      extra: {'temp_celsius': double.parse(pythonFixed(celsius, 1))},
    );
    return null;
  }
}
