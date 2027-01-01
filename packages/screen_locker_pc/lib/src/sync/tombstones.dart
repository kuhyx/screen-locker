/// The records that this PC keeps deleted in the sync.
///
/// Each push writes the whole log of this PC again, so a deletion that is not a
/// part of it would be undone. The signed workout log keeps its entry.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:gatelock/gatelock.dart' show utcIsoText;
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/state_file.dart';

/// Reads and adds them.
class Tombstones {
  /// Over the file of [home].
  const new(this.home);

  /// The file and the clock.
  final LockerHome home;

  StateFile get _file =>
      StateFile(home, home.syncTombstones, label: 'Deleted sync records');

  Map<String, Object?> _load() => {
    for (final MapEntry(key: id, :value) in _file.read().entries)
      if (value is Map<String, Object?>) id: value,
  };

  /// Marks the record [id] as deleted by [deviceId]; false if it was already,
  /// or if the file cannot be written.
  bool add(String id, String deviceId, {required String reason}) {
    final all = _load();
    if (all.containsKey(id)) return false;
    final now = home.now();
    all[id] = {
      // It is kept, so a further push writes the same.
      'deleted_hlc': Hlc.newTick(
        deviceId,
        wallTimeMsOverride: now.millisecondsSinceEpoch,
      ).toStr(),
      'reason': reason,
      'tombstoned_at': utcIsoText(now),
    };
    return _file.write(all, sortKeys: true, end: '\n');
  }

  /// All of them, for a push. One without a good time is left out, as no other
  /// PC could say what came later.
  Map<String, Record> records() {
    final found = <String, Record>{};
    for (final MapEntry(key: id, value: raw) in _load().entries) {
      final text = (raw! as Map<String, Object?>)['deleted_hlc'];
      try {
        found[id] = Record(
          id: id,
          fields: const {},
          deleted: true,
          deletedHlc: Hlc.fromStr('$text'),
        );
      } on FormatException catch (error) {
        home.warn('Deleted sync record $id has no usable time: $error');
      }
    }
    return found;
  }
}
