/// Shows on the desktop, at once, what a workout has earned.
library;

import 'dart:math';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';

const _title = '💪 ✓';

/// Sends notifications. A failure is reported by [run], and never stops a
/// credit.
class CreditNotify {
  /// Creates it.
  const new(this.run);

  /// Runs `notify-send`.
  final RunCommand run;

  Future<void> _send(String body) => run([
    'notify-send',
    '--app-name=screen-locker',
    _title,
    body,
  ], limit: const Duration(seconds: 5));

  /// The workout moved the shutdown of [today] from [before] to [after].
  Future<void> credited(
    ShutdownTimes? before,
    ShutdownTimes? after, {
    required int reward,
    required Day today,
  }) => _send(creditText(before, after, reward: reward, today: today));

  /// The workout counts for the later [day].
  Future<void> moved(String day) => _send('→ $day');
}

/// `⏻ 23:00 (+2h)`. The part that moved is never more than [reward]; it is less
/// at the ceiling and on a rest day.
String creditText(
  ShutdownTimes? before,
  ShutdownTimes? after, {
  required int reward,
  required Day today,
}) {
  if (after == null) return '✓';
  final tonight = after.on(today);
  final text = '⏻ ${hhmm(tonight)}';
  if (before == null) return text;
  return '$text (+${span(min(max(0, tonight - before.on(today)), reward))})';
}
