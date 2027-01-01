/// What is known of today: a workout, a relaxed day that was waved away, and a
/// morning that waits for a workout.
library;

import 'package:screen_locker_pc/src/days/relaxed_day.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// The entry that says "no workout today" on a relaxed day. It is no workout.
const relaxedSkipType = 'relaxed_day_skip';

/// The types that the phone confirmed.
const _phoneTypes = {'phone_verified', 'runnerup_verified'};

/// Reads the log and the marker; writes only the marker.
class TodayState {
  /// Over the files of the home folder of [relaxed].
  const new(this.relaxed);

  /// The rule of the relaxed days.
  final RelaxedDay relaxed;

  LockerHome get _home => relaxed.home;

  WorkoutLog get _credited => LogFile(_home.log, warn: _home.warn).credited();

  List<Entry> get _entries => _credited['${_home.today()}'] ?? const [];

  static Object? _typeOf(Entry entry) => dataOf(entry)?['type'];

  bool get _canSign => _home.integrity.sign(const {'_probe': true}) != null;

  /// A good signature, or none at all on a PC without a key.
  bool _isGenuine(Map<String, Object?> entry) =>
      _home.integrity.verify(entry) ||
      (!entry.containsKey('hmac') && !_canSign);

  /// Whether the log has a genuine workout for today.
  bool get hasWorkout {
    final entries = [
      for (final entry in _entries)
        if (_typeOf(entry) != relaxedSkipType) entry,
    ];
    if (entries.isEmpty) return false;
    if (entries.any(_isGenuine)) return true;
    _home.warn('No entry of today in the workout log has a good signature');
    return false;
  }

  /// Whether that workout came from the phone: it needs no question more, as
  /// each one wakes the radio of the phone.
  bool get hasPhoneWorkout =>
      hasWorkout &&
      _entries.any((entry) => _phoneTypes.contains(_typeOf(entry)));

  /// Whether the relaxed day was waved away already.
  bool get isRelaxedSkipped =>
      _entries.any((entry) => _typeOf(entry) == relaxedSkipType);

  /// The counted workouts of this week.
  int get weeklyCount =>
      countWeeklyWorkouts(_credited, today: _home.today(), warn: _home.warn);

  /// Whether the week has enough workouts.
  bool get hasWeeklyMinimum => weeklyCount >= weeklyWorkoutMinimum;

  /// Whether this pass may ask the phone: always if a window could follow, and
  /// else once in a quarter of an hour, when other jobs ask it too.
  Future<bool> isPhoneDue() async {
    final settled = await relaxed.isRelaxed()
        ? isRelaxedSkipped
        : hasWeeklyMinimum;
    return !settled || _home.now().minute % 15 < 5;
  }

  StateFile get _marker =>
      StateFile(_home, _home.earlyBirdPending, label: 'Early-bird marker');

  /// Whether this morning still waits for a workout.
  bool get isEarlyBirdPending {
    final state = _marker.read();
    if (state['date'] != '${_home.today()}') return false;
    if (_isGenuine(state)) return true;
    _home.warn('The early-bird marker has no good signature');
    return false;
  }

  /// Marks this morning as one that waits; tomorrow the marker means nothing.
  void savePending() {
    final state = <String, Object?>{'date': '${_home.today()}'};
    final signature = _home.integrity.sign(state);
    if (signature == null) _home.warn('The early-bird marker is not signed');
    _marker.write({...state, 'hmac': ?signature});
  }
}
