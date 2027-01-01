/// The signs of the lock, the same as in Python (`_glyphs.py`): one sign means
/// one thing on every screen.
library;

import 'package:screen_locker_pc/gate_window.dart';

/// The signs. The lock shows no words.
abstract final class Sign {
  /// A StrongLifts workout.
  static const lift = '●━━●';

  /// A run.
  static const run = '⇝';

  /// The phone.
  static const phone = '▯';

  /// Something goes on.
  static const wait = '⋯';

  /// It worked.
  static const ok = '✓';

  /// It did not.
  static const fail = '✗';

  /// Try it again.
  static const retry = '↻';

  /// Close, or: closed.
  static const close = '✕';

  /// Go back.
  static const back = '↩';

  /// Go on.
  static const go = '▶';

  /// Skip it.
  static const skip = '↷';

  /// The sync.
  static const sync = '⇅';

  /// A time.
  static const clock = '◷';

  /// Too short.
  static const short = '◔';

  /// A workout written down by hand.
  static const form = '≡';

  /// A sick day.
  static const sick = '✚';

  /// When the PC goes off.
  static const shutdown = '⏻';

  /// One week of the streak.
  static const streak = '▰';

  /// How hot it is.
  static const heat = '▲';

  /// Locked.
  static const locked = '■';

  /// Open.
  static const open = '□';

  /// A day on which a workout is not needed.
  static const optional = '◇';

  /// A failure of the lock itself.
  static const warn = '⚠';
}

/// `●●○○ 2/4`.
String dots(int done, int total) {
  final filled = done.clamp(0, total);
  return '${'●' * filled}${'○' * (total - filled)} $done/$total';
}

/// What stands for a check that found no workout.
String signOf(CheckStatus status) => switch (status) {
  .verified => Sign.ok,
  .tooShort => Sign.short,
  .clockTampered || .stale => '${Sign.clock}${Sign.fail}',
  .noExercises => '${Sign.lift} 0',
  .notVerified => Sign.fail,
  .noPhone || .syncFailed => '${Sign.phone}${Sign.fail}',
};
