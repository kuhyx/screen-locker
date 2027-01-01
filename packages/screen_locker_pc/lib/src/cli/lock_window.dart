/// Starts the program that locks the screen, and waits for it.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';

/// The lock is a program of its own, as it needs Flutter and the other modes
/// do not.
class LockWindow {
  /// Starts [program].
  const new(
    this.program, {
    required this.aborted,
    this.waitForScreen = _waitForScreen,
  });

  /// The lock program.
  final String program;

  /// Writes down why a run that had to decide could not.
  final void Function(String reason, String detail) aborted;

  /// Waits for the X server; false when it did not come.
  final Future<bool> Function() waitForScreen;

  static Future<bool> _waitForScreen() =>
      waitForXServer(limit: const Duration(minutes: 1));

  /// Shows the lock until it is over; returns the exit code of the lock.
  ///
  /// Only 0 means that the day is settled: systemd starts it again for any
  /// other code, so a lock that broke comes back.
  ///
  /// Without a screen there is nothing to lock, and that is 0 too: on
  /// 2026-08-30 the screen was away for three hours, and systemd started the
  /// lock 1695 times.
  Future<int> show({required bool isDemo}) async {
    if (!await waitForScreen()) {
      aborted(
        'no_display',
        'No usable X display — nothing to lock, so this run stops instead of '
            'restarting. DISPLAY=${Platform.environment['DISPLAY']}',
      );
      return 0;
    }
    final lock = await Process.start(program, [
      if (isDemo) '--demo',
    ], mode: ProcessStartMode.inheritStdio);
    // Who stops this program stops the lock: it must not stay there alone.
    final signals = [
      for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint])
        signal.watch().listen(lock.kill),
    ];
    final code = await lock.exitCode;
    for (final signal in signals) {
      await signal.cancel();
    }
    // A signal gives a negative code, and `exit` keeps only the low byte.
    return code < 0 ? 128 - code : code;
  }
}
