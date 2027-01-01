/// The activities of a day, summed under the one rule that credits them.
///
/// A day counts as the workout when its distance OR its moving time is enough.
/// The sport is only a label.
library;

import 'package:python_compat/python_compat.dart';

/// The shortest workout, in minutes, as every message says.
const workoutMinutes = 30;

/// The shortest workout that is accepted. It is lower on purpose (he asked for
/// it), and no message may show it.
const int acceptedMinutes = workoutMinutes - 5;

/// The shortest distance that is a workout on its own, in km.
const minimumKm = 3.5;

/// The GPS measures short, so this share less is enough.
const gpsTolerance = 0.05;

const Map<int, String> _sports = {
  0: 'Running',
  1: 'Biking',
  2: 'Other',
  3: 'Orienteering',
  4: 'Walking',
  5: 'Treadmill',
  6: 'Gym',
  7: 'Stationary Bike',
};

/// Whether [km] is far enough.
bool farEnough(double km) => km * (1 + gpsTolerance) >= minimumKm;

/// Whether [minutes] of moving are long enough.
bool longEnough(double minutes) => minutes >= acceptedMinutes;

/// One activity, from an export or from the database of RunnerUp.
class Activity {
  /// Creates it.
  const new({
    this.id,
    this.metres = 0,
    this.movingSeconds = 0,
    this.endedAt,
    this.walking = false,
    this.sport = -1,
  });

  /// Its id: two copies of one activity share it.
  final String? id;

  /// The metres that count.
  final double metres;

  /// The seconds that count.
  final double movingSeconds;

  /// When it ended, in unix seconds.
  final double? endedAt;

  /// Whether it is a walk.
  final bool walking;

  /// The sport code of RunnerUp, or -1.
  final int sport;
}

/// The sum of a day.
class ActivityDay {
  /// Sums [activities], each id once.
  factory of(Iterable<Activity> activities) {
    final byId = <Object, Activity>{};
    for (final activity in activities) {
      final id = activity.id ?? '';
      byId.putIfAbsent(id.isEmpty ? activity : id, () => activity);
    }
    // The sort of Dart is not stable, so the place decides between equals.
    final ordered = byId.values.indexed.toList()
      ..sort((a, b) {
        final byEnd = (a.$2.endedAt ?? 0).compareTo(b.$2.endedAt ?? 0);
        return byEnd != 0 ? byEnd : a.$1.compareTo(b.$1);
      });
    var (moving, metres) = (0.0, 0.0);
    double? completedAt;
    for (final (_, activity) in ordered) {
      moving += activity.movingSeconds;
      metres += activity.metres;
      if (completedAt == null &&
          (longEnough(moving / 60) || farEnough(metres / 1000))) {
        completedAt = activity.endedAt;
      }
    }
    return ActivityDay._(
      legs: ordered.length,
      metres: metres,
      movingSeconds: moving,
      completedAt: completedAt,
      allWalks: ordered.isNotEmpty && ordered.every((a) => a.$2.walking),
      sport: ordered.firstOrNull?.$2.sport ?? -1,
    );
  }

  const new _({
    required this.legs,
    required this.metres,
    required this.movingSeconds,
    required this.completedAt,
    required this.allWalks,
    required this.sport,
  });

  /// How many activities.
  final int legs;

  /// Their metres.
  final double metres;

  /// Their moving seconds.
  final double movingSeconds;

  /// When the activity ended that made the day a workout; null if none did or
  /// if it has no end.
  final double? completedAt;

  /// Whether each one is a walk.
  final bool allWalks;

  /// The sport of the first one.
  final int sport;

  /// The distance in km.
  double get km => metres / 1000;

  /// The moving time in minutes.
  double get movingMinutes => movingSeconds / 60;

  /// Whether the day counts as a workout.
  bool get qualifies => farEnough(km) || longEnough(movingMinutes);

  /// What was done, in one line.
  String get message {
    final distance = '${pythonFixed(km, 1)} km';
    final time = '${pythonFixed(movingMinutes, 0)} min';
    if (allWalks) return 'Walking: $legs walk(s), $distance, $time moving';
    if (legs == 1) return '${_sports[sport] ?? sport}: $distance in $time';
    return 'Activity: $legs activities, $distance, $time moving';
  }

  /// Why the day does not count yet.
  String get shortfall =>
      '$message -- need ${pythonGeneral(minimumKm)}+ km or '
      '$workoutMinutes+ min moving';
}
