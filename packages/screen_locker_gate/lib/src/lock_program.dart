/// From the start of the lock program to its exit code.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:screen_locker_gate/src/heat_screen.dart';
import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_gate/src/lock_jobs.dart';
import 'package:screen_locker_gate/src/lock_screen.dart';
import 'package:screen_locker_gate/src/small_screen.dart';
import 'package:screen_locker_pc/gate_window.dart';
import 'package:sickdays_picker/sickdays_picker.dart' show SickDayWriter;

/// The longest wait for a sick day that is still being sent at the end.
const Duration _sendLimit = Duration(minutes: 1);

/// Between two looks at the reasons to open.
class LockLooks {
  /// The pauses of a real lock.
  const new({
    this.hold = const Duration(seconds: 30),
    this.morning = const Duration(seconds: 15),
    this.credit = kCreditPoll,
  });

  /// At the holds.
  final Duration hold;

  /// At the skip that the alarm signs.
  final Duration morning;

  /// At the log.
  final Duration credit;
}

/// Draws a window.
typedef ShowWindow = void Function(GateWindow window, Widget app);

/// One run of the lock. Only the code 0 means that the day is settled.
class LockProgram {
  /// Over the real [parts], or those of a test.
  new(
    this.parts, {
    required this.isDemo,
    required this.screen,
    this.vt,
    this.runtimeDir,
    this.waitTurn = waitForTurn,
    this.looks = const LockLooks(),
    this.times,
    this._flowJobs,
    this._ladderJobs,
  });

  /// The app.
  final LockerParts parts;

  /// Whether it takes nothing from other programs, and can be closed.
  final bool isDemo;

  /// The X server.
  final XScreen screen;

  /// The consoles; null for the real ones.
  final VtSwitch? vt;

  /// The folder of the claims; null for the real one.
  final Directory? runtimeDir;

  /// Waits behind the stronger locks.
  final Future<QueueResult> Function(
    Arbiter arbiter, {
    void Function(List<String> blockedBy, Duration waited)? onState,
  })
  waitTurn;

  /// The pauses between the looks.
  final LockLooks looks;

  /// The waits of the flow; null for the usual ones.
  final FlowTimes? times;

  final FlowJobs? _flowJobs;
  final LadderJobs? _ladderJobs;

  LockerHome get _home => parts.home;

  late final _jobs = LockJobs(parts);
  late final _writer = SickDayWriter(parts.inputs.pools.sick);

  /// Walks the ladder, and locks when it says so. [show] draws the window.
  Future<int> run(ShowWindow show) async {
    final single = _single();
    if (single == null) {
      _home.warn('Another workout lock runs already, so this one stops');
      return 0;
    }
    try {
      final end = await LockLadder(
        inputs: parts.inputs,
        tonight: parts.credit.tonight,
        recorder: parts.recorder,
        degraded: parts.degraded,
        jobs:
            _ladderJobs ??
            _jobs.ladderJobs((celsius) => _offerHeatSkip(celsius, show)),
      ).run();
      if (end != LadderEnd.stop) {
        await _lock(show, isRelaxed: end == LadderEnd.offer);
        _home.warn('The workout lock is closed; this run is over');
      }
      return 0;
    } finally {
      single.close();
    }
  }

  /// Keeps a second lock away, also one in Python: both lock this file. The
  /// kernel lets go when the program dies.
  LockableFile? _single() {
    final folder = (runtimeDir ?? defaultRuntimeDir())
      ..createSync(recursive: true);
    final path = '${folder.path}/screen_locker-instance.lock';
    final file = LockableFile.open(path, create: true);
    if (file == null) throw FileSystemException('Cannot open', path);
    if (file.tryLock()) return file;
    file.close();
    return null;
  }

  /// A window that blocks no other lock and takes no keys from them.
  GateWindow _offerWindow(XScreen on) => GateWindow(
    screen: on,
    arbiter: Arbiter(
      'screen_locker_offer',
      0,
      grab: GrabKind.none.name,
      disableVt: false,
      runtimeDir: runtimeDir,
      warn: _home.warn,
    ),
    vt: vt,
    policy: const GrabPolicy(kind: GrabKind.none, disableVt: false),
  );

  Future<bool?> _offerHeatSkip(double celsius, ShowWindow show) async {
    try {
      final window = _offerWindow(screen);
      var isSkipped = false;
      void answer({required bool skip}) {
        isSkipped = skip;
        unawaited(window.close());
      }

      show(
        window,
        GateApp(
          key: ValueKey(window),
          window: window,
          surface: (context, at) =>
              HeatScreen(celsius: celsius, at: at, onAnswer: answer),
        ),
      );
      await window.open(wait: false);
      await window.closed;
      return isSkipped;
    } on Object catch (error, stack) {
      _home.warn('The heat could not be asked about: $error\n$stack');
      return null;
    }
  }

  GateWindow _lockWindow() {
    final policy = GrabPolicy(
      kind: isDemo ? GrabKind.local : GrabKind.global,
      disableVt: !isDemo,
      preemptWeakerHolder: !isDemo,
    );
    return GateWindow(
      screen: screen,
      arbiter: Arbiter(
        'screen_locker',
        kRankScreenLocker,
        grab: policy.kind.name,
        disableVt: policy.disableVt,
        runtimeDir: runtimeDir,
        warn: _home.warn,
      ),
      vt: vt,
      policy: policy,
    );
  }

  /// Waits for the stronger locks. A failure must not leave the screen open.
  Future<void> _takeTurn(Arbiter arbiter) async {
    final state = QueueState(_home);
    try {
      arbiter.publish();
      final turn = await waitTurn(
        arbiter,
        onState: (names, waited) =>
            state.publish(names, waited.inMicroseconds / 1e6),
      );
      if (!turn.queued) return;
      parts.recorder.aborted(
        'queued_behind_holder',
        'Waited ${turn.waited.inSeconds}s behind ${turn.blockedBy.join(', ')} '
            'before the screen was free; arming now'
            '${turn.timedOut ? ' (deadline hit)' : ''}.',
      );
    } on Object catch (error, stack) {
      _home.warn('No turn, locking now: $error\n$stack');
      state.clear();
    }
  }

  Future<void> _lock(ShowWindow show, {required bool isRelaxed}) async {
    final window = isRelaxed
        ? _offerWindow(SmallScreen(screen))
        : _lockWindow();
    if (!isRelaxed) await _takeTurn(window.arbiter);
    final flow = LockFlow(
      parts.inputs.today,
      _flowJobs ??
          _jobs.flowJobs(pushSick: parts.inputs.pools.sick.pool.syncQuietly),
      recorder: parts.recorder,
      close: () => unawaited(window.close()),
      isRelaxed: isRelaxed,
      times: times ?? (isDemo ? const FlowTimes.demo() : const FlowTimes()),
    );
    show(
      window,
      GateApp(
        key: ValueKey(window),
        window: window,
        surface: (context, at) => LockScreen(
          flow: flow,
          window: window,
          at: at,
          writer: _writer,
          canClose: isDemo || isRelaxed,
        ),
      ),
    );
    await window.open(wait: false);
    final stop = _watch(window, flow);
    unawaited(flow.start());
    await window.closed;
    stop();
    flow.stop();
    try {
      await _writer.idle.timeout(_sendLimit);
    } on TimeoutException {
      _home.warn('The sick day was not sent in time');
    }
  }

  /// Looks for the reasons to open. Gives what ends the looking.
  void Function() _watch(GateWindow window, LockFlow flow) {
    final timers = [
      Timer.periodic(looks.hold, (_) {
        if (!workoutHoldActive(_home)) return;
        _home.warn('A test hold began, so the lock closes');
        flow.stop();
        unawaited(window.close());
      }),
      Timer.periodic(looks.morning, (_) => unawaited(_lookAtMorning(flow))),
      watchCredit(
        [_home.log.path],
        isDone: () => parts.inputs.today.hasWorkout,
        onCredit: flow.standDownForCredit,
        poll: looks.credit,
        warn: _home.warn,
      ),
    ];
    return () {
      for (final timer in timers) {
        timer.cancel();
      }
    };
  }

  /// The alarm signs a skip only in these hours.
  Future<void> _lookAtMorning(LockFlow flow) async {
    final now = _home.now();
    final minute = now.hour * 60 + now.minute;
    if (minute < 5 * 60 || minute >= 17 * 60 + 30) return;
    try {
      final skip = await parts.inputs.morning.skip(wait: false);
      if (skip != null) flow.standDownForMorning(skip);
    } on Object catch (error) {
      _home.warn('The morning could not be read, the lock stays: $error');
    }
  }
}
