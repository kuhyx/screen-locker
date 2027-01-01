/// Plans a workout by hand for a later day.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';
import 'package:screen_locker_pc/src/manual/manual_draft.dart';
import 'package:screen_locker_pc/src/manual/manual_pending.dart';
import 'package:screen_locker_pc/src/sync/synced_workouts.dart';
import 'package:screen_locker_pc/src/sync/workout_push.dart';

/// Whether it is planned, under which id, and why or why not.
typedef ScheduleResult = ({bool isPlanned, String id, String reason});

/// Plans workouts.
class ManualSchedule {
  /// Creates it.
  const new(this.synced, this.push);

  /// The workouts of the other devices.
  final SyncedWorkouts synced;

  /// Tells the phone at once.
  final WorkoutPush push;

  LockerHome get _home => synced.access.home;

  /// Why a workout on [day] does not fit, or null. Without a network it counts
  /// what this PC knows; the day itself checks again.
  Future<String?> problemOn(Day day) async {
    final pending = ManualPending(_home);
    final ahead = pending.daysAhead([
      ...await synced.manual(),
      ...pending.waiting(),
    ]);
    return ManualBudget.of(_home, pending: ahead.values).problemOn(day);
  }

  /// Holds [draft], which has no problem, for the day [text] and publishes it.
  Future<ScheduleResult> plan(ManualDraft draft, String text) async {
    final today = _home.today();
    final day = typedDay(text);
    final problem = dayProblem(text, today: today);
    if (day == null || problem != null) {
      return (isPlanned: false, id: '', reason: problem ?? text);
    }
    final id = draft.idOn(day);
    ScheduleResult refused(String reason) =>
        (isPlanned: false, id: id, reason: reason);
    if (day == today) return refused('$day is today, not a future date');
    final over = await problemOn(day);
    if (over != null) return refused(over);
    final device = await deviceNameOf(_home);
    if (!ManualPending(_home).add(id, draft.toPayload(day), device)) {
      return refused('$id is already scheduled');
    }
    final (:isPushed, count: _, :reason) = await push.push();
    return (
      isPlanned: true,
      id: id,
      reason: isPushed
          ? 'scheduled for $day; counts automatically that day'
          : 'scheduled for $day on this PC (not yet published: $reason); it '
                'counts automatically that day',
    );
  }
}
