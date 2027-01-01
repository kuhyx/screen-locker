/// Collects what the decision of the lock rests on.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:screen_locker_pc/src/checks/hold.dart';
import 'package:screen_locker_pc/src/checks/morning.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/days/relaxed_day.dart';
import 'package:screen_locker_pc/src/decision/explain.dart';
import 'package:screen_locker_pc/src/decision/today_state.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Everything that can be read without a phone or a network.
class DecisionInputs {
  /// Over [home]; [lockdownStamp] is for tests.
  new(this.home, {Morning? morning, this.lockdownStamp})
    : pools = DayPools(home),
      morning = morning ?? Morning(home);

  /// The files and the clock.
  final LockerHome home;

  /// The sick days and the free days.
  final DayPools pools;

  /// The skip of the morning.
  final Morning morning;

  /// Where the night lockdown writes its time.
  final File? lockdownStamp;

  /// The rule of the relaxed days.
  late final relaxed = RelaxedDay(home, pools);

  /// What is known of today.
  late final today = TodayState(relaxed);

  /// Whether today is free for all locks.
  Future<bool> isFreeDay() => pools.free.isFreeDay(home.today());

  /// When the lockdown of this evening came, or null.
  DateTime? lockdown() => eveningLockdownToday(
    stamp: lockdownStamp,
    now: home.now(),
    warn: home.warn,
  );

  /// All of it, as of now.
  Future<LockFacts> facts() async => LockFacts(
    isFreeDay: await isFreeDay(),
    isPending: today.isEarlyBirdPending,
    hasMorningSkip: await morning.hasSkip(),
    isSickDay: await pools.workoutOff(),
    hasWorkout: today.hasWorkout,
    isHeld: workoutHoldActive(home),
    isRelaxed: await relaxed.isRelaxed(),
    isRelaxedSkipped: today.isRelaxedSkipped,
    hasWeeklyMinimum: today.hasWeeklyMinimum,
    hadLockdown: lockdown() != null,
  );
}
