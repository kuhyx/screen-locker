/// The answers of cs2-guard, asked away from the thread that draws the lock.
library;

import 'dart:isolate';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';

/// Keeps the last answer of the lock for each day.
///
/// The lock is a program that may take 10 seconds, and the rules of earned
/// time want its answer at once. So ask first, with [refresh].
class LockAnswers {
  /// Over [_ask], which waits for the program.
  new(this._ask);

  final LockReader _ask;
  final Map<Day, LockDay?> _kept = {};

  /// Asks about [day] anew. The window draws on meanwhile.
  Future<void> refresh(Day day) async => _kept[day] = await _away(_ask, day);

  /// The last answer for [day]; one that nobody asked for yet is asked now.
  LockDay? read(Day day) => _kept.containsKey(day) ? _kept[day] : _ask(day);

  // A function of its own: the other isolate gets these two, and not `this`.
  static Future<LockDay?> _away(LockReader ask, Day day) =>
      Isolate.run(() => ask(day));
}
