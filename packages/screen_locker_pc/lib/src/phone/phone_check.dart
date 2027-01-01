/// Whether the app on the phone has a workout of today.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/phone/check.dart';
import 'package:screen_locker_pc/src/phone/clock_check.dart';
import 'package:screen_locker_pc/src/phone/phone_files.dart';

/// The newest workout of the sync, or why the sync is broken. Both are null
/// when there is none.
typedef Synced = ({PhoneWorkout? workout, String? error});

/// Asks the sync first, as it works from anywhere, and then the phone.
class PhoneCheck {
  /// Creates it.
  const new(this.home, this.clock, this.files, {required this.synced});

  /// The day, the log and the warnings.
  final LockerHome home;

  /// Whether the clock of this PC is right.
  final ClockCheck clock;

  /// What the phone has.
  final PhoneFiles files;

  /// Asks the sync.
  final Future<Synced> Function() synced;

  /// What today has.
  Future<Check> today() async {
    final wrong = await clock.problem();
    if (wrong != null) {
      return (status: CheckStatus.clockTampered, message: wrong);
    }
    final (:workout, :error) = await synced();
    final fromSync = workout == null ? null : _ofToday(workout);
    if (fromSync?.status == CheckStatus.verified) return fromSync!;
    // Else the copy in the sync may be old, and the phone has a newer one.
    final isConnected = await files.adb.connect();
    final onPhone =
        (isConnected ? await files.pull() : null) ?? await files.fetch();
    if (onPhone != null) return _ofToday(onPhone);
    if (fromSync != null) return fromSync;
    if (error != null) return (status: CheckStatus.syncFailed, message: error);
    return isConnected
        ? (
            status: CheckStatus.notVerified,
            message:
                'Workout app JSON not found. Complete a workout in the app '
                'first.',
          )
        : (
            status: CheckStatus.noPhone,
            message: 'Phone not reachable via ADB or HTTP on local network',
          );
  }

  Check _ofToday(PhoneWorkout workout) {
    final date = workout['date'];
    if (date == '${home.today()}') return checkContent(workout);
    return (
      status: CheckStatus.stale,
      message: 'Workout JSON is from ${pythonStrOf(date)}, not today',
    );
  }

  /// Writes the workout on the phone down if it is of this week; says whether
  /// it is new. The phone keeps one workout only.
  Future<bool> fillWeek() async {
    if (!await files.adb.isConnected()) return false;
    final workout = await files.pull();
    final day = Day.tryParse('${workout?['date'] ?? ''}');
    final today = home.today();
    if (workout == null ||
        day == null ||
        day < today - (today.weekday - 1) ||
        day > today) {
      return false;
    }
    final (:status, :message) = checkContent(workout);
    if (status != CheckStatus.verified) return false;
    final (:isNew, before: _) = await LogWriter(home).add(day, {
      'type': phoneWorkoutType,
      'source': 'Auto-scanned: $message',
      'duration_minutes': double.parse(pythonFixed(_minutes(workout), 1)),
    });
    if (isNew) home.tell('Wrote the workout of $day down: $message');
    return isNew;
  }
}

double _minutes(PhoneWorkout workout) =>
    (pythonFloatOf(workout['duration_seconds']) ?? 0) / 60;

/// Whether [workout] has exercises and is long enough, on any day.
Check checkContent(PhoneWorkout workout) {
  if (!pythonTruthOf(workout['exercises'])) {
    return (
      status: CheckStatus.noExercises,
      message: 'No exercises found in the workout JSON',
    );
  }
  final minutes = _minutes(workout);
  final shown = pythonFixed(minutes, 0);
  if (!longEnough(minutes)) {
    return (
      status: CheckStatus.tooShort,
      message:
          'Workout too short! $shown min logged, '
          'need at least $workoutMinutes min.',
    );
  }
  final flag = pythonTruthOf(workout['succeeded'])
      ? 'all succeeded'
      : 'partial';
  return (
    status: CheckStatus.verified,
    message: 'Workout verified! ($shown min, $flag)',
  );
}
