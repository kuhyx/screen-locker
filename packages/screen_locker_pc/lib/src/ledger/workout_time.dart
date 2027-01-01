/// When a workout of the log ended.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

final _number = RegExp(r'^(?:[0-9]+\.?[0-9]*|\.[0-9]+)$');
final _clock = RegExp(r'^([0-9]{1,2}):([0-9]{1,2})$');

/// Reads the times of workouts.
class WorkoutTime {
  /// Creates it.
  const new(this.home);

  /// Where a warning goes.
  final LockerHome home;

  /// When [entry] of [day] ended, or else when it was written down.
  double? doneAt(Entry entry, Day day) =>
      realEnd(entry, day) ?? _stamp(entry['timestamp'], day);

  /// When [entry] of [day] ended, in unix seconds; null if it does not say.
  double? realEnd(Entry entry, Day day) {
    final data = dataOf(entry) ?? const {};
    final said =
        _stamp(data['completed_at'], day) ?? _stamp(data['end_time'], day);
    if (said != null) return said;
    if (data['type'] != 'pc_workout_verified') return null;
    final start = _stamp(data['sync_record_id'], day);
    final minutes = data.containsKey('duration_minutes')
        ? pythonFloatOf(data['duration_minutes'])
        : null;
    if (minutes == null) home.warn('Session on $day has no usable duration');
    return start == null || minutes == null ? null : start + minutes * 60;
  }

  /// A unix time from a number, an ISO time, or a clock time on [day].
  double? _stamp(Object? raw, Day day) {
    if (raw is bool) return raw ? 1 : 0;
    if (raw is num) return raw.toDouble();
    final text = pythonTruthOf(raw) ? pythonStrip(pythonStrOf(raw)) : '';
    if (text.isEmpty) return null;
    if (_number.hasMatch(text)) return double.parse(text);
    if (text.length <= 5) {
      final parts = _clock.firstMatch(text);
      final hour = int.parse(parts?[1] ?? '99');
      final minute = int.parse(parts?[2] ?? '99');
      if (hour < 24 && minute < 60) {
        return secondsOf(DateTime(day.year, day.month, day.day, hour, minute));
      }
    } else if (pythonInstantOf(text) case final moment?) {
      return secondsOf(moment);
    }
    home.warn('Unusable workout time ${pythonJsonEncode(raw)}; ignored');
    return null;
  }
}
