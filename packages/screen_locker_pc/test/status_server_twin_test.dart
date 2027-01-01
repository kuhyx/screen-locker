import 'dart:convert';
import 'dart:io';

import 'package:screen_locker_pc/src/server/status_server.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

/// Sends each request as raw text, so nothing tidies the path first.
const _python = r'''
import socket, threading
import screen_locker._web_server as web
web.WEB_DIST = (_home / 'page').resolve()
web.build_status_payload = lambda: {'summary_line': 'zażółć', 'n': 1.0}
def broken():
    raise ValueError('made up')
web.build_health_payload = broken
server = web.create_server(port=0)
threading.Thread(target=server.serve_forever, daemon=True).start()
answers = []
for line in json.loads((_home / 'asks.json').read_text()):
    with socket.create_connection(server.server_address) as link:
        link.sendall(f'{line} HTTP/1.0\r\n\r\n'.encode())
        answer = b''
        while part := link.recv(65536):
            answer += part
    answers.append(answer.decode())
out(answers)
''';

const _asks = [
  'GET /api/status',
  'GET /api/status?x=1',
  'GET /api/health',
  'GET /api/decisions',
  'GET /api/decisions?limit=2',
  'GET /api/decisions?limit=0',
  'GET /api/decisions?limit=-4',
  'GET /api/decisions?limit=many',
  'GET /api/decisions?limit=',
  'GET /version',
  'GET /',
  'GET /index.html',
  'GET /some/route',
  'GET /main.js',
  'GET /deep/icon.svg',
  'GET /deep/pic.png',
  'GET /deep',
  'GET /../secret.txt',
  'GET /%2e%2e/secret.txt',
  'GET /link.txt',
  'POST /api/status',
];

/// The status, the type and the body: the rest is of the server itself.
List<String> _partsOf(String answer) {
  final end = answer.indexOf('\r\n\r\n');
  final head = answer.substring(0, end).split('\r\n');
  final type = head.firstWhere(
    (line) => line.toLowerCase().startsWith('content-type:'),
  );
  return [
    head.first.split(' ')[1],
    type.substring('content-type:'.length).trim(),
    answer.substring(end + 4),
  ];
}

void main() {
  Future<List<List<String>>> askOurs(TwinHomes homes) async {
    final server = await StatusServer.start(
      homes.ours,
      page: Directory('${homes.ours.home}/page'),
      status: () => {'summary_line': 'zażółć', 'n': 1.0},
      health: () => throw const FormatException('made up'),
      port: 0,
    );
    addTearDown(server.close);
    final answers = <List<String>>[];
    for (final ask in _asks) {
      final link = await Socket.connect('127.0.0.1', server.port);
      link.write('$ask HTTP/1.0\r\n\r\n');
      answers.add(_partsOf(await utf8.decodeStream(link)));
      link.destroy();
    }
    return answers;
  }

  void seedDecisions(TwinHomes homes) => homes.seed(
    '.local/share/screen_locker/decisions.jsonl',
    [
      for (var hour = 1; hour < 6; hour++)
        '{"timestamp": "2027-01-01T0$hour:00:00+00:00", "action": "a$hour"}\n',
    ].join(),
  );

  test('the same answers with and without a built page', () async {
    for (final isBuilt in [true, false]) {
      final homes = TwinHomes()..seed('asks.json', _asks);
      seedDecisions(homes);
      homes.seed('secret.txt', 'secret');
      if (isBuilt) {
        homes
          ..seed('page/index.html', '<p>żółw</p>')
          ..seed('page/version.txt', 'abc1234\n')
          ..seed('page/main.js', 'run()')
          ..seed('page/deep/icon.svg', '<svg/>')
          ..seed('page/deep/pic.png', 'PNG');
        for (final home in [homes.ours.home, homes.theirs]) {
          Link('$home/page/link.txt').createSync('$home/secret.txt');
        }
      }
      final theirs = (homes.python(_python)! as List<Object?>).cast<String>();
      final ours = await askOurs(homes);
      for (final (place, ask) in _asks.indexed) {
        final [status, type, body] = ours[place];
        final expected = _partsOf(theirs[place]);
        expect(status, expected[0], reason: ask);
        // Python tells its own words when it fails, with another command for
        // the build, and a whole page for a POST.
        if (status == '200') {
          expect([type, body], expected.sublist(1), reason: ask);
        }
        expect(body, isNot('secret'), reason: ask);
      }
      expect(ours.last.first, '501');
      expect(homes.warnings, contains(contains("?limit='many'")));
      expect(homes.warnings, contains(contains('made up')));
    }
  });
}
