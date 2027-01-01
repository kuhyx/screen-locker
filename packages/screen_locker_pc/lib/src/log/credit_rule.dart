/// Which entries of the log earn a workout, and on which day each one counts.
library;

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// So many workouts a week, and the lock stays away.
const weeklyWorkoutMinimum = 5;

/// A session of the desktop app.
const pcWorkoutType = 'pc_workout_verified';

/// A session of the phone app.
const String phoneWorkoutType = 'phone_verified';

/// Workouts that a machine has checked.
const Set<String> verifiedTypes = {
  phoneWorkoutType,
  runnerUpType,
  pcWorkoutType,
};

/// Workouts that count.
const Set<String> countedTypes = {...verifiedTypes, manualType};

/// The two ways in which ONE session comes in: they share one credit a day.
const Set<String> sessionTypes = {phoneWorkoutType, pcWorkoutType};

/// The mark of a relaxed day that was waved away; not a workout.
const relaxedDaySkipType = 'relaxed_day_skip';

/// From this day a day counts one workout, and a further one moves on.
const extraRolloverFrom = '2026-12-22';

/// A credit: entries with the same slot are the same workout.
typedef Slot = (String, String);

final _key = RegExp(r'^([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})$');

/// The day of a key as `strptime` of Python reads it: `2026-12-5` is one, and
/// `20261205` is not.
Day? dayOfKey(String text) {
  final found = _key.firstMatch(text);
  if (found == null) return null;
  final [year, month, day] = [
    for (final part in found.groups([1, 2, 3])) part!.padLeft(2, '0'),
  ];
  return Day.tryParse('$year-$month-$day');
}

/// For each `workout_id` of a day, the place of its first entry.
Map<String, int> dayWorkoutIndex(List<Entry> entries) {
  final index = <String, int>{};
  for (final (place, entry) in entries.indexed) {
    final id = entry['workout_id'];
    if (id != null) index.putIfAbsent(pythonStrOf(id), () => place);
  }
  return index;
}

/// The credit that [entry] takes, or null when it earns none. Every counter
/// must ask here: a second copy of this rule would drift from it.
///
/// A synced copy names its source in `sync_record_id`. When that one is among
/// [siblings], they share a slot.
Slot? creditSlot(
  String day,
  int place,
  Entry entry, [
  Map<String, int> siblings = const {},
]) {
  final data = dataOf(entry);
  final type = data?['type'];
  if (type is! String || !countedTypes.contains(type)) return null;
  if (sessionTypes.contains(type)) return ('stronglifts', day);
  final source = data?['sync_record_id'];
  return (type, '$day#${siblings[source] ?? place}');
}

/// How many workouts [entries] of [day] earn.
int countDayCredits(String day, List<Entry> entries) {
  final siblings = dayWorkoutIndex(entries);
  return {
    for (final (place, entry) in entries.indexed)
      ?creditSlot(day, place, entry, siblings),
  }.length;
}

/// The entries that stay on [day], and those of each further credit.
(List<Entry>, List<List<Entry>>) _splitFirstSlot(
  String day,
  List<Entry> entries,
) {
  final siblings = dayWorkoutIndex(entries);
  final stay = <Entry>[];
  final slots = <Slot, List<Entry>>{};
  for (final (place, entry) in entries.indexed) {
    final slot = creditSlot(day, place, entry, siblings);
    if (slot == null || slots.isEmpty || slot == slots.keys.first) {
      stay.add(entry);
    }
    if (slot != null) slots.putIfAbsent(slot, () => []).add(entry);
  }
  return (stay, [...slots.values.skip(1)]);
}

/// [log] with every further workout on the day that it counts for.
///
/// The first workout of a day stays. The others wait, the oldest first, for the
/// next day without one. This is never stored, as the budget and the sync need
/// the day on which a workout was done.
WorkoutLog rollExtras(WorkoutLog log, {required GateLog warn}) {
  final rolled = <String, List<Entry>>{};
  final pending = <String, List<Entry>>{};
  for (final MapEntry(key: day, value: entries) in log.entries) {
    final isOld = day.compareTo(extraRolloverFrom) < 0;
    if (isOld || !_isDay(day, warn)) {
      rolled[day] = [...entries];
    } else {
      pending[day] = entries;
    }
  }
  String first() => pending.keys.reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
  final waiting = <List<Entry>>[];
  var day = pending.isEmpty ? '' : first();
  while (pending.isNotEmpty || waiting.isNotEmpty) {
    if (waiting.isEmpty && !pending.containsKey(day)) day = first();
    final own = pending.remove(day) ?? const <Entry>[];
    final (stay, extras) = _splitFirstSlot(day, own);
    if (waiting.isNotEmpty && countDayCredits(day, own) == 0) {
      stay.addAll(waiting.removeAt(0));
    }
    waiting.addAll(extras);
    rolled[day] = stay;
    day = '${Day.parse(day) + 1}';
  }
  return rolled;
}

bool _isDay(String text, GateLog warn) {
  final day = Day.tryParse(text);
  if (day != null) return '$day' == text;
  warn('Workout log key ${pythonReprOf(text)} is not a date; not rolled');
  return false;
}

/// The workouts of the week of [today], Monday up to [today], in a log that
/// [rollExtras] has gone over.
int countWeeklyWorkouts(
  WorkoutLog credited, {
  required Day today,
  required GateLog warn,
}) {
  final monday = today - (today.weekday - 1);
  var count = 0;
  for (final MapEntry(key: text, value: entries) in credited.entries) {
    final day = dayOfKey(text);
    if (day == null) {
      warn(
        'Workout log has an unparsable date key ${pythonReprOf(text)}: its '
        "workouts are NOT counted toward this week's total",
      );
      continue;
    }
    if (day < monday || day > today) continue;
    count += countDayCredits(text, entries);
  }
  return count;
}
