/// Fetches the workouts of all devices out of the shared store.
library;

import 'package:collection/collection.dart';
import 'package:crdt_sync/crdt_sync.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/sync/firebase_access.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';
import 'package:screen_locker_pc/src/sync/sync_retry.dart';

/// The folder with one folder for each device. A phone gets a new name with
/// each install, so nobody may expect one.
const workoutDevices = 'screen-locker-sync/devices';

/// The newest session, null without one; [error] says that the sync broke.
typedef NewestSession = ({Payload? session, String? error});

/// The workouts of one pass: the logs are fetched once for all questions.
class SyncedWorkouts {
  /// Over the store of [access].
  new(this.access, {this.pause = Future.delayed});

  /// Gives the store.
  final FirebaseAccess access;

  /// Waits between two tries.
  final Pause pause;

  List<(String path, String text)>? _texts;

  LockerHome get _home => access.home;

  /// The log of each device; null when there is no store. Throws when the
  /// folder of the devices cannot be listed.
  Future<List<(String, String)>?> _fetch() async {
    if (_texts case final known?) return known;
    final (:store, reason: _) = await access.connect();
    if (store == null) return null;
    final devices = await withRetry(
      () => store.listDirectory(workoutDevices),
      what: 'list the devices of the sync',
      warn: _home.warn,
      pause: pause,
    );
    final texts = <(String, String)>[];
    for (final device in devices) {
      final path = '$workoutDevices/$device/log.json';
      try {
        final text = await store.getFileText(path);
        if (text != null) texts.add((path, text));
      } on RemoteSyncError catch (error) {
        _home.warn('Could not fetch $path ($error); its workouts do not count');
      }
    }
    return _texts = texts;
  }

  Future<Map<String, Stamped>> _all(
    bool Function(Payload payload) wanted,
    String what,
  ) async {
    try {
      final texts = await _fetch();
      if (texts == null) return {};
      return unionOfDevices(_home, texts, wanted, what);
    } on RemoteSyncError catch (error) {
      _home.warn('Could not reach the sync ($error); no $what from it');
      return {};
    }
  }

  static List<SyncedRecord> _plain(Map<String, Stamped> found) => [
    for (final MapEntry(key: id, value: (payload, _)) in found.entries)
      (id, payload),
  ];

  /// The workouts that somebody wrote down by hand.
  Future<List<SyncedRecord>> manual() async =>
      _plain(await _all(isManualPayload, 'manual workouts'));

  /// The finished StrongLifts sessions.
  Future<List<SyncedRecord>> sessions() async =>
      _plain(await _all(isSessionPayload, 'sessions'));

  /// The runs and walks that a PC checked, the oldest first: then each PC files
  /// the first run of a day before its extra one.
  Future<List<SyncedRecord>> runs() async {
    final found = await _all(isRunPayload, 'runs and walks');
    final runs = [...found.entries];
    // Records of one moment keep their order, which `List.sort` may change.
    mergeSort(runs, compare: (a, b) => a.value.$2.compareTo(b.value.$2));
    return [
      for (final MapEntry(key: id, value: (payload, _)) in runs) (id, payload),
    ];
  }

  /// The newest StrongLifts session of all devices.
  Future<NewestSession> newestSession() async {
    final Map<String, Stamped> found;
    try {
      final texts = await _fetch();
      if (texts == null) return (session: null, error: null);
      found = unionOfDevices(_home, texts, isSessionPayload, 'sessions');
    } on RemoteSyncError catch (error) {
      _home.warn('Could not fetch the synced sessions: $error');
      return (session: null, error: '$error');
    }
    Stamped? newest;
    for (final stamped in found.values) {
      if (newest == null || newest.$2 < stamped.$2) newest = stamped;
    }
    return (session: newest?.$1, error: null);
  }
}
