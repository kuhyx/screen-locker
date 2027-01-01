/// What `workout-sync.service` checks after each sync.
///
/// All checks run each time: one that fails may not hide the next.
library;

import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/checks/run_inbox.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Runs the checks.
class PostSync {
  /// Asks systemd through [run] when [canAsk], and writes with [complain].
  const new(
    this.home, {
    required this.run,
    required this.complain,
    required this.canAsk,
  });

  /// The folders and the warnings.
  final LockerHome home;

  /// Runs `systemctl` and `notify-send`.
  final RunCommand run;

  /// Writes one line for the journal.
  final void Function(String line) complain;

  /// Whether `systemctl` is there; see [ArmedState.available].
  final bool canAsk;

  /// Runs all; 1 when one failed. If [isQuiet] it writes only what is wrong.
  Future<int> check({required bool isQuiet}) async {
    final checks = {'enforcement armed': _armed, 'run inbox': _inbox};
    final failed = <String>[];
    for (final MapEntry(key: name, value: check) in checks.entries) {
      var isFine = false;
      try {
        isFine = await check(isQuiet: isQuiet);
      } on Object catch (error, stack) {
        home.warn('The check "$name" crashed: $error\n$stack');
      }
      if (!isFine) failed.add(name);
    }
    if (failed.isEmpty) return 0;
    home.warn('Post-sync checks failed: ${failed.join(', ')}');
    return 1;
  }

  Future<bool> _armed({required bool isQuiet}) async {
    if (!canAsk) {
      complain(
        'ERROR: systemctl not found — cannot verify that the screen locker is '
        'armed. This check did NOT pass; it did not run.',
      );
      return false;
    }
    final states = await ArmedState(run).states();
    final off = [
      for (final state in states)
        if (!state.armed) state.name,
    ];
    if (off.isNotEmpty) {
      complain(
        'ERROR: the screen locker is NOT armed — a day without a workout would '
        'pass unenforced.',
      );
    }
    if (off.isNotEmpty || !isQuiet) {
      for (final state in states) {
        complain('  ${state.describe()}');
      }
    }
    if (off.isNotEmpty) {
      complain(
        '\nRe-arm with:\n  systemctl --user daemon-reload\n'
        '  systemctl --user enable --now ${off.join(' ')}',
      );
      return false;
    }
    if (!isQuiet) complain('Screen locker enforcement is armed.');
    return true;
  }

  Future<bool> _inbox({required bool isQuiet}) async {
    final (:isHere, :problems) = await RunInbox(home, run).state();
    if (problems.isEmpty) {
      if (!isQuiet) {
        complain(
          isHere
              ? "OK: $inboxUnit is active and the phone's upload URL answers"
              : "OK: another PC takes the phone's uploads (no $inboxUnit here)",
        );
      }
      return true;
    }
    complain(
      'ERROR: walks and runs recorded on the phone cannot upload, so they earn '
      'nothing until this is fixed:',
    );
    for (final problem in problems) {
      complain('  $problem');
    }
    await run([
      ...['notify-send', '--app-name=screen-locker'],
      ...['Walk/run uploads are blocked', problems.join('; ')],
    ], limit: const Duration(seconds: 5));
    return false;
  }
}
