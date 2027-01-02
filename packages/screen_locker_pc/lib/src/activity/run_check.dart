/// Whether he ran or walked enough today.
library;

import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/activity/run_exports.dart';
import 'package:screen_locker_pc/src/ledger/progress.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/phone/check.dart';
import 'package:screen_locker_pc/src/phone/clock_check.dart';

/// Looks through the exports of [home].
class RunCheck {
  /// Creates it.
  const new(this.home, this.clock);

  /// The exports and the day.
  final LockerHome home;

  /// Whether the clock of this PC is right.
  final ClockCheck clock;

  /// What today has.
  Future<Check> today() async {
    final wrong = await clock.problem();
    if (wrong != null) {
      return (status: CheckStatus.clockTampered, message: wrong);
    }
    final exports = RunExports(home);
    if (!exports.isHere) {
      return (
        status: CheckStatus.noPhone,
        message: 'The phone sends no runs to this PC',
      );
    }
    final day = home.today();
    await exports.readAhead([day]);
    final found = exports.endingOn(day);
    if (found.isEmpty) {
      final files = exports.named(day);
      final areBroken =
          files.isNotEmpty &&
          files.every((file) => exports.activityIn(file) == null);
      return (
        status: CheckStatus.notVerified,
        message: areBroken
            ? 'RunnerUp TCX export found but could not be read'
            : 'No run of today in ${home.runExports.first.path}',
      );
    }
    final sum = ActivityDay.of(found);
    if (sum.qualifies) {
      return (status: CheckStatus.verified, message: sum.message);
    }
    await recordProgress(WorkoutLedger(home), day, sum);
    return (status: CheckStatus.tooShort, message: sum.shortfall);
  }
}
