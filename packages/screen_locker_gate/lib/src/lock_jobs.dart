/// Puts the work of the PC side behind what the lock asks for.
library;

import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// The checks and the payment over the real parts of the app.
class LockJobs {
  /// Over [parts].
  new(this.parts);

  /// The app.
  final LockerParts parts;

  LockerHome get _home => parts.home;

  late final _clock = ClockCheck(_home, parts.ask);

  /// Looks for the lifting of today. Each look asks the sync anew.
  Future<Check> checkPhone() {
    final lan = Lan(parts.run, at: knocking(_home.warn));
    return PhoneCheck(
      _home,
      _clock,
      PhoneFiles(_home, Adb(parts.run, lan), lan),
      synced: () async {
        final (:session, :error) = await SyncedWorkouts(parts.access)
            .newestSession();
        return (workout: session, error: error);
      },
    ).today();
  }

  /// Looks for the run of today.
  Future<Check> checkRun() => RunCheck(_home, _clock).today();

  ManualSchedule get _schedule =>
      ManualSchedule(SyncedWorkouts(parts.access), WorkoutPush(parts.access));

  /// What the flow gets. [pushSick] sends the sick days to the other devices.
  FlowJobs flowJobs({required Future<void> Function() pushSick}) => FlowJobs(
    checkPhone: checkPhone,
    checkRun: checkRun,
    pay: parts.credit.add,
    // As in Python, nobody tells it the newest synced workout.
    findings: () async =>
        sourceFindings(parts.degraded, newestSynced: null, now: _home.now()),
    problemOn: (day) => _schedule.problemOn(day),
    plan: (draft, day) => _schedule.plan(draft, day),
    markSick: parts.inputs.pools.markToday,
    raiseIfSick: parts.credit.tonight.raiseIfSick,
    isWorkoutOff: parts.inputs.pools.workoutOff,
    pushSick: pushSick,
  );

  /// Pays the workout of a morning that waited for one; whether there is one.
  Future<bool> upgrade() async {
    for (final (type, check) in [
      ('phone_verified', checkPhone),
      ('runnerup_verified', checkRun),
    ]) {
      try {
        final (:status, :message) = await check();
        if (status != CheckStatus.verified) continue;
        await parts.credit.add({
          'type': type,
          'source': message,
          'after_early_bird': 'true',
        });
        return true;
      } on Object catch (error, stack) {
        _home.warn('The morning could not be upgraded ($type): $error\n$stack');
      }
    }
    return false;
  }

  /// The jobs of the ladder; [offerHeatSkip] asks on the screen.
  LadderJobs ladderJobs(Future<bool?> Function(double celsius) offerHeatSkip) {
    final pass = parts.syncPass();
    return LadderJobs(
      ingest: pass.ingestManual,
      backfill: pass.fillWeek,
      upgrade: upgrade,
      temperature: (city) =>
          fetchTemperature(weatherOf(city), warn: _home.warn),
      offerHeatSkip: offerHeatSkip,
    );
  }
}
