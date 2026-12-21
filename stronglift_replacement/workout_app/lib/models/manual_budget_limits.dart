// The manual-workout caps, as the PC publishes them.
//
// A `part` of manual_workout.dart so it shares the compiled-in defaults.
part of 'manual_workout.dart';

/// The `kind` of the PC's sync record that carries the caps.
const String kManualBudgetConfigKind = 'manual_budget_config';

/// The caps the budget is counted against.
///
/// The PC owns them (`screen_locker/_constants.py`) and publishes them in its
/// sync log; the phone fetches them when it can reach the PC and keeps the
/// last ones it saw, so changing a cap on the PC needs no phone release and
/// the form still works with no network. Until the phone has ever heard from
/// the PC it uses the compiled-in defaults.
@immutable
class ManualBudgetLimits {
  /// Creates a set of caps.
  const ManualBudgetLimits({required this.weekCap, required this.monthCap});

  /// The compiled-in caps: the fallback when nothing was ever fetched.
  static const ManualBudgetLimits defaults = ManualBudgetLimits(
    weekCap: kManualWorkoutBudgetPer7Days,
    monthCap: kManualWorkoutBudgetPer30Days,
  );

  /// Max manual workouts in one calendar week.
  final int weekCap;

  /// Max manual workouts in any rolling 30-day window.
  final int monthCap;

  /// Reads caps from a PC `manual_budget_config` payload, or null (with a
  /// printed reason) when it is not usable: a bad cap must never be guessed
  /// at, so the caller keeps what it had.
  static ManualBudgetLimits? fromPayload(Map<String, dynamic> payload) {
    final week = payload['week_cap'];
    final month = payload['month_cap'];
    if (week is! int || month is! int || week < 1 || month < 1) {
      debugPrint(
        'ManualBudgetLimits: IGNORING the PC budget config $payload — '
        'week_cap and month_cap must be whole numbers of at least 1; '
        'keeping the caps this phone already had.',
      );
      return null;
    }
    return ManualBudgetLimits(weekCap: week, monthCap: month);
  }

  /// The caps in the first usable `manual_budget_config` payload of
  /// [payloads], or null when there is none.
  static ManualBudgetLimits? fromPayloads(
    Iterable<Map<String, dynamic>> payloads,
  ) {
    for (final payload in payloads) {
      if (payload['kind'] != kManualBudgetConfigKind) continue;
      final limits = fromPayload(payload);
      if (limits != null) return limits;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is ManualBudgetLimits &&
      other.weekCap == weekCap &&
      other.monthCap == monthCap;

  @override
  int get hashCode => Object.hash(weekCap, monthCap);
}
