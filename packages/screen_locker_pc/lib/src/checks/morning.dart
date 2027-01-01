/// The skips that wake-alarm signed for this morning.
///
/// Abroad it also signs `workout_exempt_until`, a later time for this lock.
library;

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Reads the skip of today.
class Morning {
  /// Creates it.
  const new(this.home, {this.retry = kMorningRetry, this.sleep});

  /// The file, the key and the clock.
  final LockerHome home;

  /// How long a file that is not of today is tried again.
  final Duration retry;

  /// How to wait between two looks.
  final Future<void> Function(Duration)? sleep;

  /// The skip that holds now, or null. With [wait], for the lock only, it waits
  /// for a file that is late.
  Future<MorningSkip?> skip({required bool wait}) async {
    final shared = await morningSkip(
      wait: wait,
      file: home.morningSession,
      integrity: home.integrity,
      retry: retry,
      clock: home.clock,
      sleep: sleep,
      warn: home.warn,
    );
    // After the shared read, as that one waits for the file.
    return _workoutSkip() ?? shared;
  }

  /// Whether a skip holds now. It never waits.
  Future<bool> hasSkip() async => await skip(wait: false) != null;

  MorningSkip? _workoutSkip() {
    final file = home.morningSession;
    if (!file.existsSync()) return null;
    final Object? entry;
    try {
      entry = pythonJsonDecodeBytes(file.readAsBytesSync());
    } on Exception catch (error) {
      home.warn('Cannot read ${file.path}: $error');
      return null;
    }
    if (entry is! Map<String, Object?>) return null;
    if (!entry.containsKey('workout_exempt_until')) return null;
    if (!home.integrity.verify(entry)) {
      home.warn('Morning session HMAC failed; workout_exempt_until ignored');
      return null;
    }
    if (entry['date'] != '${home.today()}') return null;
    final until = pythonInstantOf(entry['workout_exempt_until']);
    if (until == null) {
      home.warn('workout_exempt_until is unreadable; ignored');
      return null;
    }
    // A time without a zone is local here, and a guess is no skip.
    if (!until.isUtc || !home.clock().isBefore(until)) return null;
    return MorningSkip(pythonStrOf(entry['outcome']), until);
  }
}
