/// What the lock would decide now, for the status. It reads files only.
///
/// What a run would ask the phone or the weather is not known here, and is
/// told as not known.
library;

import 'package:screen_locker_pc/src/decision/source_health.dart';

/// One question of the chain, and its answer.
typedef TraceStep = ({String name, bool fired, String reason});

/// What the chain gives.
class LockExplanation {
  /// Creates it.
  const new({
    required this.wouldLock,
    required this.stage,
    required this.reason,
    required this.trace,
    required this.wouldUpgrade,
    required this.sourcesDegraded,
  });

  /// Whether a lock that started now would come.
  final bool wouldLock;

  /// The step that decided.
  final String stage;

  /// Why, in a sentence.
  final String reason;

  /// Each step up to that one.
  final List<TraceStep> trace;

  /// Whether a run would first ask the phone: the morning window closed
  /// without a workout.
  final bool wouldUpgrade;

  /// Whether a source failed, so that "no workout" is not sure.
  final bool sourcesDegraded;

  /// The name of that question to the phone, or `none`.
  String get upgradeVia => wouldUpgrade ? 'early_bird_expired' : 'none';

  /// That question in a sentence.
  String get upgradeReason => wouldUpgrade
      ? 'Early-bird window closed with no workout logged — the next lock run '
            'will try phone/RunnerUp verification before falling back to a '
            'full lock.'
      : 'No pending auto-upgrade opportunity.';
}

/// What is true now, as the ladder would find it.
class LockFacts {
  /// Creates it.
  const new({
    this.isFreeDay = false,
    this.isPending = false,
    this.hasMorningSkip = false,
    this.isSickDay = false,
    this.hasWorkout = false,
    this.isHeld = false,
    this.isRelaxed = false,
    this.isRelaxedSkipped = false,
    this.hasWeeklyMinimum = false,
    this.hadLockdown = false,
  });

  /// A day that is free for all locks.
  final bool isFreeDay;

  /// The morning waits for a workout.
  final bool isPending;

  /// The morning earned a skip that still holds.
  final bool hasMorningSkip;

  /// A sick day without this lock.
  final bool isSickDay;

  /// A workout of today.
  final bool hasWorkout;

  /// A test hold.
  final bool isHeld;

  /// A relaxed day.
  final bool isRelaxed;

  /// A relaxed day that was waved away.
  final bool isRelaxedSkipped;

  /// Enough workouts this week.
  final bool hasWeeklyMinimum;

  /// The lockdown of this evening came already.
  final bool hadLockdown;
}

/// A question: its answer, why it holds, why not, and the verdict that ends
/// the chain if it holds.
typedef _Step = (String, bool, String, String, String?);

// In the order of the ladder.
List<_Step> _chainOf(LockFacts facts, String note) => [
  (
    'scheduled_skip',
    facts.isFreeDay,
    'Today is in scheduled_skips.json (unconditional manual skip).',
    'Today is not a manually scheduled skip day.',
    'Manually scheduled skip day — no lock, no workout required.',
  ),
  (
    'early_bird_pending_expired',
    facts.isPending && !facts.hasMorningSkip,
    'Logged in during the early-bird window and it has since closed with no '
        'workout confirmed yet.',
    'No expired early-bird pending marker.',
    null,
  ),
  (
    'early_bird_window_open',
    facts.isPending && facts.hasMorningSkip,
    'Logged in during the early-bird window earlier today; still waiting to '
        'see a workout before the window closes.',
    'Not pending inside an open early-bird window.',
    'Early-bird window still open — lock skipped while waiting for a workout.',
  ),
  (
    'sick_day',
    facts.isSickDay,
    'Today is a sick day in the shared sickdays pool.',
    'Today is not a sick day.',
    'Sick day today — lock skipped.',
  ),
  (
    'already_logged',
    facts.hasWorkout,
    'A validly-signed workout is already logged for today.',
    'No workout logged for today yet.$note',
    'Workout already logged today — lock skipped.',
  ),
  (
    'wake_alarm_skip',
    facts.hasMorningSkip,
    'The morning session earned a workout skip for now.',
    'No morning-session skip in force.',
    'Morning session earned a skip — lock skipped.',
  ),
  (
    'test_hold_active',
    facts.isHeld,
    'A declared test hold is active.',
    'No test hold active.',
    'Test hold active — no workout window until it ends.',
  ),
  (
    'relaxed_day_already_skipped',
    facts.isRelaxed && facts.isRelaxedSkipped,
    'Relaxed day already dismissed via Skip — No Penalty today.',
    'No same-day relaxed-day dismissal on record.',
    'Relaxed day already skipped today — lock skipped, prompt not shown again.',
  ),
  (
    'relaxed_day',
    facts.isRelaxed,
    'Today is a relaxed day (Tue/Wed/Thu).',
    'Today is not a relaxed day.',
    'Relaxed day (Tue/Wed/Thu) — workout optional, lock skipped.',
  ),
  (
    'weekly_minimum_met',
    facts.hasWeeklyMinimum,
    'Weekly workout minimum already reached.',
    'Weekly workout minimum not yet reached.',
    'Weekly workout minimum already met — lock skipped.',
  ),
  (
    'evening_lockdown_today',
    facts.hadLockdown,
    "Tonight's night lockdown already fired (>= 12:00 today).",
    'No evening night lockdown yet today.',
    'Night lockdown already happened tonight — the workout lock does not '
        're-arm.',
  ),
];

/// Walks the chain over [facts].
LockExplanation explainLock(LockFacts facts, DegradedSources degraded) {
  final note = degraded.note;
  final trace = <TraceStep>[];
  LockExplanation end(String stage, String reason, {bool wouldLock = false}) =>
      LockExplanation(
        wouldLock: wouldLock,
        stage: stage,
        reason: reason,
        trace: trace,
        wouldUpgrade: facts.isPending && !facts.hasMorningSkip,
        sourcesDegraded: degraded.all.isNotEmpty,
      );
  for (final (name, fired, yes, no, verdict) in _chainOf(facts, note)) {
    trace.add((name: name, fired: fired, reason: fired ? yes : no));
    if (fired && verdict != null) return end(name, verdict);
  }
  return end(
    'would_lock',
    'No skip condition applies, so a locker run starting now would lock. This '
        'page re-derives the decision only: no live temperature is checked, '
        'and a run may or may not be happening right now (see Health).$note',
    wouldLock: true,
  );
}
