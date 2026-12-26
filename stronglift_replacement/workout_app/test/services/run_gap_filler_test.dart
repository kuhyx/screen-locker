import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:workout_app/models/run_record.dart';
import 'package:workout_app/models/run_track.dart';
import 'package:workout_app/services/run_gap_filler.dart';
import 'package:workout_app/services/storage_service.dart';

import 'run_uploader_support.dart';

final _t0 = DateTime.utc(2026, 12, 22, 2);

RunPoint _p(int s, double lat, double lon, double m) => RunPoint(
  time: _t0.add(Duration(seconds: s)),
  latitude: lat,
  longitude: lon,
  distanceM: m,
);

/// About 334 m north in 120 s, then one more step.
RunTrack _track({double gapM = 334, RunSource source = RunSource.app}) =>
    RunTrack.started(
      sport: RunSport.running,
      startedAt: _t0,
      points: [
        _p(0, 52.2200, 20.96, 0),
        _p(2, 52.2200, 20.96, 0),
        _p(122, 52.2230, 20.96, gapM),
        _p(124, 52.22305, 20.96, gapM + 5.5),
      ],
      totalSeconds: 122,
      distanceM: gapM + 5.5,
      source: source,
    );

http.Response _route(List<List<double>> lonLat) => http.Response(
  jsonEncode({
    'routes': [
      {
        'geometry': {'coordinates': lonLat},
      },
    ],
  }),
  200,
);

/// A dog-leg one block east.
http.Response _dogLeg() => _route([
  [20.96, 52.2200],
  [20.961, 52.2215],
  [20.961, 52.2215],
  [20.96, 52.2230],
]);

Future<void> _save(RunTrack t, RunUploadState state) =>
    db.insertRun(t, tcxFilename: 'a.tcx', tcxSha256: 'sha', uploadState: state);

void main() {
  useUploaderStorage();

  test('a gap follows the route and credits its length', () async {
    late http.Request seen;
    final filled = await fillTrack(
      _track(),
      MockClient((r) async {
        seen = r;
        return _dogLeg();
      }),
    );

    expect(seen.url.path, endsWith('/foot/20.96,52.22;20.96,52.223'));
    final points = filled!.points;
    expect(points, hasLength(4 + 11));
    expect(points[7].longitude, greaterThan(20.9608));
    expect(filled.distanceM, closeTo(365.8, 1));
    for (var i = 1; i < points.length; i++) {
      expect(points[i].time.isAfter(points[i - 1].time), isTrue);
      expect(
        points[i].distanceM,
        greaterThanOrEqualTo(points[i - 1].distanceM),
      );
    }
    expect(points.last.distanceM, closeTo(filled.distanceM, 1e-6));
    expect(filled.totalSeconds, 122);
  });

  test('a gap that credited nothing (maybe a pause) still does not', () async {
    final filled = await fillTrack(
      _track(gapM: 0),
      MockClient((_) async => _dogLeg()),
    );
    expect(filled!.points, hasLength(15));
    expect(filled.distanceM, 5.5);
  });

  test('a short gap (a tunnel) stays straight', () async {
    final track = _track();
    final short = RunTrack.started(
      sport: RunSport.running,
      startedAt: _t0,
      points: [track.points.first, _p(110, 52.2217, 20.96, 189)],
      totalSeconds: 110,
      distanceM: 189,
      source: RunSource.app,
    );
    final client = MockClient((_) async => fail('no route needed'));
    expect(await fillTrack(short, client), null);
  });

  test('a detour, no route and an empty answer leave the track', () async {
    for (final answer in [
      _route([
        [20.98, 52.2215],
      ]),
      http.Response('{"code":"NoRoute"}', 400),
      http.Response('{"routes":[]}', 200),
    ]) {
      expect(await fillTrack(_track(), MockClient((_) async => answer)), null);
    }
  });

  test('a saved app run is corrected once and queued again', () async {
    await _save(_track(), RunUploadState.uploaded);
    var calls = 0;
    final filler = RunGapFiller(
      client: MockClient((_) async {
        calls++;
        return _dogLeg();
      }),
    );

    expect(await filler.fillSaved(), 1);
    expect(await filler.fillSaved(), 0);

    expect(calls, 1);
    final run = (await db.getRun(_track().id))!;
    expect(run.track.points, hasLength(15));
    expect(run.track.distanceM, closeTo(365.8, 1));
    expect(run.uploadState, RunUploadState.pending);
    expect(run.tcxSha256, 'sha');
  });

  test('an imported run is corrected but never uploaded', () async {
    await _save(_track(source: RunSource.runnerupImport), RunUploadState.never);
    final filler = RunGapFiller(client: MockClient((_) async => _dogLeg()));
    expect(await filler.fillSaved(), 1);
    final run = (await db.getRun(_track().id))!;
    expect(run.uploadState, RunUploadState.never);
    expect(run.track.points, hasLength(15));
    expect(run.track.distanceM, 339.5);
  });

  test('an unreachable router is retried, not remembered', () async {
    await _save(_track(), RunUploadState.uploaded);
    final down = RunGapFiller(
      client: MockClient((_) async => http.Response('', 503)),
    );
    expect(await down.fillSaved(), 0);
    expect(await db.gapCheckedRuns(), isEmpty);
    final up = RunGapFiller(client: MockClient((_) async => _dogLeg()));
    expect(await up.fillSaved(), 1);
  });

  test('replacing the points of a deleted run stores nothing', () async {
    await db.replaceRunPoints(_track());
    expect(await db.getRun(_track().id), null);
  });

  test('the app-wide filler finds nothing to do without runs', () async {
    expect(await RunGapFiller.instance.fillSaved(), 0);
  });
}
