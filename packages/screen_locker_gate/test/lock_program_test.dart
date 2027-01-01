/// From the start of the lock to its end: it locks, it opens for the right
/// reasons only, and a failure never leaves it open.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_gate/src/heat_screen.dart';
import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_gate/src/lock_program.dart';
import 'package:screen_locker_pc/gate_window.dart';

import 'support.dart';

const _look = Duration(milliseconds: 20);
const _noQueue = QueueResult(
  waited: Duration.zero,
  blockedBy: [],
  timedOut: false,
);

/// One run of the program.
class _Run {
  new(
    this.bench, {
    bool isDemo = false,
    Future<QueueResult> Function()? waitTurn,
  }) {
    addTearDown(() async {
      bench.hold();
      await code;
    });
    final program = LockProgram(
      bench.parts,
      isDemo: isDemo,
      screen: screen,
      vt: quietVt([]),
      runtimeDir: bench.runtime,
      waitTurn: (_, {onState}) async => await waitTurn?.call() ?? _noQueue,
      looks: const LockLooks(hold: _look, morning: _look, credit: _look),
      times: const FlowTimes(
        accept: Duration(milliseconds: 1),
        open: Duration(milliseconds: 1),
      ),
      flowJobs: bench.flow,
      ladderJobs: bench.ladder(_offer),
    );
    code = program.run((window, app) => shown.add((window, app as GateApp)));
    unawaited(code.then((_) => isOver = true));
  }

  final LockBench bench;
  final screen = FakeScreen();
  final shown = <(GateWindow, GateApp)>[];
  bool isOver = false;
  late final Future<int> code;

  /// What he answers about the heat; null: no window could open.
  bool? heat = false;

  Future<bool?> _offer(double celsius) async => heat;

  /// Long enough for some looks.
  Future<void> wait([int looks = 10]) => Future.delayed(_look * looks);

  void expectLocked() {
    expect(isOver, isFalse);
    expect(screen.held, isTrue);
    expect(shown, hasLength(1));
  }

  Future<void> expectOpen() async {
    expect(await code.timeout(const Duration(seconds: 30)), 0);
    expect(screen.held, isFalse);
    expect(screen.asked.last, 'hide');
    final claims = bench.runtime
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => !file.path.endsWith('instance.lock'));
    expect([
      for (final claim in claims)
        if (claim.path.contains('screen_locker')) claim.path,
    ], isEmpty);
  }

  Future<void> expectNothing() async {
    expect(await code.timeout(const Duration(seconds: 30)), 0);
    expect(shown, isEmpty);
    expect(screen.asked, isEmpty);
  }
}

void main() {
  test('it locks, and a workout of another program opens it', () async {
    final bench = LockBench();
    final run = _Run(bench);
    await run.wait();
    run.expectLocked();
    expect(bench.reasons, ['enforced']);
    bench.workOut();
    await run.expectOpen();
    expect(bench.reasons, ['enforced', 'workout_credited_elsewhere']);
  });

  test('a forged workout and a broken log keep it locked', () async {
    final bench = LockBench();
    final run = _Run(bench);
    await run.wait();
    bench.workOut(isSigned: false);
    await run.wait();
    run.expectLocked();
    bench.home.log.writeAsStringSync('{"2027-01-08": [');
    await run.wait();
    run.expectLocked();
    bench.workOut();
    await run.expectOpen();
  });

  test('a workout on the phone is paid and opens it', () async {
    final bench = LockBench()
      ..phone = [(status: CheckStatus.verified, message: 'squats')];
    final run = _Run(bench);
    await run.expectOpen();
    expect(bench.done, contains('pay phone_verified'));
    expect(bench.home.log.readAsStringSync(), contains('squats'));
  });

  test('a hold opens it', () async {
    final bench = LockBench();
    final run = _Run(bench);
    await run.wait();
    run.expectLocked();
    bench.hold();
    await run.expectOpen();
  });

  test('a skip that the alarm signs late opens it', () async {
    final bench = LockBench();
    final run = _Run(bench);
    await run.wait();
    run.expectLocked();
    bench.signMorning();
    await run.expectOpen();
    expect(bench.reasons.last, 'wake_alarm_skip_late');
    expect(bench.home.earlyBirdPending.existsSync(), isTrue);
  });

  test('no lock on a day that has its workout', () async {
    final bench = LockBench()..workOut();
    await _Run(bench).expectNothing();
    expect(bench.reasons, ['workout_logged_today']);
  });

  test('no second lock beside the first, whoever wrote it', () async {
    final bench = LockBench();
    final path = '${bench.runtime.path}/screen_locker-instance.lock';
    final other = await Process.start('flock', [
      '-n', path, '-c', 'echo on; read _', //
    ]);
    await other.stdout.first;
    await _Run(bench).expectNothing();
    expect(bench.reasons, isEmpty);
    other.stdin.writeln();
    await other.exitCode;

    final first = _Run(bench);
    await first.wait();
    final second = await Process.run('flock', ['-n', path, 'true']);
    expect(second.exitCode, isNot(0));
    first.expectLocked();
  });

  test('a turn that fails still locks', () async {
    final bench = LockBench();
    final run = _Run(bench, waitTurn: () => throw StateError('turn'));
    await run.wait();
    run.expectLocked();
    expect(bench.warnings.join(), contains('No turn'));
  });

  test('a wait behind the alarm is written down', () async {
    final bench = LockBench();
    final run = _Run(
      bench,
      waitTurn: () async => const QueueResult(
        waited: Duration(seconds: 3),
        blockedBy: ['wake_alarm'],
        timedOut: false,
      ),
    );
    await run.wait();
    run.expectLocked();
    expect(
      bench.home.decisions.readAsStringSync(),
      allOf(contains('queued_behind_holder'), contains('3s behind wake_alarm')),
    );
  });

  test('a relaxed day takes nothing, and a hold closes it', () async {
    final bench = LockBench(now: kWednesday);
    final run = _Run(bench);
    await run.wait();
    expect(run.isOver, isFalse);
    expect(run.screen.held, isFalse);
    expect(run.screen.asked, isNot(contains('cover')));
    expect(run.screen.cornered, (left: 333, top: 159, width: 700, height: 450));
    bench.hold();
    await run.expectOpen();
  });

  test('the heat: no skips nothing, yes settles the day', () async {
    for (final answer in [false, null]) {
      final run = _Run(LockBench()..celsius = 35)..heat = answer;
      await run.wait();
      run.expectLocked();
    }
    final bench = LockBench()..celsius = 35;
    final run = _Run(bench)..heat = true;
    await run.expectNothing();
    expect(bench.reasons.last, isNot('enforced'));
  });

  testWidgets('the question of the heat: a blind Enter skips nothing', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1366, 768)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final answers = <bool>[];
    final at = (
      monitor: monitorOf(1366, 768),
      theme: const GateTheme(),
      first: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: HeatScreen(
          celsius: 35.4,
          at: at,
          onAnswer: ({required skip}) => answers.add(skip),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('35°C'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tap(find.text(Sign.skip));
    expect(answers, [false, false, true]);
  });
}
