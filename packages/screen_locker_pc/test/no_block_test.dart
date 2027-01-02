/// The lock draws a window on the thread that decides, so no step may hold it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/run_exports.dart';
import 'package:screen_locker_pc/src/earned/lock_answers.dart';
import 'package:test/test.dart';

import 'made_up_track.dart';
import 'twin_homes.dart';

const _day = Day(2027, 1, 1);

LockDay? _slowLock(Day day) {
  sleep(const Duration(milliseconds: 600));
  return LockDay(day.day, 0);
}

/// How many times a timer of 10 ms ran while [work] did.
Future<int> _ticksDuring(Future<void> Function() work) async {
  var ticks = 0;
  final timer = Timer.periodic(
    const Duration(milliseconds: 10),
    (_) => ticks++,
  );
  await work();
  timer.cancel();
  return ticks;
}

void main() {
  test('the thread runs on while cs2-guard thinks', () async {
    final locks = LockAnswers(_slowLock);
    expect(await _ticksDuring(() => locks.refresh(_day)), greaterThan(10));
    final watch = Stopwatch()..start();
    expect(locks.read(_day)?.asks, 1);
    expect(watch.elapsedMilliseconds, lessThan(300));
    // Nobody asked for this day, so the answer still comes, but late.
    expect(locks.read(_day + 1)?.asks, 2);
  });

  test('files read ahead give the same runs and the same warnings', () async {
    final homes = TwinHomes();
    final now = homes.ours.now();
    final today = homes.ours.today();
    final start = now.subtract(const Duration(hours: 2)).toUtc();
    const folder = 'data/cloud/RunnerUp';
    homes
      ..seed(
        '$folder/RunnerUp_$today-1_Running.tcx',
        madeUpTcx(Random(1), start, 40),
      )
      ..seed('$folder/RunnerUp_$today-2_Running.tcx', '<broken');
    List<double> metresOf(RunExports exports) => [
      for (final activity in exports.endingOn(today)) activity.metres,
    ];

    final plain = metresOf(RunExports(homes.ours));
    final said = [...homes.warnings];
    homes.warnings.clear();
    final exports = RunExports(homes.ours);
    await exports.readAhead([today]);
    expect(homes.warnings, isEmpty);
    expect(metresOf(exports), plain);
    expect(plain, hasLength(1));
    expect(homes.warnings, said);
    expect(said, hasLength(1));
    // A second look reads nothing again and says nothing again.
    await exports.readAhead([today]);
    expect(metresOf(exports), plain);
    expect(homes.warnings, said);
  });
}
