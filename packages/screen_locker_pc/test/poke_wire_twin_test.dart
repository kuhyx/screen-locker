import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:screen_locker_pc/src/server/poke_wire.dart';
import 'package:test/test.dart';

import 'python_twin.dart';

const _now = 1798800000000;

const _check = '''
import base64, pathlib
from screen_locker._poke_wire import NonceCache, check_request, Rejection
asks = json.loads(pathlib.Path(os.environ['HOME'], 'asks.json').read_text())
key, nonces, out = bytes.fromhex(asks['key']), NonceCache(), []
for body, signature, now in asks['asks']:
    got = check_request(key, base64.b64decode(body), signature, nonces, now)
    if isinstance(got, Rejection):
        out.append([int(got.status), got.reason, len(nonces)])
    else:
        out.append([200, [got.sent_at_ms, got.nonce, got.sandbox,
                          got.record_id, got.payload], len(nonces)])
print(json.dumps(out))
''';

final Map<String, Object?> _fixture = jsonDecode(
  File('${repoRoot.path}/contracts/workout_poke_v1.json').readAsStringSync(),
) as Map<String, Object?>;

/// A body that is right, or wrong in one or two places.
List<int> _body(Random random, int place) {
  if (random.nextInt(25) == 0) return [0xff, 0xfe, 0x7b];
  if (random.nextInt(25) == 0) return [0xef, 0xbb, 0xbf, 0x7b, 0x7d];
  if (random.nextInt(25) == 0) {
    return utf8.encode(['{"v":1', '[1,2]', '', 'null', '"x"'][place % 5]);
  }
  final doc = <String, Object?>{
    'v': 1,
    'sent_at_ms': _now + random.nextInt(250000) - 125000,
    'nonce': 'n${random.nextInt(place + 2)}',
    'sandbox': random.nextBool(),
    'record_id': 'ćma-$place',
    'payload': {'date': '2027-01-01', 'duration_seconds': 7020.5},
  };
  const odd = <Object?>[
    null, '', 'x', 0, 1, 2, 1.0, 1.5, true, false, <Object?>[], //
    ["it's", null, true], <String, Object?>{}, {'a': 'b'}, "o'k",
  ];
  for (var i = random.nextInt(3); i > 0; i--) {
    final field = doc.keys.elementAt(random.nextInt(doc.length));
    random.nextInt(4) == 0
        ? doc.remove(field)
        : doc[field] = odd[random.nextInt(odd.length)];
    if (doc.isEmpty) break;
  }
  return utf8.encode(jsonEncode(doc));
}

void main() {
  final keyHex = _fixture['key_hex']! as String;
  final key = parsePokeKey('$keyHex\n');
  final body = utf8.encode(_fixture['body_utf8']! as String);

  test('the shared fixture passes, and only once', () {
    final nonces = NonceCache();
    PokeVerdict check() => checkPoke(
      key: key,
      body: body,
      signature: _fixture['signature_hex']! as String,
      nonces: nonces,
      nowMs: 1791558449000,
    );
    final first = check();
    expect(first, isA<PokeRequest>());
    expect((first as PokeRequest).payload['note'], 'zażółć gęślą jaźń');
    expect((check() as PokeRejection).status, HttpStatus.conflict);
  });

  test('a bad key says what is wrong', () {
    expect(() => parsePokeKey('abc'), throwsFormatException);
    expect(() => parsePokeKey('z' * 64), throwsFormatException);
  });

  test('1500 requests get the same answer from both sides', () {
    final random = Random(8774);
    final asks = <(List<int>, String?, int)>[
      for (var place = 0; place < 1500; place++)
        () {
          final body = _body(random, place);
          final right = Hmac(sha256, key).convert(body).toString();
          final signature = switch (random.nextInt(20)) {
            0 => null,
            1 => '',
            2 => 'é$right',
            3 => right.replaceRange(5, 6, 'x'),
            4 => ' ${right.toUpperCase()} ',
            _ => right,
          };
          return (body, signature, _now + place * 100);
        }(),
    ];
    final home = Directory.systemTemp.createTempSync('poke_wire');
    addTearDown(() => home.deleteSync(recursive: true));
    File('${home.path}/asks.json').writeAsStringSync(
      jsonEncode({
        'key': keyHex,
        'asks': [
          for (final (body, signature, now) in asks)
            [base64Encode(body), signature, now],
        ],
      }),
    );
    final theirs =
        runPython(home.path, _check, now: _now / 1000)! as List<Object?>;

    final nonces = NonceCache();
    final statuses = <int>{};
    for (final (at, (body, signature, now)) in asks.indexed) {
      final got = checkPoke(
        key: key,
        body: body,
        signature: signature,
        nonces: nonces,
        nowMs: now,
      );
      final ours = switch (got) {
        PokeRejection(:final status, :final reason) => [
          status,
          reason,
          nonces.length,
        ],
        PokeRequest() => [
          200,
          [got.sentAtMs, got.nonce, got.sandbox, got.recordId, got.payload],
          nonces.length,
        ],
      };
      statuses.add(ours.first as int);
      final their = theirs[at]! as List<Object?>;
      const unread = 'body is not UTF-8 JSON (';
      if ('${their[1]}'.startsWith(unread)) {
        // The two readers name the fault in words of their own.
        expect('${ours[1]}', startsWith(unread));
        ours[1] = their[1]!;
      }
      expect(
        ours,
        their,
        reason: 'request $at: ${utf8.decode(body, allowMalformed: true)}',
      );
    }
    expect(statuses, {200, 400, 401, 409});
  });
}
