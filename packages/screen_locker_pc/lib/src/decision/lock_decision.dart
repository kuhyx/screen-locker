/// Says of every run what the lock decided, in the journal and in the trail.
library;

import 'package:gatelock/gatelock.dart' show utcIsoText;
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/decision/queue_state.dart';
import 'package:screen_locker_pc/src/decision/trail.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Why the lock came, or did not.
class LockDecision {
  /// Creates it.
  const new({
    required this.locked,
    required this.reason,
    this.detail = '',
    this.week,
    this.extra = const {},
  });

  /// Whether the lock came.
  final bool locked;

  /// A word that stays the same in each version, to search for.
  final String reason;

  /// The reason in a sentence.
  final String detail;

  /// The workouts of this week, and how many it needs.
  final ({int count, int required})? week;

  /// More facts.
  final Map<String, Object?> extra;

  /// One line for the journal.
  String get line => [
    'DECISION lock=${locked ? 'yes' : 'no'} reason=$reason',
    if (week case (:final count, :final required)) 'weekly=$count/$required',
    for (final MapEntry(:key, :value) in extra.entries)
      '$key=${pythonStrOf(value)}',
    if (detail.isNotEmpty) 'detail=${pythonReprOf(detail)}',
  ].join(' ');

  /// The line of the trail, without its time.
  Map<String, Object?> get record => {
    'locked': locked,
    'reason': reason,
    if (detail.isNotEmpty) 'detail': detail,
    if (week case (:final count, :final required)) ...{
      'weekly_count': count,
      'weekly_required': required,
    },
    ...extra,
  };
}

/// Writes decisions down.
class DecisionRecorder {
  /// Over the files of [home]; [armed] asks systemd.
  const new(this.home, this.armed);

  /// The files and the clock.
  final LockerHome home;

  /// Whether the lock runs.
  final ArmedState armed;

  void _add(Map<String, Object?> record) =>
      DecisionTrail(home).add({'timestamp': utcIsoText(home.now()), ...record});

  /// Writes [decision] down. One without a lock is a warning: a lock that did
  /// not come for days once left no word of it.
  void decided(LockDecision decision) {
    (decision.locked ? home.tell : home.warn)(decision.line);
    _add(decision.record);
  }

  /// A run in a [mode] that never decides. What the lock did meanwhile goes
  /// along, as systemd starts no second one beside it.
  Future<void> noDecision(String mode) async {
    final locker = await armed.lockerActive();
    final wait = QueueState(home).read();
    final holders = wait == null ? null : holdersIn(wait);
    home.tell(
      'DECISION lock=n/a reason=mode_makes_no_decision mode=$mode '
      'locker_running=${locker == null ? 'unknown' : pythonStrOf(locker)}'
      '${holders == null ? '' : ' queued_behind=${holders.join(',')}'}',
    );
    _add({
      'locked': null,
      'reason': 'mode_makes_no_decision',
      'mode': mode,
      'locker_running': locker,
      'queued_behind': ?holders,
    });
  }

  /// A run that had to decide and could not.
  void aborted(String reason, String detail) {
    home.warn('DECISION lock=n/a reason=$reason: $detail');
    _add({'locked': null, 'reason': reason, 'detail': detail});
  }
}
