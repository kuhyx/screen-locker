/// What the lock can show. The same on all monitors.
library;

import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_gate/src/manual_form.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// One screen of the lock.
sealed class LockView {
  const new();
}

/// It asks for a workout, or pays one.
class WaitView extends LockView {
  /// Shows [sign] over the sign of waiting.
  const new(this.sign, {this.isGood = false});

  /// What it waits for.
  final String sign;

  /// Whether a workout was accepted already.
  final bool isGood;
}

/// No workout was accepted.
class RetryView extends LockView {
  /// Creates it.
  const new({
    required this.status,
    required this.budget,
    required this.canWrite,
    this.doubts = 0,
  });

  /// What the check said; null after the wait for a phone.
  final CheckStatus? status;

  /// How many workouts by hand there are; null on a relaxed day.
  final String? budget;

  /// Whether one more fits.
  final bool canWrite;

  /// How many sources of workouts cannot be trusted now.
  final int doubts;

  /// The same, with [count] doubts.
  RetryView doubting(int count) => RetryView(
    status: status,
    budget: budget,
    canWrite: canWrite,
    doubts: count,
  );
}

/// The phone did not answer, so he waits.
class PenaltyView extends LockView {
  /// Shows the seconds that are [left].
  const new(this.left);

  /// The seconds.
  final int left;
}

/// The form for a workout by hand.
class FormView extends LockView {
  /// Shows [form], and how many there are already.
  const new(this.form, this.budget);

  /// What is typed.
  final ManualForm form;

  /// How many workouts by hand there are.
  final String budget;
}

/// A workout is planned for a later [day]. That opens nothing today.
class PlannedView extends LockView {
  /// Creates it.
  const new(this.day);

  /// The day.
  final String day;
}

/// The lock opens.
class OpenView extends LockView {
  /// Shows what the [result] brought, and the [streak] of weeks.
  const new(this.result, this.streak);

  /// What the workout brought.
  final CreditResult result;

  /// How many weeks in a row had enough workouts.
  final int streak;

  /// The rewards, one per line.
  List<String> get rewards => [
    if (result.isPaid) '${Sign.shutdown} +${span(120)}',
    if (result.extraMinutes > 0) '${Sign.lift} +${span(result.extraMinutes)}',
    if (result.movedTo case final day?) '${Sign.lift} → $day',
  ];
}

/// A relaxed day: a workout is not needed.
class OfferView extends LockView {
  /// Shows the [count] of this week.
  const new(this.count);

  /// The counted workouts.
  final int count;
}

/// Today could not be made a sick day.
class SickRefusedView extends LockView {
  /// Creates it.
  const new();
}

/// What lies over the screen: the choice of the locks of a sick day.
enum SickLayer {
  /// Nothing.
  none,

  /// The choice.
  choice,

  /// The note that this lock stays.
  kept,
}
