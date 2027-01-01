/// Reads the event stream that Firebase sends for the logs of all devices.
///
/// Pure. Each log is one text at `<device>/log~2Ejson`, so an event comes down
/// to "these devices now have this text, or none".
library;

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/python_repr.dart';

/// The name of a log under its device.
const logLeaf = 'log.json';

/// One event: its name, and its data lines as one text.
typedef SseEvent = ({String name, String data});

/// What an event changes: the new text by device, null for one that lost it.
/// When it [isFull], a device that is not in [updates] is gone too.
typedef DeviceUpdates = ({bool isFull, Map<String, String?> updates});

/// The lines in [chunks], each as soon as it has arrived.
///
/// [onBytes] gets the size of each chunk. Throws a [FormatException] on bytes
/// that are no UTF-8.
Stream<String> sseLines(
  Stream<List<int>> chunks, {
  void Function(int size)? onBytes,
}) async* {
  var pending = <int>[];
  await for (final chunk in chunks) {
    onBytes?.call(chunk.length);
    var start = 0;
    for (
      var end = chunk.indexOf(10);
      end >= 0;
      end = chunk.indexOf(10, start)
    ) {
      pending.addAll(chunk.getRange(start, end));
      while (pending.isNotEmpty && pending.last == 13) {
        pending.removeLast();
      }
      yield utf8.decode(pending);
      pending = [];
      start = end + 1;
    }
    pending.addAll(chunk.skip(start));
  }
}

/// The events in [lines]; an empty line ends each.
Stream<SseEvent> sseEvents(Stream<String> lines) async* {
  var name = '';
  var data = <String>[];
  await for (final line in lines) {
    if (line.isEmpty) {
      if (name.isNotEmpty || data.isNotEmpty) {
        yield (name: name.isEmpty ? 'message' : name, data: data.join('\n'));
      }
      name = '';
      data = [];
    } else if (line.startsWith('event:')) {
      name = line.substring('event:'.length).trim();
    } else if (line.startsWith('data:')) {
      data.add(line.substring('data:'.length).trimLeft());
    }
  }
}

/// What a `put` or `patch` changes. Throws a [FormatException] when its data
/// does not have the shape that Firebase promises.
DeviceUpdates deviceUpdates(SseEvent event) {
  final body = pythonJsonDecode(event.data);
  if (body is! Map<String, Object?> || body['path'] is! String) {
    final start = event.data.length > 120
        ? event.data.substring(0, 120)
        : event.data;
    throw FormatException(
      '${event.name} event without a path: ${pythonReprOfAny(start)}',
    );
  }
  final base = _segments(body['path']! as String);
  final data = body['data'];
  if (event.name == 'put') {
    return (isFull: base.isEmpty, updates: _textsUnder(base, data));
  }
  if (data is! Map<String, Object?>) {
    throw const FormatException('the data of a patch is not an object');
  }
  return (
    isFull: false,
    updates: {
      for (final MapEntry(:key, :value) in data.entries)
        ..._textsUnder([...base, ..._segments(key)], value),
    },
  );
}

/// `/a/b~2Ec` as `[a, b.c]`.
List<String> _segments(String path) => [
  for (final part in path.split('/'))
    if (part.isNotEmpty) decodeKey(part),
];

Map<String, String?> _textsUnder(List<String> segments, Object? data) {
  switch (segments) {
    case []:
      if (data == null) return {};
      if (data is! Map<String, Object?>) {
        throw const FormatException('the devices are not an object');
      }
      return {
        for (final MapEntry(:key, :value) in data.entries)
          decodeKey(key): _logIn(value),
      };
    case [final device]:
      return {device: _logIn(data)};
    case [final device, logLeaf]:
      return {device: data is String ? data : null};
    // Something of a device that is not its log.
    default:
      return {};
  }
}

String? _logIn(Object? device) {
  if (device is! Map<String, Object?>) return null;
  for (final MapEntry(:key, :value) in device.entries) {
    if (decodeKey(key) == logLeaf && value is String) return value;
  }
  return null;
}
