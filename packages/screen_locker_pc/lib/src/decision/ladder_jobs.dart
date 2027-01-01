/// The steps of the ladder that need a phone, a network or a window.
library;

import 'package:screen_locker_pc/src/checks/temperature.dart';

/// They come in from outside, so a test can answer for them.
class LadderJobs {
  /// Creates it.
  const new({
    required this.ingest,
    required this.backfill,
    required this.upgrade,
    required this.temperature,
    required this.offerHeatSkip,
  });

  /// Takes the workouts that other devices wrote down by hand.
  final Future<void> Function() ingest;

  /// Takes the runs of this week from the phone.
  final Future<void> Function() backfill;

  /// Asks the phone for the workout of a morning that waited for one, and pays
  /// it; says whether there was one.
  final Future<bool> Function() upgrade;

  /// How hot a city is.
  final Future<TemperatureCheck> Function(String city) temperature;

  /// Asks whether to skip for the heat; null when no window could open, and
  /// then the lock comes.
  final Future<bool?> Function(double celsius) offerHeatSkip;
}
