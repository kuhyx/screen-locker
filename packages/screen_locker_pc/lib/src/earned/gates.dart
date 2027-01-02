/// What each gate earned on a day: from its signed ledger on this PC, or from
/// the results that the other PCs shared.
library;

import 'dart:io';
import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/earned/first_credits.dart';
import 'package:screen_locker_pc/src/earned/lock_answers.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/signed/gate_facts.dart';

/// Whether [earner] is a gate that writes its own ledger. The workout is not:
/// this app writes that one.
bool isGate(Earner earner) =>
    earner.ledger != null && earner.name != workout.name;

/// Reads the gates. With `shared` off, only the ledgers of this PC count.
class Gates {
  /// Creates it.
  new(this.home, this.earned, this.pools, {this._locks})
    : facts = GateFacts(home),
      _first = FirstCredits(earned);

  /// The ledgers, the key and the clock.
  final LockerHome home;

  /// The rules of earned time.
  final EarnedTime earned;

  /// The sick days and the free days.
  final DayPools pools;

  /// The results of the other PCs.
  final GateFacts facts;

  final FirstCredits _first;

  /// What the lock of cs2-guard says, if the rules ask it.
  final LockAnswers? _locks;

  File get _key => home.integrity.keyFile;

  /// Where the gate of [earner] keeps its ledger.
  File ledgerOf(Earner earner) => File('${home.home}/${earner.ledger!}');

  /// The gates of [day], in the order of the registry.
  List<Earner> on(Day day, [EarnerKind? kind]) => [
    for (final earner in earned.earnersFor(day))
      if (isGate(earner) && (kind == null || earner.kind == kind)) earner,
  ];

  /// The gates of every day, so that a watch misses no ledger.
  List<Earner> all() => [...earned.allEarners().where(isGate)];

  /// Whether [earner] has no price on [day]; only LeetCode can have that.
  Future<bool> isOff(Earner earner, Day day) async =>
      earner.name == leetcode.name && await pools.leetcodeOff(day);

  /// The units of [earner] that count for [day]: a daily gate has 0 or 1. Null
  /// when nobody knows.
  Future<int?> units(Earner earner, Day day, {bool shared = true}) async {
    final ledger = ledgerOf(earner);
    final off = await isOff(earner, day);
    if (earner.name == cs2.name) await _locks?.refresh(day);
    // A row that is dated later today does not count yet.
    final isNow = earner.kind == EarnerKind.flat && day == home.today();
    final own = isNow
        ? earned.doneToday(earner, ledger, _key, gateOff: off).units
        : earned.creditUnits(earner, ledger, _key, day, gateOff: off);
    final there = shared ? facts.units(earner.name, day) : 0;
    final best = there > 0 ? max(own ?? 0, there) : own;
    if (earner.kind != EarnerKind.flat || best == null) return best;
    return min(best, 1);
  }

  /// The answer of each gate for [day]; one that is not known has a warning.
  Future<Map<String, int?>> answers(Day day) async {
    final found = <String, int?>{};
    for (final kind in [EarnerKind.flat, EarnerKind.counted]) {
      for (final earner in on(day, kind)) {
        final count = found[earner.name] = await units(earner, day);
        if (count == null) warnUnknown(earner);
      }
    }
    return found;
  }

  /// Says that [earner] could not be checked.
  void warnUnknown(Earner earner) => home.warn(
    '${earner.label} state could not be checked; no shutdown time for it',
  );

  /// When the first credit of [earner] for [day] was earned, in unix seconds.
  Future<double?> firstCreditTime(Earner earner, Day day) async =>
      earned.firstCreditAt(
        earner,
        ledgerOf(earner),
        _key,
        day,
        gateOff: await isOff(earner, day),
      );

  /// The day on which each gate with a penalty first paid, up to [day]: the
  /// penalty starts on the day after it.
  ///
  /// Null for a day before today: an old day keeps the time it had.
  Map<String, Day?>? firstCredits(Day day, {bool shared = true}) {
    if (day < home.today()) return null;
    return {
      for (final earner in earned.earnersFor(day))
        if (earner.penaltyFrom != null &&
            earner.ledger != null &&
            earner.match != null)
          earner.name: _firstOf(earner, day, shared: shared),
    };
  }

  Day? _firstOf(Earner earner, Day day, {required bool shared}) {
    final own = _first.of(earner, ledgerOf(earner), _key, day);
    return shared ? facts.earliestCredit(earner.name, day, own) : own;
  }

  /// The signed "done N of M" of each earner on [day]. The workout is left out,
  /// as it is paid by its units.
  Future<Map<String, Progress>> progress(Day day, {bool shared = true}) async {
    final among = [
      for (final earner in earned.earnersFor(day))
        if (earner.name != workout.name) earner,
    ];
    final found = earned.progressMap(
      day,
      Directory(home.home),
      _key,
      among: among,
      gateOff: {
        for (final earner in among)
          if (await isOff(earner, day)) earner.name,
      },
    );
    if (!shared) return found;
    return {
      for (final Earner(:name) in among)
        name: ?facts.betterProgress(name, day, found[name]),
    };
  }

  /// The minutes that [earner] has earned on [day] with [answer].
  Future<int> minutesFor(Earner earner, Day day, int? answer) async {
    final own = earned.readProgress(
      earner,
      ledgerOf(earner),
      _key,
      day,
      gateOff: await isOff(earner, day),
    );
    final best = facts.betterProgress(earner.name, day, own);
    return earned.termFor(earner, day, answer, progress: best).shutdownMinutes;
  }
}
