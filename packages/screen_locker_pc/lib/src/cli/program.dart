/// Puts the real parts together behind the `screen_locker` program.
library;

import 'dart:async';
import 'dart:io';

import 'package:dart_mcp/stdio.dart';
import 'package:earned_time/earned_time.dart';
import 'package:focus_project/focus_project.dart';
import 'package:gatelock/gatelock.dart';
import 'package:screen_locker_pc/src/activity/run_backfill.dart';
import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/checks/post_sync.dart';
import 'package:screen_locker_pc/src/checks/watch_runs.dart';
import 'package:screen_locker_pc/src/cli/backfill_command.dart';
import 'package:screen_locker_pc/src/cli/command_line.dart';
import 'package:screen_locker_pc/src/cli/manual_command.dart';
import 'package:screen_locker_pc/src/cli/rest_command.dart';
import 'package:screen_locker_pc/src/credit/credit_notify.dart';
import 'package:screen_locker_pc/src/credit/workout_credit.dart';
import 'package:screen_locker_pc/src/days/day_pools.dart';
import 'package:screen_locker_pc/src/decision/lock_decision.dart';
import 'package:screen_locker_pc/src/decision/lock_facts.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/earned/gates.dart';
import 'package:screen_locker_pc/src/earned/lock_answers.dart';
import 'package:screen_locker_pc/src/earned/path_unit.dart';
import 'package:screen_locker_pc/src/earned/shutdown_config.dart';
import 'package:screen_locker_pc/src/earned/shutdown_target.dart';
import 'package:screen_locker_pc/src/earned/tonight.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/manual/manual_ingest.dart';
import 'package:screen_locker_pc/src/manual/manual_schedule.dart';
import 'package:screen_locker_pc/src/mcp/status_mcp_server.dart';
import 'package:screen_locker_pc/src/mcp/status_tools.dart';
import 'package:screen_locker_pc/src/phone/clock_check.dart';
import 'package:screen_locker_pc/src/server/poke_command.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/server/status_server.dart';
import 'package:screen_locker_pc/src/status/health.dart';
import 'package:screen_locker_pc/src/status/snapshot.dart';
import 'package:screen_locker_pc/src/status/status_text.dart';
import 'package:screen_locker_pc/src/stream/start_stream.dart';
import 'package:screen_locker_pc/src/sync/firebase_access.dart';
import 'package:screen_locker_pc/src/sync/gate_share.dart';
import 'package:screen_locker_pc/src/sync/sync_pass.dart';
import 'package:screen_locker_pc/src/sync/synced_workouts.dart';
import 'package:screen_locker_pc/src/sync/workout_push.dart';

/// Shows the lock, and returns the exit code of this program.
typedef ShowLock = Future<int> Function({required bool isDemo});

/// Reports the errors of this app under the name that Python used.
ErrorReporter lockerErrors() =>
    ErrorReporter(app: 'screen-locker', repo: 'kuhyx/screen-locker');

/// The focus project of a day, with the limits of that day.
FocusLookup focusIn(FocusProjects projects) => (day) {
  final project = projects.active(day);
  return project == null
      ? null
      : FocusProject(
          start: project.start,
          dailyMinutes: project.dailyOn(day),
          replaces: project.replaces.toSet(),
        );
};

/// The parts of the app over one home folder.
class LockerParts {
  /// Over the files of [home]. A test gives its own [run], [config] and
  /// [focus], so it never moves the shutdown of this PC.
  new(
    this.home, {
    RunCommand? run,
    this._config,
    FocusLookup? focus,
    LockReader? cs2,
    DecisionInputs? inputs,
    AskOffset? ask,
    FirebaseAccess Function(DegradedSources degraded)? access,
  }) : run = run ?? commandsOf(home),
       inputs = inputs ?? DecisionInputs(home),
       ask = ask ?? (() => askNtp(home)),
       _locks = LockAnswers(cs2 ?? lockDay) {
    _earned = EarnedTime(
      focus: focus ?? focusIn(FocusProjects(clock: home.clock, log: home.warn)),
      lock: _locks.read,
      clock: home.clock,
      log: home.warn,
    );
    this.access = access?.call(degraded) ?? FirebaseAccess(home, degraded);
  }

  /// The files and the clock.
  final LockerHome home;

  /// Runs programs of the system.
  final RunCommand run;

  final ShutdownConfig? _config;
  final LockAnswers _locks;
  late final EarnedTime _earned;

  /// What the lock asks before it decides.
  final DecisionInputs inputs;

  /// Asks the internet for the time.
  final AskOffset ask;

  /// The sources that could not be asked.
  final DegradedSources degraded = DegradedSources();

  /// The shared store.
  late final FirebaseAccess access;

  /// The shutdown time.
  late final ShutdownConfig config = _config ?? ShutdownConfig(home, run: run);

  /// The gates and their ledgers.
  late final Gates gates = Gates(home, _earned, DayPools(home), locks: _locks);

  /// What today has earned.
  late final target = TargetReader(gates);

  /// Pays workouts.
  late final credit = WorkoutCredit(Tonight(config, target), CreditNotify(run));

  /// The units of the lock.
  late final armed = ArmedState(run);

  /// Writes the decisions down.
  late final recorder = DecisionRecorder(home, armed);

  /// The watch on the ledgers.
  late final unit = PathUnit(gates, run);

  /// Reads the status.
  late final reader = StatusReader(
    inputs: inputs,
    config: config,
    target: target,
    armed: armed,
    degraded: degraded,
  );

  /// One sync. It asks for the workouts only once, so each run needs its own.
  SyncPass syncPass() => SyncPass(
    home: home,
    synced: SyncedWorkouts(access),
    push: WorkoutPush(access),
    credit: credit,
    share: GateShare(access, gates),
    unit: unit,
  );

  /// The modes, which print with [emit] and [complain]. [lock] shows the
  /// lock, and the [page] is what the web server gives out.
  CommandLine commandLine({
    required void Function(String line) emit,
    required void Function(String line) complain,
    required ShowLock lock,
    required Directory page,
  }) => CommandLine(
    emit: emit,
    warn: complain,
    poke: _poke,
    run: {
      '--production': (_) => lock(isDemo: false),
      '--demo': (_) => lock(isDemo: true),
      '--status': (_) => _status(emit),
      '--summary': (_) async {
        emit('${(await reader.payload())['summary_line']}');
        return 0;
      },
      '--state': (_) async {
        emit('${(await reader.payload())['compliance_state']}');
        return 0;
      },
      '--sync-only': (_) => _silent('--sync-only', syncPass().run),
      '--apply-bonuses': (_) =>
          _silent('--apply-bonuses', credit.tonight.applyBonuses),
      '--log-manual-workout': ManualCommand(
        home,
        ManualSchedule(SyncedWorkouts(access), WorkoutPush(access)),
      ).run,
      '--declare-rest-day': RestCommand(home, ask: ask, emit: emit).run,
      '--backfill-workout-ledger': BackfillCommand(home, emit: emit).run,
      'web': (_) => _web(page),
      'mcp': (_) => _mcp(),
      'watch-runs': (_) => WatchRuns(home, run).watchAll(),
      'post-sync': (values) => PostSync(
        home,
        run: run,
        complain: complain,
        canAsk: ArmedState.available(),
      ).check(isQuiet: values.containsKey('--quiet')),
      'path-unit': (_) async {
        // The text ends with a line break of its own.
        emit(unit.text.trimRight());
        return 0;
      },
    },
  );

  /// Runs [work], and then says that this [mode] never locks: who looks for
  /// the lock in the journal must not take a sync for it.
  Future<int> _silent(String mode, Future<void> Function() work) async {
    await work();
    await recorder.noDecision(mode);
    return 0;
  }

  Future<int> _status(void Function(String line) emit) => _silent(
    '--status',
    StatusText(
      config: config,
      pools: inputs.pools,
      runs: RunBackfill(home, onIngested: syncPass().pay),
      emit: emit,
    ).write,
  );

  Future<int> _poke(List<String> words) async {
    final pays = PokeCredit(
      credit,
      manual: ManualIngest(home).ingest,
      takeDue: syncPass().ingestDue,
    );
    final server = await startPoke(
      words,
      credit: pays,
      startStream: (gate) =>
          startSessionStream(pays, gate, recover: access.recover),
    );
    return server == null ? 1 : await _forever();
  }

  Future<int> _web(Directory page) async {
    await StatusServer.start(
      home,
      page: page,
      status: reader.payload,
      health: () => healthPayload(home, armed, canAsk: ArmedState.available()),
    );
    return await _forever();
  }

  Future<int> _mcp() async {
    final server = StatusMcpServer(
      stdioChannel(input: stdin, output: stdout),
      StatusTools(inputs, payload: reader.payload),
    );
    await server.done;
    return 0;
  }

  /// A server runs until systemd stops it.
  static Future<int> _forever() => Completer<int>().future;
}

/// Runs the program; an error that nobody expected is reported and gives 1.
Future<int> runReporting(
  ErrorReporter errors,
  Future<int> Function() program,
) async {
  final done = Completer<int>();
  void fail(Object error, StackTrace stack) {
    errors.report('uncaught', error, stack);
    stderr.writeln('$error\n$stack');
    if (!done.isCompleted) done.complete(1);
  }

  unawaited(
    runZonedGuarded(() async {
      final code = await program();
      if (!done.isCompleted) done.complete(code);
    }, fail),
  );
  return await done.future;
}
