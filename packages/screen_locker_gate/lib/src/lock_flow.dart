/// What the lock does from its first check to the moment it opens.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_gate/src/lock_view.dart';
import 'package:screen_locker_gate/src/manual_form.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// What the flow needs from outside.
class FlowJobs {
  /// Creates it.
  const new({
    required this.checkPhone,
    required this.checkRun,
    required this.pay,
    required this.findings,
    required this.problemOn,
    required this.plan,
    required this.markSick,
    required this.raiseIfSick,
    required this.isWorkoutOff,
    required this.pushSick,
  });

  /// Looks for the lifting of today.
  final Future<Check> Function() checkPhone;

  /// Looks for the run of today.
  final Future<Check> Function() checkRun;

  /// Writes a workout down and pays it.
  final Future<CreditResult> Function(Map<String, Object?> data) pay;

  /// Why the sources cannot be trusted.
  final Future<List<SourceFinding>> Function() findings;

  /// Why a workout by hand does not fit on a day.
  final Future<String?> Function(Day day) problemOn;

  /// Plans one for a later day.
  final Future<ScheduleResult> Function(ManualDraft draft, String day) plan;

  /// Makes today a sick day.
  final Future<MarkResult> Function() markSick;

  /// Writes the shutdown of a sick day.
  final Future<void> Function() raiseIfSick;

  /// Whether the sick day switches this lock off.
  final Future<bool> Function() isWorkoutOff;

  /// Sends the sick day to the other devices.
  final Future<void> Function() pushSick;
}

/// How long the lock waits. A demo is quick.
class FlowTimes {
  /// The times of a real lock.
  const new({
    this.penalty = 100 + 480,
    this.accept = const Duration(seconds: 2),
    this.open = const Duration(milliseconds: 1500),
    this.second = const Duration(seconds: 1),
  });

  /// Those of the demo.
  const new demo()
    : this(penalty: 10, accept: const Duration(milliseconds: 1500));

  /// The seconds without a phone, before he may write a workout down.
  final int penalty;

  /// From an accepted workout to its payment.
  final Duration accept;

  /// How long the rewards stay.
  final Duration open;

  /// One step of the count.
  final Duration second;
}

/// The state of the lock.
class LockFlow extends ChangeNotifier {
  /// Over [today]; [close] ends the lock.
  new(
    this.today,
    this.jobs, {
    required this.recorder,
    required this.close,
    required this.isRelaxed,
    this.times = const FlowTimes(),
  });

  /// What is known of today.
  final TodayState today;

  /// The work.
  final FlowJobs jobs;

  /// Writes the decisions down.
  final DecisionRecorder recorder;

  /// Ends the lock.
  final VoidCallback close;

  /// Whether the workout is only offered.
  final bool isRelaxed;

  /// The waits.
  final FlowTimes times;

  LockerHome get _home => today.relaxed.home;

  /// What it shows.
  LockView get view => _view;
  LockView _view = const WaitView('${Sign.phone} ${Sign.lift}');

  /// What lies over it.
  SickLayer get layer => _layer;
  SickLayer _layer = SickLayer.none;

  bool _isPaying = false;
  bool _isMarking = false;
  bool _isOver = false;
  Timer? _count;

  void _show(LockView view) {
    if (_isOver) return;
    _count?.cancel();
    _view = view;
    notifyListeners();
  }

  /// Shows the first screen.
  Future<void> start() async {
    if (isRelaxed) return _show(OfferView(today.weeklyCount));
    await check();
  }

  /// Looks for a workout. Another program may have written one down, and the
  /// log is right, whatever the phone says.
  Future<void> check() async {
    if (_isPaying) return;
    if (!isRelaxed && _hasWorkout()) return standDownForCredit();
    const wait = WaitView('${Sign.phone} ${Sign.lift}');
    _show(wait);
    final phone = await _ask(jobs.checkPhone, 'phone');
    if (_view != wait) return;
    if (phone.status == CheckStatus.verified) {
      return await _accept(Sign.lift, {
        'type': 'phone_verified',
        'source': phone.message,
      });
    }
    if (isRelaxed ||
        phone.status == CheckStatus.tooShort ||
        phone.status == CheckStatus.clockTampered) {
      return await _retry(phone);
    }
    // He may have run today.
    const runWait = WaitView('${Sign.phone} ${Sign.run}');
    _show(runWait);
    final run = await _ask(jobs.checkRun, 'run');
    if (_view != runWait) return;
    if (run.status == CheckStatus.verified) {
      return await _accept(Sign.run, {
        'type': 'runnerup_verified',
        'source': run.message,
      });
    }
    return switch (phone.status) {
      .stale || .noExercises || .notVerified => await _retry(phone),
      _ => _punish(phone),
    };
  }

  bool _hasWorkout() {
    try {
      return today.hasWorkout;
    } on Object catch (error) {
      _home.warn('The log of today cannot be read: $error');
      return false;
    }
  }

  /// A check that breaks is no workout, and the lock stays.
  Future<Check> _ask(Future<Check> Function() check, String name) async {
    try {
      return await check();
    } on Object catch (error, stack) {
      _home.warn('The check of the $name broke: $error\n$stack');
      return (status: CheckStatus.noPhone, message: '$error');
    }
  }

  ManualBudget get _budget {
    final pending = ManualPending(_home);
    return ManualBudget.of(
      _home,
      pending: pending.daysAhead(pending.waiting()).values,
    );
  }

  String get _summary => ManualBudget.of(_home).summary(_home.today());

  Future<void> _retry(Check check, {bool isAfterWait = false}) async {
    _home.warn('No workout (${check.status.code}): ${check.message}');
    final view = RetryView(
      status: isAfterWait ? null : check.status,
      budget: isRelaxed ? null : _summary,
      canWrite: !isRelaxed && !_budget.isClosed(_home.today()),
    );
    _show(view);
    if (isRelaxed) return;
    try {
      final found = await jobs.findings();
      if (found.isEmpty) return;
      _home.warn(explainFindings(found));
      if (_view == view) _show(view.doubting(found.length));
    } on Object catch (error) {
      _home.warn('The sources could not be judged: $error');
    }
  }

  /// Without a phone he waits, or taking it off would be the quick way to the
  /// form.
  void _punish(Check check) {
    _home.warn('The phone cannot be asked, so wait: ${check.message}');
    var left = times.penalty;
    _show(PenaltyView(left));
    _count = Timer.periodic(times.second, (timer) {
      if (--left > 0) {
        _view = PenaltyView(left);
        notifyListeners();
      } else {
        timer.cancel();
        unawaited(_retry(check, isAfterWait: true));
      }
    });
  }

  Future<void> _accept(String sign, Map<String, Object?> data) async {
    if (_isPaying) return;
    _isPaying = true;
    _show(WaitView('$sign ${Sign.ok}', isGood: true));
    try {
      await Future<void>.delayed(times.accept);
      final result = await jobs.pay(data);
      _show(OpenView(result, WeeklyStreak(_home).streak));
      await Future<void>.delayed(times.open);
      _end();
    } on Object catch (error, stack) {
      _home.warn('The workout could not be paid: $error\n$stack');
      // Else the credit watch would leave it closed forever.
      _isPaying = false;
      await _retry((status: CheckStatus.notVerified, message: '$error'));
    }
  }

  /// Waves the relaxed day away for the rest of it.
  Future<void> skip() async {
    if (_view is OfferView) {
      await LogWriter(_home).add(_home.today(), {'type': relaxedSkipType});
    }
    _end();
  }

  /// Shows the form for a workout by hand.
  void write() {
    if (_budget.isClosed(_home.today())) return;
    _show(FormView(ManualForm(_home.today(), warn: _home.warn), _summary));
  }

  /// Takes the form in. Only a workout of today opens the lock.
  Future<void> submit(ManualForm form) async {
    if (!form.begin()) return;
    try {
      final draft = form.draft;
      final text = form[FormCell.day].text;
      final now = _home.today();
      final wrong = draft.problem ?? dayProblem(text, today: now);
      if (wrong != null) return form.finish(wrong);
      final day = typedDay(text)!;
      if (day != now) {
        final (:isPlanned, id: _, :reason) = await jobs.plan(draft, text);
        if (!isPlanned) return form.finish(reason);
        _home.tell('Manual workout planned: $reason');
        return _show(PlannedView('$day'));
      }
      final full = await jobs.problemOn(day);
      if (full != null) return form.finish(full);
      form.finish();
      await _accept(Sign.form, draft.toData());
    } on Object catch (error, stack) {
      _home.warn('The form was not taken in: $error\n$stack');
      form.finish('$error\n$stack');
    }
  }

  /// Makes today a sick day, which opens this lock.
  Future<void> markSick() async {
    if (_isMarking || _isPaying) return;
    _isMarking = true;
    try {
      final (:ok, :message) = await jobs.markSick();
      if (!ok) {
        _home.warn('Today could not be made a sick day: $message');
        return _show(const SickRefusedView());
      }
      await _raise();
      unawaited(_push());
      _openSick('Marked today sick from the lock screen. $message');
    } on Object catch (error, stack) {
      _home.warn('Today could not be made a sick day: $error\n$stack');
      _show(const SickRefusedView());
    } finally {
      _isMarking = false;
    }
  }

  Future<void> _push() async {
    try {
      await jobs.pushSick();
    } on Object catch (error) {
      _home.warn('The sick day was not sent: $error');
    }
  }

  Future<void> _raise() async {
    try {
      await jobs.raiseIfSick();
    } on Object catch (error) {
      _home.warn('The shutdown of the sick day was not written: $error');
    }
  }

  void _openSick(String detail) {
    _record('sick_day_marked', detail);
    _end();
  }

  void _record(
    String reason,
    String detail, [
    Map<String, Object?> extra = const {},
  ]) {
    try {
      recorder.decided(
        LockDecision(
          locked: false,
          reason: reason,
          detail: detail,
          extra: extra,
        ),
      );
    } on Object catch (error) {
      _home.warn('The decision $reason was not written down: $error');
    }
  }

  /// Opens or closes the choice of the locks of a sick day. The screen under
  /// it goes on.
  void layOver(SickLayer layer) {
    _layer = layer;
    notifyListeners();
  }

  /// The choice was saved: the workout lock is off when today is sick and not
  /// [kept].
  Future<void> savedSick({required bool isSick, required String kept}) async {
    layOver(SickLayer.none);
    if (!isSick) return _home.warn('No sick day was saved; the lock stays');
    await _raise();
    if (await jobs.isWorkoutOff()) return _openSick('Keep-panel: $kept');
    _home.warn('The sick day keeps the workout lock (kept: $kept)');
    layOver(SickLayer.kept);
  }

  /// Another program paid a workout of today. Not while this one pays: its own
  /// screen closes the lock.
  void standDownForCredit() {
    if (_isPaying || _isOver) return;
    _record(
      'workout_credited_elsewhere',
      "Today's workout was credited while the lock was up.",
    );
    _end();
  }

  /// The morning was good after all; the next run asks the phone again.
  void standDownForMorning(MorningSkip skip) {
    if (_isPaying || _isOver) return;
    today.savePending();
    _record(
      'wake_alarm_skip_late',
      'Morning session carrot landed after the lock armed: $skip.',
      {
        'exempt_until': skip.exemptUntil.toIso8601String(),
        'outcome': skip.outcome,
      },
    );
    _end();
  }

  void _end() {
    if (_isOver) return;
    _isOver = true;
    _count?.cancel();
    close();
  }

  /// Ends it without a word, as a hold does.
  void stop() {
    _isOver = true;
    _count?.cancel();
  }
}
