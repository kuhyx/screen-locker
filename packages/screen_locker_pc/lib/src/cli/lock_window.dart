/// Starts the program that locks the screen, and waits for it.
library;

import 'dart:io';

/// The lock is a program of its own, as it needs Flutter and the other modes
/// do not.
class LockWindow {
  /// Starts [program].
  const new(this.program);

  /// The lock program.
  final String program;

  /// Shows the lock until it is over; returns the exit code of the lock.
  ///
  /// Only 0 means that the day is settled: systemd starts it again for any
  /// other code, so a lock that broke comes back.
  Future<int> show({required bool isDemo}) async {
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
