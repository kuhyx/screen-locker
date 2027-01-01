/// Whether today is a relaxed day, on which the lock can be waved away.
library;

import 'dart:io';

import 'package:freedays/freedays.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:sickdays/sickdays.dart';

/// Tuesday, Wednesday and Thursday are relaxed. A missed alarm on one of them
/// costs the next day that: wake-alarm signs a file, and this only reads it.
class RelaxedDay {
  /// Creates it.
  const new(this.home, this.pools);

  /// The files and the clock.
  final LockerHome home;

  /// The sick days, which can void the penalty.
  final DayPools pools;

  /// Whether [day], today by default, is relaxed.
  Future<bool> isRelaxed([Day? day]) async {
    final asked = day ?? home.today();
    return workdays.contains(asked.weekday) && !await hasPenalty(asked);
  }

  /// Whether [day], today by default, lost its leniency to a missed alarm.
  ///
  /// Each date in the file is judged by the locker that owns it: the missed
  /// ring by the alarm, the penalty by the workout lock.
  Future<bool> hasPenalty([Day? day]) async {
    final entry = _signed();
    if (entry == null) return false;
    if (entry['penalty_date'] != '${day ?? home.today()}') return false;
    for (final (field, locker) in const [
      ('issued_date', Locker.alarm),
      ('penalty_date', Locker.workout),
    ]) {
      if (await _standsDown(entry[field], locker)) {
        home.warn(
          'Workday penalty void: its $field is a sick day with ${locker.name} '
          'off',
        );
        return false;
      }
    }
    return true;
  }

  Map<String, Object?>? _signed() {
    final file = home.workdayPenalty;
    if (!file.existsSync()) return null;
    final Object? entry;
    try {
      entry = pythonJsonDecodeBytes(file.readAsBytesSync());
    } on FileSystemException catch (error) {
      home.warn('Cannot read ${file.path}: $error');
      return null;
    } on FormatException catch (error) {
      home.warn('Cannot read ${file.path}: $error');
      return null;
    }
    if (entry is Map<String, Object?> && home.integrity.verify(entry)) {
      return entry;
    }
    home.warn('Workday penalty file is not a signed object');
    return null;
  }

  Future<bool> _standsDown(Object? value, Locker locker) async {
    // An older file has no issued_date; then the penalty date rules.
    if (value == null) return false;
    final day = Day.tryParse(pythonStrOf(value));
    if (day != null) return await pools.sick.standsDown(locker, day);
    final shown = pythonReprOf(pythonStrOf(value));
    home.warn('Workday penalty: $shown is not a date; not a sick day');
    return false;
  }
}
