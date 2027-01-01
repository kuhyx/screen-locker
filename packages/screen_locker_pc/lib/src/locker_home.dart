/// Where the files are and what the clock says, for every part of the PC side.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';

/// The folders of screen_locker under one home folder, with clock and key.
class LockerHome {
  /// Creates it; tests pass folders of their own and a clock that stands.
  new(
    this.home, {
    required this.code,
    this.clock = DateTime.now,
    this.warn = warnOnStderr,
    this.tell = _onStderr,
    File? keyFile,
  }) : integrity = LogIntegrity(keyFile: keyFile, warn: warn);

  /// The home folder of who runs this.
  final String home;

  /// The folder with the Python code: the log and its state lie next to it.
  final String code;

  /// The time now.
  final DateTime Function() clock;

  /// Where a warning goes.
  final GateLog warn;

  /// Where a report goes of what was done.
  final GateLog tell;

  /// What signs the entries.
  final LogIntegrity integrity;

  /// All workouts, by day.
  File get log => File('$code/log.json');

  /// What a missed alarm costs, signed by wake-alarm.
  File get workdayPenalty =>
      File('$home/.local/state/wake_alarm/workday_penalty.json');

  /// The folder of the shared sick days.
  Directory get sickDays => Directory('$home/.local/share/sickdays');

  /// The folder of the shared free days.
  Directory get freeDays => Directory('$home/.local/share/freedays');

  /// The workouts and rest days that earn time, as the other apps read them.
  File get workoutLedger =>
      File('$home/.local/share/workout_locker/ledger.json');

  /// The rest days that were declared ahead.
  File get restDays => File('$code/rest_days.json');

  /// What the shutdown of today has in it already.
  File get shutdownBase => File('$code/shutdown_base.json');

  /// How far a floor lifted the shutdown of today.
  File get graceFloor => File('$code/grace_floor.json');

  /// The weeks in a row with enough workouts.
  File get extraBenefits => File('$code/extra_benefits_state.json');

  /// The records that stay deleted in the sync.
  File get syncTombstones => File('$code/sync_tombstones.json');

  /// The workouts written down by hand for a later day.
  File get manualPending => File('$code/manual_pending.json');

  /// That today the lock waits for a workout until the morning ends.
  File get earlyBirdPending => File('$code/early_bird_pending.json');

  /// Each decision of the lock, one in a line.
  File get decisions =>
      File('$home/.local/share/screen_locker/decisions.jsonl');

  /// Who holds the screen while this lock waits for it.
  File get queueState =>
      File('$home/.local/share/screen_locker/queue_state.json');

  /// The folders where the exported runs of the phone arrive. Another program
  /// moves each one on to the second.
  List<Directory> get runExports => [
    Directory('$home/data/cloud/RunnerUp'),
    Directory('$home/data/cloud/RunnerUp/processed'),
  ];

  /// The name of this PC in the sync.
  File get deviceId => File('$home/.local/share/screen_locker/.device_id');

  /// What the last sync has seen of each device.
  File get syncState =>
      File('$home/.local/share/screen_locker/sync_state.json');

  /// The folder of the settings of all programs.
  Directory get settings => Directory('$home/.config');

  /// The Firebase project that all programs of the user share.
  File get firebaseConfig => File('${settings.path}/crdt-sync/firebase.json');

  /// The sync password that they share.
  File get syncPassword => File('${settings.path}/crdt-sync/password');

  /// What the gates on the other PCs earned.
  File get gateFacts =>
      File('$home/.local/share/screen_locker/gate_facts.json');

  /// The skips that wake-alarm signed for today.
  File get morningSession =>
      File('$home/.local/state/wake_alarm/morning_session.json');

  /// Whether there is a key that is not empty. An empty one would let anybody
  /// sign, so nothing counts then.
  bool get hasKey {
    try {
      final key = integrity.keyFile.readAsBytesSync();
      return pythonStrip(String.fromCharCodes(key)).isNotEmpty;
    } on FileSystemException catch (error) {
      warn('Cannot read the signing key: $error');
      return false;
    }
  }

  /// The time now, in local time.
  DateTime now() => clock().toLocal();

  /// The local calendar day, the key of every file that is kept by day.
  Day today() => Day.of(clock());
}

void _onStderr(String text) => stderr.writeln('INFO: $text');
