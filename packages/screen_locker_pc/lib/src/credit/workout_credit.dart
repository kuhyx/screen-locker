/// Saves a workout and moves the shutdown of today for it. Every way in which a
/// workout arrives ends here, so all of them pay the same.
library;

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/credit/credit_notify.dart';
import 'package:screen_locker_pc/src/credit/credit_slot.dart';
import 'package:screen_locker_pc/src/earned/tonight.dart';
import 'package:screen_locker_pc/src/file_lock.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// What a workout brought.
class CreditResult {
  /// Creates it.
  const new({
    required this.weeklyCount,
    this.isPaid = false,
    this.extraMinutes = 0,
    this.wasCounted = false,
    this.movedTo,
  });

  /// The workouts of this week.
  final int weeklyCount;

  /// Whether it moved the shutdown as the first workout of a day.
  final bool isPaid;

  /// How far it moved the shutdown as a further one.
  final int extraMinutes;

  /// Whether the log had it already.
  final bool wasCounted;

  /// The later day that an extra one counts for; it pays nothing today.
  final String? movedTo;
}

/// Pays workouts.
class WorkoutCredit {
  /// Moves the shutdown through [tonight].
  const new(this.tonight, this.notify);

  /// The shutdown of today.
  final Tonight tonight;

  /// Tells of it on the desktop.
  final CreditNotify notify;

  LockerHome get _home => tonight.config.home;

  LogFile get _log => LogFile(_home.log, warn: _home.warn);

  int get _weekly => countWeeklyWorkouts(
    _log.credited(),
    today: _home.today(),
    warn: _home.warn,
  );

  /// Writes [data] down for today and pays it; one that the log has already
  /// earns nothing.
  Future<CreditResult> add(Map<String, Object?> data) async {
    final (:isNew, :before) = await LogWriter(_home).add(_home.today(), data);
    if (isNew) return await payWritten(before, data);
    return CreditResult(weeklyCount: _weekly, wasCounted: true);
  }

  /// Pays [data], which the log has now; its day had the entries [before].
  ///
  /// That day may be an old one. The shutdown that moves is always that of
  /// today, as there is no other.
  Future<CreditResult> payWritten(
    List<Entry> before,
    Map<String, Object?> data,
  ) async {
    final weekly = _weekly;
    final name = '${data['type']} (${data['source'] ?? ''})';
    final credit = newCreditOf(before, data, warn: _home.warn);
    if (credit == NewCredit.taken) {
      _home.warn('Workout $name was paid already, from another source');
      return CreditResult(weeklyCount: weekly, wasCounted: true);
    }
    if (credit == NewCredit.none) return CreditResult(weeklyCount: weekly);
    final today = _home.today();
    final day = dayThatGained(_log.load(), data, warn: _home.warn);
    if (day != null && day.compareTo('$today') > 0) {
      _home.tell('Extra workout $name counts for $day');
      await notify.moved(day);
      return CreditResult(weeklyCount: weekly, movedTo: day);
    }
    final isFirst =
        credit == NewCredit.first ||
        (day != null && day.compareTo(extraRolloverFrom) >= 0);
    return await withFileLockIfFree(
      _home.shutdownBase,
      () => _pay(today, weekly, isFirst: isFirst),
      warn: _home.warn,
    );
  }

  Future<CreditResult> _pay(
    Day today,
    int weekly, {
    required bool isFirst,
  }) async {
    // A rest day has paid the first workout already.
    final isRest = isFirst && tonight.target.rest.contains(today);
    final reward = isFirst
        ? shutdownMinutesFor(workout, today)
        : extraShutdownMinutesFor(workout, today);
    final before = tonight.config.read();
    final paid =
        !isRest &&
        (isFirst || reward != 0 && before != null) &&
        await tonight.adjust(reward);
    final after = tonight.config.read();
    await notify.credited(before, after, reward: reward, today: today);
    return CreditResult(
      weeklyCount: weekly,
      isPaid: isFirst && paid,
      extraMinutes: isFirst || !paid || after == null
          ? 0
          : after.thuSun - before!.thuSun,
    );
  }
}
