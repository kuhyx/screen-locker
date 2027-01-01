/// Publishes the workouts of this PC to the other devices.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/ledger/settle.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/credit_rule.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/log_writer.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';
import 'package:screen_locker_pc/src/manual/manual_pending.dart';
import 'package:screen_locker_pc/src/python_repr.dart';
import 'package:screen_locker_pc/src/stream/device_logs.dart' show devicesPath;
import 'package:screen_locker_pc/src/sync/firebase_access.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';
import 'package:screen_locker_pc/src/sync/sync_retry.dart';
import 'package:screen_locker_pc/src/sync/tombstones.dart';

/// Whether it went out, how many records there were, and what happened.
typedef PushResult = ({bool isPushed, int count, String reason});

/// The name of this PC in the sync.
Future<String> deviceNameOf(LockerHome home) async {
  final device = await loadDeviceIdentity(
    home.deviceId,
    legacyId: legacyDeviceId,
  );
  return device.deviceId;
}

/// Writes the log of this PC into the shared store.
class WorkoutPush {
  /// Over the store of [access].
  const new(this.access, {this.pause = Future.delayed});

  /// Gives the store.
  final FirebaseAccess access;

  /// Waits between two tries.
  final Pause pause;

  LockerHome get _home => access.home;

  /// Every workout that counts, by the id that the phone knows it by too, with
  /// the planned ones and what was deleted.
  Future<Log> records() async {
    final device = await deviceNameOf(_home);
    final file = LogFile(_home.log, warn: _home.warn);
    // First, so the walks that gave way are among the deleted ones below.
    await Settle(_home).replacedWalks(file.load(withSuperseded: true));
    final log = <String, Record>{};
    for (final MapEntry(key: day, value: entries) in file.load().entries) {
      for (final entry in entries) {
        final record = _recordOf(day, entry, device);
        if (record != null) log[record.id] = record;
      }
    }
    for (final MapEntry(:key, :value) in ManualPending(
      _home,
    ).records().entries) {
      // Once the log has it, its copy is the right one.
      log.putIfAbsent(key, () => value);
    }
    return log..addAll(Tombstones(_home).records());
  }

  Record? _recordOf(String day, Entry entry, String device) {
    final data = dataOf(entry);
    final type = data?['type'];
    if (data == null || type is! String || !countedTypes.contains(type)) {
      return null;
    }
    final id = idOfEntry(day, entry);
    final stamp = _millisecondOf(day, entry['timestamp']);
    if (id == null || stamp == null) {
      _home.warn('The workout of $day has no id or day; it is not synced');
      return null;
    }
    return Record(
      id: id,
      fields: {
        'payload': (
          <String, Object?>{...data, 'kind': type, 'date': day},
          Hlc.newTick(device, wallTimeMsOverride: stamp),
        ),
      },
    );
  }

  /// The time of an entry, which may not change from push to push: without one
  /// it is the start of its day.
  int? _millisecondOf(String day, Object? written) {
    final at = written is String ? pythonInstantOf(written) : null;
    if (at != null) return (secondsOf(at) * 1000).truncate();
    _home.warn(
      'The workout of $day has the time ${pythonReprOfAny(written)}; the sync '
      'takes the start of its day',
    );
    return switch (dayOfKey(day)) {
      Day(:final year, :final month, :final day) => DateTime.utc(
        year,
        month,
        day,
      ).millisecondsSinceEpoch,
      null => null,
    };
  }

  /// Pushes all of them, so it also brings what an earlier push left behind.
  /// It never throws: the result and the log say why nothing went out.
  Future<PushResult> push() async {
    final log = await records();
    final count = log.length;
    PushResult failed(String reason) {
      _home.warn('The workouts of this PC were NOT synced ($count): $reason');
      return (isPushed: false, count: count, reason: reason);
    }

    if (log.isEmpty) return failed('no counted workouts in ${_home.log.path}');
    final (:store, :reason) = await access.connect();
    if (store == null) return failed(reason);
    final device = await deviceNameOf(_home);
    final Log merged;
    try {
      merged = await withRetry(
        () => syncLog(
          client: store,
          deviceId: device,
          legacyDeviceId: legacyDeviceId,
          pathPrefix: devicesPath,
          localLog: {...log, budgetRecordId: budgetRecord(device)},
          encode: _encode,
          decode: logOfText,
          stateStore: PersistedSyncStateStore(
            FileLogPersistence(_home.syncState),
          ),
          onPeerSkipped: (peer, error) =>
              _home.warn('The log of $peer is unreadable: $error'),
        ),
        what: 'push the workouts of this PC',
        warn: _home.warn,
        pause: pause,
      );
    } on RemoteSyncError catch (error) {
      _home.warn('The push of $count workouts FAILED: $error');
      return (isPushed: false, count: count, reason: 'sync error: $error');
    }
    // The phone may have deleted a planned one.
    ManualPending(_home).settle([
      for (final record in merged.values)
        if (record.deleted) record.id,
    ]);
    _home.tell('Synced $count workouts');
    return (isPushed: true, count: count, reason: 'pushed');
  }
}

/// The bytes of Python, so a change of the program is no change of the log.
String _encode(Log log) => pythonJsonEncode({
  for (final MapEntry(key: id, value: record) in log.entries)
    id: record.toJson(),
});

/// The record with the limits of workouts by hand.
const budgetRecordId = 'config:manual_budget';

/// Tells the phone the limits, so a change needs no new app there. Its time
/// stands still, as the same limits must give the same bytes.
Record budgetRecord(String device) => Record(
  id: budgetRecordId,
  fields: {
    'payload': (
      const <String, Object?>{
        'kind': 'manual_budget_config',
        'week_cap': manualPerWeek,
        'month_cap': manualPerMonth,
      },
      Hlc.newTick(device, wallTimeMsOverride: 0),
    ),
  },
);
