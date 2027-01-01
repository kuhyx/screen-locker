/// Which screen follows which answer, and what opens the lock.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_gate/src/lock_view.dart';
import 'package:screen_locker_gate/src/manual_form.dart';
import 'package:screen_locker_pc/gate_window.dart';

import 'support.dart';

const _moment = Duration(milliseconds: 1);

void main() {
  late LockBench bench;
  late LockFlow flow;
  late int closed;

  void create({DateTime? now, int penalty = 3}) {
    bench = LockBench(now: now);
    closed = 0;
    flow = LockFlow(
      bench.parts.inputs.today,
      bench.flow,
      recorder: bench.parts.recorder,
      close: () => closed++,
      isRelaxed: now == kWednesday,
      times: FlowTimes(
        penalty: penalty,
        accept: _moment,
        open: _moment,
        second: const Duration(milliseconds: 10),
      ),
    );
    addTearDown(() => flow.stop());
  }

  void answer(CheckStatus status) =>
      bench.phone = [(status: status, message: 'made up')];

  /// A form that holds all that a workout of table tennis needs.
  ManualForm filled({String? day}) {
    flow.write();
    final form = (flow.view as FormView).form;
    const long = 'long enough to count as a real thought about it';
    for (final (cell, text) in const [
      (FormCell.start, '13:00'),
      (FormCell.end, '14:30'),
      (FormCell.place, 'the hall'),
      (FormCell.transport, 'bike'),
      (FormCell.cost, '20'),
      (FormCell.matchesWon, '2'),
      (FormCell.setsWon, '6'),
      (FormCell.racket, 'mine'),
      (FormCell.balls, 'three stars'),
      (FormCell.wentWell, long),
      (FormCell.toImprove, long),
      (FormCell.feeling, long),
    ]) {
      form[cell].text = text;
    }
    if (day != null) form[FormCell.day].text = day;
    return form;
  }

  for (final (status, asksRun, isPenalty) in const [
    (CheckStatus.tooShort, false, false),
    (CheckStatus.clockTampered, false, false),
    (CheckStatus.stale, true, false),
    (CheckStatus.noExercises, true, false),
    (CheckStatus.notVerified, true, false),
    (CheckStatus.noPhone, true, true),
    (CheckStatus.syncFailed, true, true),
  ]) {
    test('${status.name}: run asked $asksRun, wait $isPenalty', () async {
      create();
      answer(status);
      await flow.start();
      expect(bench.done, ['phone', if (asksRun) 'run']);
      expect(flow.view, isPenalty ? isA<PenaltyView>() : isA<RetryView>());
      expect(closed, 0);
    });
  }

  test('a check that throws is no workout', () async {
    create();
    final broken = LockFlow(
      bench.parts.inputs.today,
      FlowJobs(
        checkPhone: () => throw StateError('adb'),
        checkRun: () => throw StateError('run'),
        pay: bench.flow.pay,
        findings: bench.flow.findings,
        problemOn: bench.flow.problemOn,
        plan: bench.flow.plan,
        markSick: () => throw StateError('pool'),
        raiseIfSick: bench.flow.raiseIfSick,
        isWorkoutOff: bench.flow.isWorkoutOff,
        pushSick: bench.flow.pushSick,
      ),
      recorder: bench.parts.recorder,
      close: () => closed++,
      isRelaxed: false,
    );
    await broken.start();
    expect(broken.view, isA<PenaltyView>());
    await broken.markSick();
    expect(broken.view, isA<SickRefusedView>());
    broken.stop();
    expect(closed, 0);
  });

  test('the wait for the phone ends with the form, not open', () async {
    create();
    await flow.start();
    expect((flow.view as PenaltyView).left, 3);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final view = flow.view as RetryView;
    expect(view.status, isNull);
    expect(view.canWrite, isTrue);
    expect(closed, 0);
  });

  test('a run is paid as a run', () async {
    create();
    bench.run = (status: CheckStatus.verified, message: '5 km');
    await flow.start();
    expect(bench.done, ['phone', 'run', 'pay runnerup_verified']);
    expect(closed, 1);
  });

  test('a payment that breaks leaves it locked, and it can be tried again, '
      'also by another program', () async {
    create();
    answer(CheckStatus.verified);
    bench.onPay = () => throw StateError('disk full');
    await flow.start();
    expect(flow.view, isA<RetryView>());
    expect(closed, 0);
    flow.standDownForCredit();
    expect(closed, 1);
  });

  test('no other reason closes it while it pays', () async {
    create();
    answer(CheckStatus.verified);
    bench.onPay = () => flow.standDownForCredit();
    await flow.start();
    expect(closed, 1);
    expect(bench.reasons, isEmpty);
  });

  test('a workout by hand of today opens it', () async {
    create();
    answer(CheckStatus.notVerified);
    await flow.start();
    await flow.submit(filled());
    expect(bench.warnings.where((text) => text.contains('refused')), isEmpty);
    expect(bench.done.last, 'pay manual_workout');
    expect(closed, 1);
  });

  test('an empty form, a full week and a past day are refused', () async {
    create();
    flow.write();
    final empty = (flow.view as FormView).form;
    await flow.submit(empty);
    expect(empty.isRefused, isTrue);
    final late = filled(day: '2027-01-07');
    await flow.submit(late);
    expect(late.isRefused, isTrue);
    bench.problem = 'two this week';
    final full = filled();
    await flow.submit(full);
    expect(full.isRefused, isTrue);
    expect(full.isBusy, isFalse);
    expect(bench.done, isEmpty);
    expect(closed, 0);
  });

  test('a workout of tomorrow is planned and opens nothing', () async {
    create();
    await flow.submit(filled(day: '2027-01-09'));
    expect((flow.view as PlannedView).day, '2027-01-09');
    expect(bench.done, ['plan 2027-01-09']);
    expect(closed, 0);
  });

  test('a sick day opens it', () async {
    create();
    await flow.start();
    await flow.markSick();
    expect(bench.done, containsAllInOrder(['sick', 'raise', 'push']));
    expect(bench.reasons, ['sick_day_marked']);
    expect(closed, 1);
  });

  test('a refused sick day does not', () async {
    create();
    bench.sick = (ok: false, message: 'a free day');
    await flow.markSick();
    expect(flow.view, isA<SickRefusedView>());
    expect(bench.done, ['sick']);
    expect(closed, 0);
  });

  test('the choice of a sick day rules this lock', () async {
    create();
    flow.layOver(SickLayer.choice);
    await flow.savedSick(isSick: false, kept: 'nothing');
    expect((flow.layer, closed), (SickLayer.none, 0));
    bench.isOff = false;
    await flow.savedSick(isSick: true, kept: 'workout');
    expect((flow.layer, closed), (SickLayer.kept, 0));
    bench.isOff = true;
    await flow.savedSick(isSick: true, kept: 'nothing');
    expect(closed, 1);
  });

  test('a relaxed day: no penalty, and a skip lasts for the day', () async {
    create(now: kWednesday);
    await flow.start();
    expect(flow.view, isA<OfferView>());
    await flow.check();
    expect(bench.done, ['phone']);
    final view = flow.view as RetryView;
    expect((view.canWrite, view.budget), (false, null));
    await flow.skip();
    expect(closed, 1);
    expect(bench.parts.inputs.today.isRelaxedSkipped, isFalse);

    create(now: kWednesday);
    await flow.start();
    await flow.skip();
    expect(closed, 1);
    expect(bench.parts.inputs.today.isRelaxedSkipped, isTrue);
  });
}
