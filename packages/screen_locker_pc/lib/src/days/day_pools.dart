/// The one place that asks the shared sick days and free days.
library;

import 'package:freedays/freedays.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:sickdays/sickdays.dart';

/// Whether marking today as sick worked, and what to show.
typedef MarkResult = ({bool ok, String message});

/// Both pools. A pool that cannot be read holds no days, so the locks apply.
class DayPools {
  /// The pools under [home].
  new(LockerHome home)
    : this.of(
        home,
        sick: SickDays(
          directory: home.sickDays,
          clock: home.clock,
          log: home.warn,
          isFreeDay: _freeIn(home),
        ),
        free: FreeDays(
          directory: home.freeDays,
          clock: home.clock,
          log: home.warn,
        ),
      );

  /// Over given pools.
  new of(this.home, {required this.sick, required this.free});

  /// The clock and the warnings.
  final LockerHome home;

  /// The sick days.
  final SickDays sick;

  /// The free days.
  final FreeDays free;

  /// Whether the workout lock is off on [day], today by default.
  Future<bool> workoutOff([Day? day]) => sick.standsDown(Locker.workout, day);

  /// Whether LeetCode has no price on [day]: on a free day, and on a sick day
  /// that does not keep it. One solve then earns. This is never stored, so
  /// taking back the sick day takes the exception back.
  Future<bool> leetcodeOff(Day day) async =>
      await free.isFreeDay(day) || await sick.standsDown(Locker.leetcode, day);

  /// Each sick day on which the workout lock is off.
  Future<Set<Day>> workoutOffDays() async => {
    for (final entry in await sick.sickDays())
      if (!entry.keep.contains(Locker.workout)) entry.day,
  };

  /// Makes today sick with every locker off. A refusal keeps the lock up and
  /// says why.
  Future<MarkResult> markToday() async {
    final today = home.today();
    try {
      await sick.add(today);
    } on AlreadySickException {
      if ((await sick.keptLockers(today)).isEmpty) {
        home.warn('$today was already a sick day; unlocking');
        return (ok: true, message: 'Today is already a sick day.');
      }
      return await _clearKept(today);
    } on Exception catch (error) {
      if (!_isRefusal(error)) rethrow;
      home.warn('Could not mark $today as a sick day: $error');
      return (ok: false, message: '$error');
    }
    home.warn('Marked $today as a sick day from the lock screen');
    return (ok: true, message: 'Today is a sick day. Get well soon.');
  }

  /// What a change of the pool can throw: a rule forbids it, or the file of
  /// the pool is broken.
  static bool _isRefusal(Object error) =>
      error is SickDayException || error is UnreadablePoolException;

  Future<MarkResult> _clearKept(Day today) async {
    try {
      await sick.setKept(today, const {});
    } on Exception catch (error) {
      if (!_isRefusal(error)) rethrow;
      home.warn('Could not clear the kept lockers of $today: $error');
      return (ok: false, message: '$error');
    }
    home.warn('$today was already a sick day; cleared its kept lockers');
    return (
      ok: true,
      message: 'Today was already a sick day; every locker now stands down.',
    );
  }
}

Future<bool> Function(Day) _freeIn(LockerHome home) {
  final free = FreeDays(
    directory: home.freeDays,
    clock: home.clock,
    log: home.warn,
    isSickDay: (_) async => false,
  );
  return free.isFreeDay;
}
