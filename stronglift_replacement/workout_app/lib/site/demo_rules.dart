/// The advertised bar for a workout: 30 min for any activity, and a run also
/// passes on 3.5 km.
library;

/// Advertised minutes.
const int kDemoMinMinutes = 30;

/// Advertised run distance.
const double kDemoMinKm = 3.5;

/// Whether the entry would unlock. A run needs time or distance, not both.
bool demoWorkoutCounts({
  required bool run,
  required int minutes,
  required double km,
}) => minutes >= kDemoMinMinutes || (run && km >= kDemoMinKm);
