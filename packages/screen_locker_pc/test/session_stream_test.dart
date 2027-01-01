import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/stream/device_logs.dart';
import 'package:screen_locker_pc/src/stream/session_stream.dart';
import 'package:screen_locker_pc/src/stream/start_stream.dart';
import 'package:screen_locker_pc/src/stream/stream_auth.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

const _empty = 'event: put\ndata: {"path": "/", "data": null}\n\n';
const _alive = 'event: keep-alive\ndata: null\n\n';

class _HighestRandom implements Random {
  @override
  double nextDouble() => 1;
  @override
  bool nextBool() => true;
  @override
  int nextInt(int max) => max - 1;
}

void main() {
  late TwinHomes homes;
  setUp(() => homes = TwinHomes());

  DeviceLogs logs() => DeviceLogs(
    homes.ours,
    ownIds: {'pc'},
    gate: Gate(),
    sessions: (_) async => (ingested: <String>[], credited: 0),
    manuals: (_) async => (ingested: <String>[], credited: 0),
  );

  /// A server that says [text] and then nothing more, without closing.
  Future<HttpServer> serve(
    String text, {
    void Function(HttpRequest request)? onRequest,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      onRequest?.call(request);
      request.response
        ..bufferOutput = false
        ..write(text);
      await request.response.flush();
    });
    return server;
  }

  Uri urlOf(HttpServer server) =>
      Uri.parse('http://127.0.0.1:${server.port}/x.json?auth=secret');

  /// The pauses after connections that each live as long as [lives] says.
  /// Each has the logs, and ends on purpose when [isPlanned].
  Future<List<int>> pausesFor(
    List<Duration> lives, {
    required bool isPlanned,
  }) async {
    final server = await serve('$_empty${isPlanned ? _alive : ''}');
    var place = 0;
    var now = Duration.zero;
    final pauses = <int>[];
    late final SessionStream stream;
    stream = SessionStream(
      logs(),
      auth: () async {
        now += lives[place++];
        if (place == lives.length) stream.stop();
        if (!isPlanned) throw const StreamException('no token');
        return (url: urlOf(server), renewAt: homes.ours.clock());
      },
      uptime: () => now,
      wait: (pause) async => pauses.add(pause.inSeconds),
      random: _HighestRandom(),
    );
    await stream.run();
    expect(place, lives.length);
    return pauses;
  }

  const short = Duration(minutes: 4);
  const long = Duration(minutes: 50);

  test('waits longer after each failure, up to a minute', () async {
    expect(await pausesFor(List.filled(9, short), isPlanned: false), [
      1,
      2,
      4,
      8,
      16,
      32,
      60,
      60,
      60,
    ]);
  });

  test('a planned end waits only after a short life', () async {
    expect(await pausesFor([short, short, long, short], isPlanned: true), [
      1,
      2,
      1,
    ]);
  });

  test('a silent link is dead, and the token is in no message', () async {
    final asked = <String?>[];
    final server = await serve(
      _alive,
      onRequest: (request) {
        asked
          ..add(request.headers.value('accept'))
          ..add(request.uri.queryParameters['auth']);
      },
    );
    final url = urlOf(server);
    late final SessionStream stream;
    stream = SessionStream(
      logs(),
      auth: () async => (url: url, renewAt: homes.ours.clock().add(long)),
      silence: const Duration(seconds: 1),
      wait: (_) async => stream.stop(),
    );
    await stream.run();
    await server.close(force: true);
    expect(asked, ['text/event-stream', 'secret']);
    expect(
      homes.warnings.first,
      contains('stream broke after ${_alive.length} bytes: silent for 1 s'),
    );

    homes.warnings.clear();
    late final SessionStream refused;
    refused = SessionStream(
      logs(),
      auth: () async => (url: url, renewAt: homes.ours.clock()),
      wait: (_) async => refused.stop(),
    );
    await refused.run();
    expect(
      homes.warnings.first,
      contains('network error opening the stream: '),
    );
    expect(homes.warnings.join(), isNot(contains('secret')));
  });

  test('a fault in the token step does not end the stream', () async {
    late final SessionStream stream;
    stream = SessionStream(
      logs(),
      auth: () async => throw StateError('made up'),
      wait: (_) async => stream.stop(),
    );
    await stream.run();
    expect(homes.warnings.first, contains('crashed'));
  });

  test('starts with the files of this PC', () async {
    homes.seed('.local/share/screen_locker/.device_id', 'mine');
    final stream = await startSessionStream(
      PokeCredit(
        FakePc(homes).credit,
        manual: (_, {required onIngested}) async => [],
        takeDue: () async {},
      ),
      Gate(),
      recover: () async => 'nobody has one',
    );
    expect(stream.logs.ownIds, {'mine', 'pc'});
    stream.stop();
    while (homes.warnings.length < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(homes.warnings.first, contains('Firebase config unusable'));
  });

  group('the token', () {
    final config = {
      'apiKey': 'key',
      'databaseUrl': 'https://db.example//',
      'projectId': 'p',
      'uid': 'u',
      'email': 'e',
    };
    const session = '.config/screen_locker/firebase_auth.json';

    Map<String, Object?> sessionUntil(Duration left) => FirebaseCredentials(
      idToken: 'old',
      refreshToken: 'again',
      expiresAt: homes.ours.clock().toUtc().add(left),
    ).toJson();

    Future<StreamAuth> ask({
      Future<String?> Function()? recover,
      int status = 200,
    }) => StreamSession(
      homes.ours.home,
      recover: recover ?? () async => 'nobody has one',
      clock: homes.ours.clock,
      client: () => MockClient(
        (_) async => http.Response(
          status == 200
              ? jsonEncode({
                  'id_token': 'new',
                  'refresh_token': 'next',
                  'expires_in': '3600',
                })
              : '{"error": {"message": "TOKEN_EXPIRED"}}',
          status,
        ),
      ),
    ).authFor(devicesPath);

    Matcher failsWith(String reason) => throwsA(
      isA<StreamException>().having((e) => e.reason, 'reason', reason),
    );

    test('comes from the kept session while it is good', () async {
      homes
        ..seed('.config/crdt-sync/firebase.json', config)
        ..seed(session, sessionUntil(const Duration(minutes: 30)));
      final (:url, :renewAt) = await ask();
      expect(
        '$url',
        'https://db.example/screen-locker-sync/devices.json?auth=old',
      );
      expect(
        renewAt.difference(homes.ours.clock()),
        const Duration(minutes: 26),
      );
    });

    test('is new when the old one is about to end', () async {
      homes
        ..seed('.config/crdt-sync/firebase.json', config)
        ..seed(session, sessionUntil(const Duration(minutes: 4)));
      final (:url, :renewAt) = await ask();
      expect(url.queryParameters['auth'], 'new');
      expect(
        renewAt.difference(homes.ours.clock()),
        const Duration(minutes: 56),
      );
      final kept = await FileCredentialStore(
        File('${homes.ours.home}/$session'),
      ).load();
      expect(kept!.refreshToken, 'next');
    });

    test('comes from a session that was got back', () async {
      homes.seed('.config/crdt-sync/firebase.json', config);
      await expectLater(
        ask(),
        failsWith(
          'no cached Firebase session and recovery failed: nobody has one',
        ),
      );
      final (:url, renewAt: _) = await ask(
        recover: () async {
          homes.seed(session, sessionUntil(const Duration(hours: 1)));
          return null;
        },
      );
      expect(url.queryParameters['auth'], 'old');
    });

    test('says why there is none', () async {
      await expectLater(
        ask(),
        throwsA(
          isA<StreamException>().having(
            (e) => e.reason,
            'reason',
            startsWith('Firebase config unusable: '),
          ),
        ),
      );
      homes
        ..seed('.config/crdt-sync/firebase.json', config)
        ..seed(session, sessionUntil(Duration.zero));
      await expectLater(
        ask(status: 400),
        throwsA(
          isA<StreamException>().having(
            (e) => e.reason,
            'reason',
            startsWith('could not get an ID token: '),
          ),
        ),
      );
    });
  });
}
