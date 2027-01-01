/// Rest days: declared ahead, two a week at most, and signed.
///
/// A rest day earns the shutdown time of a workout. It does not open the lock.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/signed/signed_rows.dart';

/// So many rest days may be in one week.
const restDaysPerWeek = 2;

const _kind = 'rest_day';

/// Whether a rest day was declared, and a sentence about it.
typedef Declared = ({bool ok, String reason});

/// Reads and declares rest days.
class RestDays {
  /// Over the rest days of [home].
  new(this.home);

  /// The files, the key and the clock.
  final LockerHome home;

  late final _rows = SignedRows(home, home.restDays, label: 'Rest-day file');

  /// Each rest day that counts, with the unix time of its declaration: signed,
  /// declared on an earlier day, and the oldest two of each week.
  Map<Day, double> declarations() {
    final rows = _rows.read();
    if (rows == null || rows.isEmpty || !home.hasKey) return {};
    final good =
        [
          for (final (place, row) in rows.indexed)
            if (_valid(row) case (final day, final at)) (day, at, place),
        ]..sort((a, b) {
          final byTime = a.$2.compareTo(b.$2);
          return byTime != 0 ? byTime : a.$3.compareTo(b.$3);
        });
    final counted = <Day, double>{};
    for (final (day, at, _) in good) {
      if (_inWeekOf(day, counted.keys) < restDaysPerWeek) {
        counted.putIfAbsent(day, () => at);
      }
    }
    return counted;
  }

  /// Whether [day] is a rest day.
  bool contains(Day day) => declarations().containsKey(day);

  /// Declares [day] as a rest day, if the rules allow it.
  Future<Declared> declare(Day day) async {
    final now = home.now();
    if (day <= Day.of(now)) {
      return (
        ok: false,
        reason: '$day is not in the future: rest days are declared ahead',
      );
    }
    final existing = declarations().keys.toSet();
    if (existing.contains(day)) {
      return (ok: true, reason: '$day is already a rest day');
    }
    final used = _inWeekOf(day, existing);
    final week = isoWeek(day);
    if (used >= restDaysPerWeek) {
      return (
        ok: false,
        reason: 'ISO week $week already has $restDaysPerWeek rest days',
      );
    }
    final declaredAt = secondsOf(now);
    final row = <String, Object?>{
      'kind': _kind,
      'day': '$day',
      'declared_on': '${Day.of(now)}',
      'declared_at': declaredAt,
    };
    final rows = _rows.read();
    if (rows == null || !home.hasKey || !_rows.sign(row)) {
      return (ok: false, reason: 'rest-day file or signing key unreadable');
    }
    if (!_rows.write([...rows, row])) {
      return (ok: false, reason: 'could not write ${home.restDays.path}');
    }
    final ledger = WorkoutLedger(home);
    await ledger.append([ledger.restRow(day, declaredAt)]);
    final left = restDaysPerWeek - used - 1;
    return (
      ok: true,
      reason: '$day is a rest day ($left left in ISO week $week)',
    );
  }

  /// The day and the declaration time of [row], if it counts.
  (Day, double)? _valid(Object? row) {
    if (row is! SignedRow || row['kind'] != _kind) return null;
    final name = pythonStrOf(row['day']);
    if (!home.integrity.verify(row)) {
      home.warn('Rest-day row $name fails its signature; ignored');
      return null;
    }
    final day = Day.tryParse(name);
    final on = Day.tryParse(pythonStrOf(row['declared_on']));
    final at = pythonFloatOf(row['declared_at']);
    if (day == null || on == null || at == null) {
      home.warn('Rest-day row $name is malformed; ignored');
      return null;
    }
    return on < day ? (day, at) : null;
  }

  static int _inWeekOf(Day day, Iterable<Day> others) =>
      others.where((other) => _monday(other) == _monday(day)).length;
}

Day _monday(Day day) => day - (day.weekday - 1);

/// The ISO number of the week of [day].
int isoWeek(Day day) {
  final thursday = _monday(day) + 3;
  return thursday.since(Day(thursday.year, 1, 1)) ~/ 7 + 1;
}
