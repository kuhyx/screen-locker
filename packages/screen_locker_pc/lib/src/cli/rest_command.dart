/// `--declare-rest-day`: plans a rest day, or lists them.
///
/// Without an answer about the time it refuses, where the lock itself goes on:
/// a clock that somebody set back, with the network off, would make "tomorrow"
/// out of today.
library;

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/phone/clock_check.dart';
import 'package:screen_locker_pc/src/signed/rest_days.dart';

/// What it takes.
const restArguments = Arguments(
  places: [(name: 'day', kind: Kind.text, optional: true)],
  options: {'--list': Option.flag()},
);

/// Declares rest days.
class RestCommand {
  /// Asks for the time with [ask], and writes its answer with [emit].
  const new(this.home, {required this.ask, required this.emit});

  /// The files and the clock.
  final LockerHome home;

  /// Asks for the right time.
  final AskOffset ask;

  /// Writes one line.
  final void Function(String line) emit;

  /// Runs it with the [values] of [restArguments]: 2 for a day that is none, 1
  /// when it refuses.
  Future<int> run(Map<String, Object> values) async {
    final text = values['day'] as String?;
    final rest = RestDays(home);
    if (text == null || values.containsKey('--list')) {
      final days = rest.declarations().keys.toList()..sort();
      emit(days.isEmpty ? 'no rest days declared' : days.join('\n'));
      return 0;
    }
    final day = text == 'tomorrow' ? home.today() + 1 : Day.tryParse(text);
    if (day == null) {
      emit('error: Invalid isoformat string: ${pythonReprOf(text)}');
      return 2;
    }
    final problem = await _clockProblem();
    final (:ok, :reason) = problem == null
        ? await rest.declare(day)
        : (ok: false, reason: problem);
    if (!ok) home.warn('Rest day refused: $reason');
    emit(ok ? reason : 'refused: $reason');
    return ok ? 0 : 1;
  }

  Future<String?> _clockProblem() async {
    final offset = await ask();
    if (offset == null) {
      return 'NTP is unreachable, so the clock cannot be confirmed; try online';
    }
    return offset.abs() > maxSkewSeconds
        ? 'the clock is off by ${pythonFixed(offset.abs(), 0)}s from NTP'
        : null;
  }
}
