import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workout_app/models/run_record.dart';
import 'package:workout_app/services/run_checkpoint.dart';
import 'package:workout_app/services/run_checkpoint_store.dart';
import 'package:workout_app/services/run_live_copy.dart';
import 'package:workout_app/services/run_phase.dart';
import 'package:workout_app/services/run_uploader.dart';
import 'package:workout_app/services/tcx_codec.dart';

import '../run_test_fixtures.dart';
import 'run_uploader_support.dart';

final _track = sampleTrack();

RunCheckpoint _checkpoint({int? points}) => RunCheckpoint(
  startedAt: _track.startedAt,
  savedAt: _track.startedAt,
  phase: RunPhase.recording,
  points: _track.points.take(points ?? _track.points.length).toList(),
  movingSeconds: _track.totalSeconds,
  distanceM: _track.distanceM,
  km: 0,
  segmentBreak: false,
  jumps: 0,
);

void main() {
  useUploaderStorage();

  late List<http.Request> seen;
  late DateTime now;
  late MemoryRunCheckpointStore inner;

  setUp(() {
    seen = [];
    now = DateTime.utc(2026, 12, 22, 20);
    inner = MemoryRunCheckpointStore();
  });

  LiveCopyCheckpointStore store({int code = 201, FixedStore? login}) =>
      LiveCopyCheckpointStore(
        inner,
        credentials: login ?? FixedStore(testLogin),
        client: MockClient((r) async {
          seen.add(r);
          return http.Response('', code);
        }),
        clock: () => now,
      );

  Future<void> save(LiveCopyCheckpointStore s, [RunCheckpoint? c]) async {
    await s.save(c ?? _checkpoint());
    await pumpEventQueue();
  }

  test('the run so far goes to the live folder, at most every 5 min', () async {
    final s = store();
    await save(s);
    now = now.add(const Duration(minutes: 4, seconds: 59));
    await save(s);
    expect(seen, hasLength(1));
    now = now.add(const Duration(seconds: 1));
    await save(s);
    expect(seen, hasLength(2));

    expect(seen.first.method, 'PUT');
    expect(
      seen.first.url.path,
      '/RunnerUp/live/${tcxFilename(trackOfCheckpoint(_checkpoint())!)}',
    );
    expect(seen.first.headers['Authorization'], testLogin.authorization);
    final back = decodeTcx(seen.first.body);
    expect(back.points, hasLength(_track.points.length));
  });

  test(
    'a run of one point is not sent, and does not use up the turn',
    () async {
      final s = store();
      await save(s, _checkpoint(points: 1));
      expect(seen, isEmpty);
      await save(s);
      expect(seen, hasLength(1));
    },
  );

  test('a refusal, no login or a broken keystore still checkpoints', () async {
    for (final s in [
      store(code: 503),
      store(login: FixedStore(null)),
      store(login: FixedStore(testLogin, throwing: true)),
    ]) {
      await inner.clear();
      await save(s);
      expect(await s.load(), isNotNull);
      await s.clear();
      expect(await inner.load(), isNull);
    }
    expect(seen, hasLength(1));
  });

  test('a hanging network does not hold up the checkpoint', () async {
    final s = LiveCopyCheckpointStore(
      inner,
      credentials: FixedStore(testLogin),
      client: MockClient((_) => Completer<http.Response>().future),
    );
    await s.save(_checkpoint());
    expect(await inner.load(), isNotNull);
  });

  for (final code in [204, 404, 500]) {
    test('the finished upload removes the live copy ($code)', () async {
      final run = await saveRun('2026-11-09T12:00:00Z');
      final up = RunUploader(
        credentials: FixedStore(testLogin),
        client: MockClient((r) async {
          seen.add(r);
          return http.Response('', r.method == 'DELETE' ? code : 201);
        }),
      );
      expect((await up.uploadPending()).health, UploadHealth.idle);
      expect(seen.map((r) => r.method), ['PUT', 'DELETE']);
      expect(seen.last.url.path, '/RunnerUp/live/${run.tcxFilename}');
      expect(await stateOf(run.track.id), RunUploadState.uploaded);
      up.dispose();
    });
  }

  test('a removal that never reaches the PC leaves the run uploaded', () async {
    final run = await saveRun('2026-11-09T12:00:00Z');
    final up = RunUploader(
      credentials: FixedStore(testLogin),
      client: MockClient((r) async {
        seen.add(r);
        if (r.method == 'DELETE') throw http.ClientException('PC went away');
        return http.Response('', 201);
      }),
    );
    expect((await up.uploadPending()).health, UploadHealth.idle);
    expect(seen.map((r) => r.method), ['PUT', 'DELETE']);
    expect(await stateOf(run.track.id), RunUploadState.uploaded);
    up.dispose();
  });
}
