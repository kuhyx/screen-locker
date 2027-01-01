import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/stream/device_logs.dart';
import 'package:screen_locker_pc/src/stream/session_stream.dart';
import 'package:test/test.dart';

import 'stream_events.dart';
import 'twin_homes.dart';

/// One connection over a made-up answer. Only the payment is made up too: it
/// takes each record whose id is even, and breaks on each third batch.
const _python = '''
import logging, types
import screen_locker._poke_credit as poke
import screen_locker._session_stream as stream
from screen_locker._stream_auth import StreamAuth
seen, batches = [], []
class Keep(logging.Handler):
    def emit(self, record):
        seen.append([record.levelname == 'INFO', record.getMessage()])
logging.getLogger('screen_locker').addHandler(Keep())
logging.getLogger('screen_locker').setLevel(logging.INFO)
def pay(what):
    def run(records):
        ids = [rid for rid, _ in records]
        batches.append([what, ids])
        if len(batches) % 3 == 0:
            raise RuntimeError('made up')
        new = tuple(i for i in ids if int(i[1:]) % 2 == 0)
        return poke.BatchOutcome(ingested=new, credited=len(new) // 2)
    return run
poke.credit_sessions = pay('session')
poke.credit_manual_workouts = pay('manual')
step = json.loads((_home / 'step.json').read_text())
class Raw:
    chunks = [c.encode() for c in step['chunks']]
    def read1(self, _):
        return self.chunks.pop(0) if self.chunks else b''
class Response:
    status_code, raw = step['status'], Raw()
    ok = status_code < 400
    text = ''.join(step['chunks'])
    def __enter__(self): return self
    def __exit__(self, *_): pass
stream.stream_auth = lambda path: StreamAuth('x', 't',
    _d.datetime.fromtimestamp(_now + step['left'], _d.UTC))
import threading
mine = stream.SessionStream(threading.Lock())
mine._http = types.SimpleNamespace(get=lambda *a, **k: Response())
planned = mine._run_one()
out([planned, seen, batches])
''';

/// What the two may say in their own words: times, and why JSON is no JSON.
String _plain(String line) => line
    .replaceAll(RegExp(r'\(\d+ ms\)'), '(ms)')
    .replaceAll(RegExp(r'undecodable \(.*\); ', dotAll: true), 'undecodable; ')
    .replaceAll(RegExp('failed; the next.*', dotAll: true), 'failed')
    .replaceAll(RegExp('Crediting .* failed'), 'Crediting failed')
    .replaceAllMapped(
      RegExp(r'^Corrupt .*?(screen-locker-sync\S+?json).*', dotAll: true),
      (match) => 'Corrupt ${match[1]}',
    );

/// Each says in its own way that a record was deleted.
bool _isOfDeletion(String line) =>
    line.startsWith('Synced record ') || line.contains(' is tombstoned ');

void main() {
  final told = <String>{};

  /// Runs both over the same answer, and compares all that they do and say.
  Future<void> compare(
    List<String> chunks, {
    int status = 200,
    int left = 3600,
  }) async {
    final homes = TwinHomes()
      ..seed('step.json', {'chunks': chunks, 'status': status, 'left': left})
      ..seed('.local/share/screen_locker/.device_id', ownDevice);
    final [planned, seen as List<Object?>, batches] =
        homes.python(_python)! as List<Object?>;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final response = request.response
        ..statusCode = status
        ..bufferOutput = false;
      for (final chunk in chunks) {
        response.add(utf8.encode(chunk));
        await response.flush();
      }
      await response.close();
    });
    final ours = <Object?>[];
    Future<({List<String> ingested, int credited})> pay(
      String what,
      List<String> ids,
    ) async {
      ours.add([what, ids]);
      if (ours.length % 3 == 0) throw StateError('made up');
      final fresh = [
        for (final id in ids)
          if (int.parse(id.substring(1)).isEven) id,
      ];
      return (ingested: fresh, credited: fresh.length ~/ 2);
    }

    var connections = 0;
    final waits = <Duration>[];
    late final SessionStream stream;
    stream = SessionStream(
      DeviceLogs(
        homes.ours,
        ownIds: {ownDevice, 'pc'},
        gate: Gate(),
        sessions: (records) => pay('session', [for (final r in records) r.$1]),
        manuals: (records) => pay('manual', [for (final r in records) r.$1]),
      ),
      auth: () async {
        connections++;
        return (
          url: Uri.parse('http://127.0.0.1:${server.port}/x.json?auth=secret'),
          renewAt: homes.ours.clock().add(Duration(seconds: left)),
        );
      },
      wait: (pause) async {
        waits.add(pause);
        stream.stop();
      },
    );
    await stream.run();
    expect(connections, 1);
    expect(waits, hasLength(1));
    expect(
      homes.warnings.removeLast(),
      startsWith('Reconnecting the session stream in '),
    );
    final [...warned] = homes.warnings;
    List<String> said({required bool asReport}) => [
      for (final line in seen.cast<List<Object?>>())
        if (line case [final isReport, final String text]
            when isReport == asReport && !_isOfDeletion(text))
          _plain(text),
    ];
    expect(warned.map(_plain), said(asReport: false));
    expect(
      homes.told.whereNot(_isOfDeletion).map(_plain),
      said(asReport: true),
    );
    expect(ours, batches);
    expect([...warned, ...homes.told].join(), isNot(contains('secret')));
    expect(
      warned.any((line) => line.startsWith('Firebase session stream')),
      !(planned! as bool),
    );
    told.addAll([...warned, ...homes.told]);
  }

  for (var seed = 0; seed < 25; seed++) {
    test('the same for a made-up stream, $seed', () async {
      final random = Random(seed);
      final text = [for (var i = 0; i < 14; i++) randomEvent(random)].join();
      // Cut anywhere, also within a line.
      final cuts = {
        0,
        text.length,
        for (var i = 0; i < 9; i++) random.nextInt(text.length),
      }.toList()..sort();
      await compare([
        for (var i = 1; i < cuts.length; i++)
          text.substring(cuts[i - 1], cuts[i]),
      ]);
    });
  }

  const alive = 'event: keep-alive\ndata: null\n\n';

  test('the same when the token is about to end', () async {
    await compare([alive, alive], left: 0);
  });

  test('the same when Firebase revokes the token or cancels', () async {
    await compare([
      alive,
      'event: auth_revoked\r\ndata: credential is no longer valid\r\n\r\n',
    ]);
    await compare([
      for (var i = 0; i < 5; i++) alive,
      'event: cancel\ndata: null\n\n',
    ]);
  });

  test('the same when Firebase refuses', () async {
    for (final status in [401, 403, 404, 500]) {
      await compare(['{"error": "no"}'], status: status);
    }
  });

  test('the made-up streams had every kind of event', () {
    for (final part in [
      'snapshot',
      'byte-identical rewrite',
      "only this PC's own log",
      'already handed to the ingest',
      'newly logged',
      'Crediting',
      'undecodable',
      'ignored event',
      'Corrupt sync data',
      'was deleted',
      'closed the stream after',
    ]) {
      expect(told, contains(contains(part)), reason: part);
    }
  });
}
