/// What Claude may ask about the lock.
///
/// It only reads. A tool that logged a workout would be a way past the lock.
library;

import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/server/status_server.dart';

/// The answers, each a JSON object.
class StatusTools {
  /// Over [inputs]; [payload] builds what `/api/status` answers.
  const new(this.inputs, {required this.payload});

  /// The files that the flags come from.
  final DecisionInputs inputs;

  /// The status as the page gets it.
  final BuildPayload payload;

  /// All that is known.
  Future<Map<String, Object?>> status() async => switch (await payload()) {
    {'snapshot': final Map<String, Object?> snapshot} => snapshot,
    _ => throw const FormatException('the status has no snapshot'),
  };

  /// The line of the status bar, and one word for the state.
  Future<Map<String, Object?>> line() async {
    final all = await payload();
    return {
      for (final name in ['summary_line', 'compliance_state']) name: all[name],
    };
  }

  /// Why the lock comes, or does not.
  Future<Map<String, Object?>> explain() async => switch (await status()) {
    {'lock_explanation': final Map<String, Object?> why} => why,
    _ => throw const FormatException('the status does not explain the lock'),
  };

  /// The single facts that the decision rests on.
  Future<Map<String, Object?>> flags() async => {
    'has_logged_today': inputs.today.hasWorkout,
    'is_scheduled_skip_today': await inputs.isFreeDay(),
    'is_early_bird_pending': inputs.today.isEarlyBirdPending,
    'is_sick_day_today': await inputs.pools.workoutOff(),
  };
}
