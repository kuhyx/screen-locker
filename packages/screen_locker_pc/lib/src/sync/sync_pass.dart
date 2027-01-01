/// One pass of the sync: publishes the workouts of this PC, and takes and pays
/// those of every other source.
library;

import 'package:screen_locker_pc/src/activity/run_backfill.dart';
import 'package:screen_locker_pc/src/credit/credit_slot.dart';
import 'package:screen_locker_pc/src/credit/workout_credit.dart';
import 'package:screen_locker_pc/src/earned/minutes.dart';
import 'package:screen_locker_pc/src/earned/path_unit.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/manual/manual_ingest.dart';
import 'package:screen_locker_pc/src/manual/manual_pending.dart';
import 'package:screen_locker_pc/src/sync/gate_share.dart';
import 'package:screen_locker_pc/src/sync/run_records.dart';
import 'package:screen_locker_pc/src/sync/session_ingest.dart';
import 'package:screen_locker_pc/src/sync/synced_workouts.dart';
import 'package:screen_locker_pc/src/sync/workout_push.dart';

/// Runs it. Make a new one for each pass, as it fetches the logs once.
class SyncPass {
  /// Creates it.
  const new({
    required this.home,
    required this.synced,
    required this.push,
    required this.credit,
    required this.share,
    required this.unit,
  });

  /// The files, the key and the clock.
  final LockerHome home;

  /// The workouts of all devices.
  final SyncedWorkouts synced;

  /// Publishes those of this PC.
  final WorkoutPush push;

  /// Pays what is new.
  final WorkoutCredit credit;

  /// Shares the gates.
  final GateShare share;

  /// The watch on the ledgers of the gates.
  final PathUnit unit;

  /// Everything, as the timer does it each 15 minutes.
  Future<void> run() async {
    await ingestManual();
    await ingestSessions();
    await fillWeek();
    // Before the bonuses, so a gate that was paid on another PC earns now.
    if (await share.share()) await credit.tonight.resetIfNewDay(again: true);
    await credit.tonight.applyBonuses();
    await unit.refresh();
  }

  /// Publishes the workouts of this PC and takes those by hand.
  Future<void> ingestManual() async {
    await push.push();
    final pulled = await synced.manual();
    final seen = {for (final (id, _) in pulled) id};
    // Without Firebase this PC holds the only copy of what it planned.
    final own = [
      for (final record in ManualPending(home).waiting())
        if (!seen.contains(record.$1)) record,
    ];
    _tell(
      'manual workouts',
      await ManualIngest(home).ingest([...pulled, ...own], onIngested: pay),
    );
  }

  /// Takes the planned workouts of this PC whose day has come. It needs no
  /// network, so the phone need not wait for it.
  Future<void> ingestDue() async => _tell(
    'planned workouts',
    await ManualIngest(home)
        .ingest(ManualPending(home).waiting(), onIngested: pay),
  );

  /// Takes the StrongLifts sessions.
  Future<void> ingestSessions() async => _tell(
    'sessions',
    await SessionIngest(home).ingest(await synced.sessions(), onIngested: pay),
  );

  /// Takes the runs that another PC checked, and then those in the files of the
  /// phone: a run that both PCs can read is there once, under one id.
  Future<void> fillWeek() async {
    final runs = await synced.runs();
    _tell('runs', await ingestRuns(home, runs, onIngested: _payRun));
    await RunBackfill(home, onIngested: pay).fillWeek();
  }

  void _tell(String what, List<String> ids) {
    if (ids.isNotEmpty) home.tell('Took $what: ${ids.join(', ')}');
  }

  /// Pays a run of the sync only when it counts for today. An older one was
  /// paid on its day by the PC that checked it; a new PC would pay them all.
  Future<void> _payRun(Map<String, Object?> data, List<Entry> before) async {
    final log = LogFile(home.log, warn: home.warn).load();
    final day = dayThatGained(log, data, warn: home.warn);
    if (day == '${home.today()}') return await pay(data, before);
    home.tell('The run ${data['source']} counts for $day, not for tonight');
  }

  /// Pays one workout that has just come in.
  Future<void> pay(Map<String, Object?> data, List<Entry> before) async {
    final result = await credit.payWritten(before, data);
    if (result.isPaid) {
      home.tell('The shutdown is later for ${data['source']}');
    } else if (result.extraMinutes > 0) {
      home.tell('+${span(result.extraMinutes)} for ${data['source']}');
    }
  }
}
