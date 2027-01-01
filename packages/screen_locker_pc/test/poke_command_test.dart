import 'dart:io';

import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_command.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/server/poke_server.dart';
import 'package:test/test.dart';

import 'fake_pc.dart';
import 'twin_homes.dart';

void main() {
  late TwinHomes homes;
  late File key;

  setUp(() {
    homes = TwinHomes();
    key = File('${homes.ours.home}/.config/workout_poke/key')
      ..createSync(recursive: true)
      ..writeAsStringSync('${'0f' * 32}\n');
    Process.runSync('chmod', ['600', key.path]);
  });

  Future<PokeServer?> start(
    List<String> more, {
    Future<void> Function(Gate)? stream,
  }) async {
    final server = await startPoke(
      ['--bind', '127.0.0.1', '--port', '0', ...more],
      credit: PokeCredit(
        FakePc(homes).credit,
        manual: (_, {required onIngested}) async => [],
        takeDue: () async {},
      ),
      startStream: stream ?? (_) async {},
    );
    if (server != null) addTearDown(server.close);
    return server;
  }

  test('a good key starts the server and the stream', () async {
    var streams = 0;
    expect(await start([], stream: (_) async => streams++), isNotNull);
    expect(streams, 1);
    expect(homes.warnings, isEmpty);
  });

  test('--no-stream starts the server only', () async {
    Future<void> stream(Gate _) async => fail('a stream');
    expect(await start(['--no-stream'], stream: stream), isNotNull);
    expect(homes.warnings.single, contains('15-minute sync'));
  });

  test('a stream that fails leaves the server on', () async {
    Future<void> stream(Gate _) async => throw StateError('no session');
    expect(await start([], stream: stream), isNotNull);
    expect(homes.warnings.single, contains('no session'));
  });

  test('a key that others can read is refused', () async {
    Process.runSync('chmod', ['640', key.path]);
    expect(await start([]), isNull);
    expect(homes.warnings.single, contains('has mode 640; it must be 600'));
  });

  test('no key, a bad key, a bad flag and a taken port are refused', () async {
    final first = (await start([]))!;
    expect(await start(['--port', '${first.port}']), isNull);
    expect(await start(['--port', 'x']), isNull);
    expect(await start(['--what']), isNull);
    key.writeAsStringSync('short');
    expect(await start([]), isNull);
    expect(homes.warnings.last, contains('64 hex characters'));
    key.deleteSync();
    expect(await start([]), isNull);
    expect(homes.warnings, hasLength(5));
  });
}
