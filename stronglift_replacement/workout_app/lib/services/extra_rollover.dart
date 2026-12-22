/// Which day each synced workout COUNTS for.
///
/// Since 2026-12-22 a day counts one workout: an extra one moves to the next
/// day without a workout and is granted there. The PC decides the credit; this
/// mirrors `_weekly_check.roll_extras` so the phone shows the same days, also
/// offline. `screen_locker/tests/fixtures/extra_rollover.json` pins both.
///
/// Which days are covered depends only on how many workouts each day has. Which
/// of a day's workouts is the extra depends on order: the PC goes by when it
/// logged them, this by when they ended, so that label can differ when an
/// earlier workout reached the PC later.
library;

import 'package:workout_app/models/manual_workout.dart';
import 'package:workout_app/services/done_today.dart';
import 'package:workout_app/services/run_history_merge.dart';

/// Days before this one keep their extras (the PC's `EXTRA_ROLLOVER_FROM`).
const kExtraRolloverFrom = '2026-12-22';

/// The slot of a StrongLifts session, however many copies of it are synced.
const kSessionSlot = 'stronglifts';

const _kSessionMirrorKinds = {'phone_verified', 'pc_workout_verified'};

/// The `YYYY-MM-DD` part of a payload's `date`.
String payloadDay(Map<String, dynamic> payload) {
  final date = '${payload['date']}';
  return date.length > 10 ? date.substring(0, 10) : date;
}

/// The credit [payload] takes on its day, or null when it earns none. Copies
/// of one workout share a slot.
String? creditSlot(Map<String, dynamic> payload) {
  final kind = payload['kind'];
  if (kind == null) return _sessionCounts(payload) ? kSessionSlot : null;
  if (_kSessionMirrorKinds.contains(kind)) return kSessionSlot;
  if (kind == kRunnerUpVerifiedKind) {
    // Only a further run of the day carries an id (the PC's `_split_extras`).
    final id = payload['workout_id'];
    return id is String && id.isNotEmpty ? id : kRunnerUpVerifiedKind;
  }
  final start = payload['start_time'];
  // A manual stub without a start time is refused by the PC's ingest too.
  if (kind == kManualWorkoutSyncKind && start is String) {
    return '$kManualWorkoutSyncKind:${start.trim()}';
  }
  return null;
}

/// The PC's `validate_session`: real exercises, and long enough.
bool _sessionCounts(Map<String, dynamic> payload) {
  final exercises = payload['exercises'];
  final seconds = payload['duration_seconds'];
  return exercises is List &&
      exercises.isNotEmpty &&
      seconds is num &&
      seconds / 60 >= kWorkoutDurationAcceptMinutes;
}

/// When a workout ended, as sortable minutes of its day; null when unknown.
int? _endMinute(Map<String, dynamic> payload) {
  final completed = payload['completed_at'];
  if (completed is num) {
    final at = DateTime.fromMillisecondsSinceEpoch((completed * 1000).round());
    return at.hour * 60 + at.minute;
  }
  final clock = RegExp(
    r'(?:^|T)(\d{1,2}):(\d{2})',
  ).firstMatch('${payload['end_time']}');
  if (clock == null) return null;
  return int.parse(clock[1]!) * 60 + int.parse(clock[2]!);
}

/// The outcome of the rule over a set of workouts.
class ExtraRollover {
  const ExtraRollover._(this.countedDays, this._movedTo, this._runEnds);

  /// Applies the rule to [payloads] done up to [today]; plans don't count yet.
  factory ExtraRollover.of(
    Iterable<Map<String, dynamic>> payloads,
    DateTime today,
  ) {
    final lastDay = dayKey(today);
    final ends = <String, Map<String, int?>>{};
    final runEnds = <String, List<(num, String)>>{};
    for (final p in payloads) {
      final day = payloadDay(p);
      final slot = creditSlot(p);
      if (slot == null || !_isDay(day) || day.compareTo(lastDay) > 0) continue;
      final slots = ends.putIfAbsent(day, () => {});
      slots[slot] = slots[slot] ?? _endMinute(p);
      final end = p['completed_at'];
      if (p['kind'] == kRunnerUpVerifiedKind && end is num) {
        runEnds.putIfAbsent(day, () => []).add((end, slot));
      }
    }

    final counted = <String>{};
    final moved = <(String, String), String>{};
    final pending = <String>[];
    for (final day in ends.keys) {
      if (day.compareTo(kExtraRolloverFrom) < 0) {
        counted.add(day);
      } else {
        pending.add(day);
      }
    }
    pending.sort();

    final waiting = <(String, String)>[];
    var next = 0;
    var day = '';
    while (next < pending.length || waiting.isNotEmpty) {
      if (waiting.isEmpty) day = pending[next];
      if (next < pending.length && pending[next] == day) {
        next++;
        waiting.addAll(_inOrder(ends[day]!).skip(1).map((s) => (day, s)));
      } else {
        moved[waiting.removeAt(0)] = day;
      }
      counted.add(day);
      day = _dayAfter(day);
    }
    return ExtraRollover._(counted, moved, runEnds);
  }

  /// Nothing moved, nothing counted.
  static const empty = ExtraRollover._({}, {}, {});

  /// Every `YYYY-MM-DD` that has a workout counting for it.
  final Set<String> countedDays;

  final Map<(String, String), String> _movedTo;
  final Map<String, List<(num, String)>> _runEnds;

  /// The day the workout in [slot] on [day] moved to, or null if it stayed.
  String? movedTo(String day, String? slot) => _movedTo[(day, slot ?? '')];

  /// The day the run started at [start] moved to, or null if it stayed. Its
  /// credit is the day's first one that ended after the run began.
  String? runMovedTo(DateTime start) {
    final day = dayKey(start.toLocal());
    final from = start.millisecondsSinceEpoch / 1000;
    final after = [
      for (final e in _runEnds[day] ?? const <(num, String)>[])
        if (e.$1 > from) e,
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return movedTo(day, after.isEmpty ? kRunnerUpVerifiedKind : after.first.$2);
  }
}

/// [ends]' slots by end time; unknown times last, ties in arrival order.
List<String> _inOrder(Map<String, int?> ends) {
  final slots = ends.keys.toList();
  final arrival = {for (final (i, s) in slots.indexed) s: i};
  return slots..sort((a, b) {
    final byEnd = (ends[a] ?? 1 << 20).compareTo(ends[b] ?? 1 << 20);
    return byEnd != 0 ? byEnd : arrival[a]!.compareTo(arrival[b]!);
  });
}

bool _isDay(String value) {
  final parsed = DateTime.tryParse(value);
  return parsed != null && dayKey(parsed) == value;
}

String _dayAfter(String day) {
  final d = DateTime.parse(day);
  return dayKey(DateTime(d.year, d.month, d.day + 1));
}
