/// Made-up events of Firebase, for the tests of the stream.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';

/// The name of this PC in these events.
const ownDevice = 'pc-of-the-tests';

const List<String> _devices = [ownDevice, 'pc', 'phone.one', 'tablet'];

/// The log of a device, with up to four records.
String randomLog(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  final log = <String, Object?>{};
  for (var left = random.nextInt(4); left >= 0; left--) {
    final id = 's${random.nextInt(4)}';
    final stamp = Hlc(
      wallTimeMs: random.nextInt(3) + 1,
      counter: 0,
      nodeId: pick(['a', 'b']),
    );
    final isDeleted = random.nextInt(6) == 0;
    log[id] = Record(
      id: id,
      fields: {
        'payload': (
          pick<Object?>([
            {
              'exercises': ['squat'],
              'date': '2027-01-01',
            },
            {'kind': 'manual', 'sport': 'table tennis'},
            {'kind': 'runnerup', 'source': 'x'},
          ]),
          stamp,
        ),
      },
      deleted: isDeleted,
      deletedHlc: isDeleted ? stamp : null,
    ).toJson();
  }
  return random.nextInt(12) == 0 ? '{broken' : jsonEncode(log);
}

/// One event as its bytes come in.
String randomEvent(Random random) {
  T pick<T>(List<T> from) => from[random.nextInt(from.length)];
  String key(String device) => encodeKey(device);
  final device = pick(_devices);
  Object? leaf() => {encodeKey('log.json'): randomLog(random)};
  final path = '/${key(device)}';
  final (name, data) = pick<(String, Object?) Function()>([
    () => (
      'put',
      {
        'path': '/',
        'data': {
          for (final device in _devices)
            if (random.nextBool()) key(device): leaf(),
        },
      },
    ),
    () => (
      'put',
      {
        'path': '/',
        'data': pick<Object?>([null, [], 'x']),
      },
    ),
    for (var i = 0; i < 4; i++)
      () => ('put', {'path': '$path/log~2Ejson', 'data': randomLog(random)}),
    () => (
      'put',
      {
        'path': '$path/log~2Ejson',
        'data': pick([null, 5]),
      },
    ),
    () => (
      'put',
      {
        'path': path,
        'data': pick([leaf(), null, 'x']),
      },
    ),
    () => ('put', {'path': '$path/other', 'data': 'x'}),
    () => (
      'patch',
      {
        'path': '/',
        'data': {
          '${key(device)}/log~2Ejson': randomLog(random),
          key(pick(_devices)): pick([leaf(), null]),
        },
      },
    ),
    () => (
      'patch',
      {
        'path': path,
        'data': pick([leaf(), 7]),
      },
    ),
    () => (
      'put',
      pick<Object?>([
        null,
        [],
        {'path': 3},
      ]),
    ),
    () => ('keep-alive', null),
    () => ('surprise', 1),
  ])();
  return 'event: $name\ndata: ${jsonEncode(data)}\n\n';
}
