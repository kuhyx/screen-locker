import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/server/poke_server.dart';
import 'package:screen_locker_pc/src/server/poke_wire.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

final String _keyHex = 'ab' * 32;

const _serve =
    '''
$fakePcPython
import base64, socket, threading
_t.time_ns = lambda: int(_now * 1e9)
from screen_locker import _poke_credit as poke
_real = poke._headless_locker
def _ours(cls):
    locker = _real(cls)
    locker.log_file = LOG
    return locker
poke._headless_locker = _ours
from screen_locker._poke_server import PokeServer
asks = json.loads((_home / 'asks.json').read_text())
server = PokeServer(('127.0.0.1', 0), bytes.fromhex(asks['key']))
threading.Thread(target=server.serve_forever, daemon=True).start()
seen = []
for ask in asks['asks']:
    with socket.create_connection(server.server_address, 10) as link:
        link.sendall(base64.b64decode(ask))
        link.shutdown(socket.SHUT_WR)
        got = b''
        while part := link.recv(65536):
            got += part
    head, _, body = got.partition(b'\\r\\n\\r\\n')
    body = json.loads(body)
    assert isinstance(body.pop('pc_ms'), int)
    seen.append([int(head.split()[1]), body])
out(seen)
''';

List<int> _raw(
  String body, {
  String method = 'POST',
  String path = pokePath,
  String? length,
  bool isSigned = true,
}) {
  final bytes = utf8.encode(body);
  final key = parsePokeKey(_keyHex);
  final mac = isSigned ? Hmac(sha256, key).convert(bytes).toString() : 'no';
  return [
    ...utf8.encode(
      '$method $path HTTP/1.1\r\nHost: pc\r\nX-Poke-Signature: $mac\r\n'
      '${length == '' ? '' : 'Content-Length: ${length ?? bytes.length}\r\n'}'
      '\r\n',
    ),
    ...bytes,
  ];
}

Future<List<Object?>> _ask(int port, List<int> raw) async {
  final link = await Socket.connect(InternetAddress.loopbackIPv4, port);
  link.add(raw);
  await link.flush();
  final text = await utf8.decodeStream(link);
  link.destroy();
  final cut = text.indexOf('\r\n\r\n');
  final body = jsonDecode(text.substring(cut + 4)) as Map<String, Object?>;
  expect(body.remove('pc_ms'), isA<int>());
  return [int.parse(text.split(' ')[1]), body];
}

/// The two readers name a fault in the JSON in words of their own.
Object? _plain(Object? answers) => jsonDecode(
  jsonEncode(answers).replaceAll(RegExp(r'UTF-8 JSON \([^"]*'), 'UTF-8 JSON'),
);

void main() {
  late TwinHomes homes;
  late PokeServer server;
  late int nonce;

  String poke({Object? sandbox = true, Map<String, Object?>? payload}) =>
      jsonEncode({
        'v': 1,
        'sent_at_ms': (kTwinNow * 1000).round(),
        'nonce': 'n${nonce++}',
        'sandbox': sandbox,
        'record_id': 'ćma',
        'payload': payload ?? {'note': 'zażółć'},
      });

  Future<void> start({Future<void> Function()? takeDue}) async {
    nonce = 0;
    homes = TwinHomes()
      ..seed(shutdownConf, '''
MON_WED_MINUTES=1260
THU_SUN_MINUTES=1260
MORNING_END_MINUTES=300
''')
      ..seed('.local/share/screen_locker/.device_id', 'pc-of-the-tests');
    server = await PokeServer.start(
      InternetAddress.loopbackIPv4,
      0,
      key: parsePokeKey(_keyHex),
      credit: PokeCredit(
        FakePc(homes).credit,
        manual: (_, {required onIngested}) async => [],
        takeDue: takeDue ?? () async {},
      ),
      gate: Gate(),
      patience: const Duration(milliseconds: 300),
    );
    addTearDown(server.close);
  }

  test('each request gets the same answer as from Python', () async {
    await start();
    final workout = {
      'date': '${homes.ours.today()}',
      'exercises': ['squat'],
      'duration_seconds': 4200,
    };
    final twice = _raw(poke());
    final asks = [
      twice,
      twice,
      _raw(poke(), isSigned: false),
      _raw(poke(), method: 'GET'),
      _raw(poke(), path: "/v1/it's"),
      _raw(poke(), path: '$pokePath?a=1'),
      _raw('', length: ''),
      _raw('', length: '65537'),
      _raw(' ' * 65536),
      _raw(poke(sandbox: 'yes')),
      _raw(poke(sandbox: false, payload: workout)),
      _raw(poke(sandbox: false, payload: workout)),
      _raw(poke(sandbox: false, payload: {...workout, 'exercises': null})),
    ];
    homes.seed('asks.json', {
      'key': _keyHex,
      'asks': [for (final ask in asks) base64Encode(ask)],
    });
    final ours = [for (final ask in asks) await _ask(server.port, ask)];
    expect(_plain(ours), _plain(homes.python(_serve)));
    expect(
      [for (final answer in ours) answer.first],
      [200, 409, 401, 405, 404, 404, 411, 413, 400, 400, 200, 200, 200],
    );
    expect(homes.warnings, contains(contains('rejected (413)')));
    homes.expectSame('code/log.json');
  });

  test('an error inside gets an answer, and the next request works', () async {
    await start(takeDue: () async => throw StateError('broken ledger'));
    final [status, reply as Map<String, Object?>] = await _ask(
      server.port,
      _raw(poke(sandbox: false)),
    );
    expect([status, reply['ok'], reply['shutdown']], [500, false, null]);
    expect(homes.warnings, contains(contains('broken ledger')));
    expect((await _ask(server.port, _raw(poke()))).first, 200);
  });

  test('a body that stops too soon is not a workout', () async {
    await start();
    final link = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    link.add(_raw('{', length: '50'));
    await link.close();
    await link.drain<void>();
    await server.close();
    expect(homes.warnings, contains(contains('body ended after')));
  });

  test('a phone that falls silent is given up', () async {
    await start();
    final link = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    link.add(_raw('{', length: '50'));
    expect(await link.isEmpty, isTrue);
    link.destroy();
    expect(homes.warnings, contains(contains('TimeoutException')));
  });
}
