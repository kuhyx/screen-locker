/// The records in the sync logs of all devices, as one set.
///
/// Pure: the caller fetched the texts. The sync and the Firebase stream share
/// it, so both count the same.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';

/// What one record holds.
typedef Payload = Map<String, Object?>;

/// A record by its id.
typedef SyncedRecord = (String id, Payload payload);

/// A payload with the time it was written at.
typedef Stamped = (Payload payload, Hlc stamp);

/// Whether [payload] is a workout that somebody wrote down by hand.
bool isManualPayload(Payload payload) => payload['kind'] == manualType;

/// Whether [payload] is a finished StrongLifts session.
///
/// It goes by the shape: the phone app writes no `kind`. Records of a PC share
/// these logs, and have neither exercises nor a duration.
bool isSessionPayload(Payload payload) => payload['exercises'] is List<Object?>;

/// Whether [payload] is a run or walk that a PC checked.
bool isRunPayload(Payload payload) => payload['kind'] == runnerUpType;

/// The [wanted] records of all devices: the newest copy of each, without any
/// that a device deleted.
///
/// [texts] has a path and a log for each device. A log that cannot be read is
/// left out with a warning. [what] names the records in the report.
Map<String, Stamped> unionOfDevices(
  LockerHome home,
  Iterable<(String path, String text)> texts,
  bool Function(Payload payload) wanted,
  String what,
) {
  final union = <String, Stamped>{};
  final deleted = <String>{};
  for (final (path, text) in texts) {
    final Log log;
    try {
      log = logOfText(text);
    } on FormatException catch (error) {
      home.warn('Corrupt sync data at $path: ${error.message}');
      continue;
    }
    // In one log the last copy of an id counts, so this goes by device first.
    final ofDevice = <String, Stamped>{};
    for (final record in log.values) {
      if (record.deleted) {
        deleted.add(record.id);
        continue;
      }
      if (record.fields['payload'] case (final Payload payload, final stamp)
          when wanted(payload)) {
        ofDevice[record.id] = (payload, stamp);
      }
    }
    for (final MapEntry(key: id, value: stamped) in ofDevice.entries) {
      final known = union[id];
      if (known == null || known.$2 < stamped.$2) union[id] = stamped;
    }
  }
  // After the union: one device deletes what another still has.
  for (final id in deleted) {
    if (union.remove(id) != null) {
      home.tell('Synced record $id was deleted; left out of the $what');
    }
  }
  return union;
}

/// The log in [text], as one device wrote it; throws a [FormatException].
Log logOfText(String text) {
  final json = pythonJsonDecode(text);
  if (json is! Map<String, Object?>) {
    throw const FormatException('the log is not a JSON object');
  }
  return {
    for (final MapEntry(key: id, value: data) in json.entries)
      id: _recordOf(data),
  };
}

/// Like [Record.fromJson], but each wrong shape is a [FormatException].
Record _recordOf(Object? data) {
  if (data case {
    'id': final String id,
    'fields': final Map<String, Object?> fields,
    'deleted': final deleted,
  }) {
    return Record(
      id: id,
      fields: {
        for (final MapEntry(key: name, :value) in fields.entries)
          name: switch (value) {
            [final value, final String stamp] => (value, Hlc.fromStr(stamp)),
            _ => throw FormatException('field $name of $id has no clock'),
          },
      },
      deleted: pythonTruthOf(deleted),
      deletedHlc: switch (data['deleted_hlc']) {
        null => null,
        final String stamp => Hlc.fromStr(stamp),
        _ => throw FormatException('the deletion of $id has no clock'),
      },
    );
  }
  throw const FormatException('a record without id, fields or deleted');
}
