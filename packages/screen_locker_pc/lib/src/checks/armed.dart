/// Whether systemd would really run the lock, as systemd itself says.
library;

import 'dart:io';

import 'package:screen_locker_pc/src/checks/command.dart';

/// The timers that make the lock come again and again.
const requiredTimers = [
  'early-bird-workout-check.timer',
  'workout-locker.timer',
];

/// The unit of the lock. It also runs once at login.
const lockerUnit = 'workout-locker.service';

/// The target that starts the lock at login. i3 does not always reach it.
const _loginTarget = 'graphical-session.target';

/// What systemd knows about one unit.
class UnitState {
  /// Creates it.
  const new({
    required this.name,
    required this.enabledRaw,
    required this.enabled,
    required this.scheduled,
  });

  /// The unit.
  final String name;

  /// What `is-enabled` said.
  final String enabledRaw;

  /// Whether it comes back after a restart of the PC.
  final bool enabled;

  /// Whether a next run is known; for the login run, whether its target is up.
  final bool scheduled;

  /// Whether it would really run.
  bool get armed => enabled && scheduled;

  bool get _isTimer => name.endsWith('.timer');

  /// The state in one line.
  String describe() {
    if (armed) {
      final ready = _isTimer
          ? 'enabled and scheduled'
          : 'enabled and anchored to an active $_loginTarget';
      return 'OK       $name: $ready';
    }
    final missing = _isTimer
        ? 'no next trigger in list-timers'
        : '$_loginTarget is not active, so the login run cannot fire';
    final raw = enabledRaw.isEmpty ? 'unknown' : enabledRaw;
    final problems = [
      if (!enabled) 'not enabled (is-enabled=$raw)',
      if (!scheduled) missing,
    ];
    return 'DISARMED $name: ${problems.join(', ')}';
  }
}

/// Asks systemd.
class ArmedState {
  /// Creates it.
  const new(this.run);

  /// How to run `systemctl`.
  final RunCommand run;

  /// Whether `systemctl` is there. If not, nothing was checked: that is not
  /// the same as "fine".
  static bool available([String? path]) =>
      (path ?? Platform.environment['PATH'] ?? '')
          .split(':')
          .any((folder) => File('$folder/systemctl').existsSync());

  Future<CommandResult> _ask(List<String> question) =>
      run(['systemctl', '--user', ...question]);

  /// Whether the lock runs now; null when systemd gives no answer.
  Future<bool?> lockerActive() async {
    final answer = await _ask(['is-active', lockerUnit]);
    final said = answer.out.trim();
    if (answer.code != 0 && said.isEmpty) return null;
    return said == 'active';
  }

  /// The state of each unit that the lock needs.
  Future<List<UnitState>> states() async {
    final timers = await _ask(['list-timers', '--all', '--no-pager']);
    final login = await _ask(['is-active', _loginTarget]);
    final loginUp = login.code == 0 && login.out.trim() == 'active';
    // A timer without a next run shows "n/a" for it.
    bool isScheduled(String name) => timers.out
        .split('\n')
        .any((line) => line.contains(name) && !' $line '.contains(' n/a '));
    return [
      for (final name in [...requiredTimers, lockerUnit])
        if (await _ask(['is-enabled', name]) case final answer)
          UnitState(
            name: name,
            enabledRaw: answer.out.trim(),
            enabled: answer.code == 0 && answer.out.trim() == 'enabled',
            scheduled: name == lockerUnit ? loginUp : isScheduled(name),
          ),
    ];
  }
}
