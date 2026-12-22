/// Replaces the straight line across a GPS gap with a route along the streets.
///
/// The real positions of a gap were never received, so the filled points are
/// an estimate: the walking route between the two ends of the gap, at an even
/// pace. The time of the gap is untouched, and its distance counts under the
/// same pace rule as a straight bridge (see `run_gap_bridge.dart`). A gap that
/// credited nothing keeps crediting nothing: saved, it cannot be told apart
/// from a pause. An imported run is only redrawn: its totals are the other
/// app's, and may count a metro ride.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:http/http.dart' as http;
import 'package:workout_app/models/run_track.dart';
import 'package:workout_app/services/map_tile_cache.dart';
import 'package:workout_app/services/run_gap_bridge.dart';
import 'package:workout_app/services/run_math.dart';
import 'package:workout_app/services/storage_service.dart';

/// Shortest straight line worth a route, in metres. A shorter gap is mostly a
/// pedestrian tunnel, which is straight: over 20 real runs through one (170 to
/// 240 m) the router added up to 74 m of detour that was never run.
const double kMinFillM = 300;

/// Longest route taken, as a multiple of the straight line: a longer one is a
/// detour the runner did not make.
const double kMaxDetour = 2;

/// Seconds between two filled points.
const int kFillStepSeconds = 10;

/// The walking router (OpenStreetMap's public OSRM).
const String kRouteBase =
    'https://routing.openstreetmap.de/routed-foot/route/v1/foot';

/// Whether the step [a] to [b] is a gap that a route should replace.
bool isFillableGap(RunPoint a, RunPoint b) =>
    b.time.difference(a.time).inSeconds > kMaxCreditGapSeconds &&
    haversineM(a.latitude, a.longitude, b.latitude, b.longitude) >= kMinFillM;

/// Points strictly between [a] and [b], every [kFillStepSeconds] along
/// [route] (latitude, longitude), and the metres the gap now credits. Null
/// when [route] is no plausible way between them.
({List<RunPoint> points, double creditedM})? fillGap(
  RunPoint a,
  RunPoint b,
  List<(double, double)> route, {
  bool recredit = true,
}) {
  final path = [(a.latitude, a.longitude), ...route, (b.latitude, b.longitude)];
  final along = [0.0];
  for (var i = 1; i < path.length; i++) {
    final (lat, lon) = path[i - 1];
    along.add(along.last + haversineM(lat, lon, path[i].$1, path[i].$2));
  }
  final total = along.last;
  final straight = haversineM(a.latitude, a.longitude, b.latitude, b.longitude);
  if (straight <= 0 || total > straight * kMaxDetour) return null;
  final gap = b.time.difference(a.time).inSeconds;
  final recorded = b.distanceM - a.distanceM;
  final credited =
      recredit && recorded > 0 && bridgeCredits(stepM: total, gapSeconds: gap)
      ? total
      : recorded;
  final points = <RunPoint>[];
  var leg = 1;
  for (var t = kFillStepSeconds; t < gap; t += kFillStepSeconds) {
    final at = total * t / gap;
    while (leg < path.length - 1 && along[leg] < at) {
      leg++;
    }
    final length = along[leg] - along[leg - 1];
    final f = length == 0 ? 0.0 : (at - along[leg - 1]) / length;
    final (lat, lon) = path[leg - 1];
    points.add(
      RunPoint(
        time: a.time.add(Duration(seconds: t)),
        latitude: lat + (path[leg].$1 - lat) * f,
        longitude: lon + (path[leg].$2 - lon) * f,
        distanceM: a.distanceM + credited * t / gap,
      ),
    );
  }
  return (points: points, creditedM: credited);
}

/// Fills the gaps of saved runs, each run once.
class RunGapFiller {
  /// Creates a filler; the parameters are the test seams.
  RunGapFiller({this._client, this._storage});

  /// The app-wide filler.
  static final RunGapFiller instance = RunGapFiller();

  final http.Client? _client;
  final StorageService? _storage;
  Future<int>? _inFlight;

  /// Fills every saved run not yet looked at; returns how many changed. A
  /// router that cannot be reached leaves the run for the next call.
  Future<int> fillSaved() =>
      _inFlight ??= _pass().whenComplete(() => _inFlight = null);

  Future<int> _pass() async {
    final db = _storage ?? StorageService.instance;
    final client = _client ?? http.Client();
    var changed = 0;
    try {
      final done = await db.gapCheckedRuns();
      for (final record in await db.listRuns()) {
        final id = record.track.id;
        if (done.contains(id)) continue;
        final track = (await db.getRun(id))?.track;
        if (track == null) continue;
        final filled = await fillTrack(track, client);
        if (filled != null) {
          await db.replaceRunPoints(filled);
          changed++;
        }
        await db.markRunGapChecked(id);
      }
    } on Exception catch (error, stack) {
      log(
        'RunGapFiller: no route fetched ($error) -- the gap stays a straight '
        'line and is retried on the next launch or resume.',
        level: 900,
        error: error,
        stackTrace: stack,
      );
    } finally {
      if (_client == null) client.close();
    }
    return changed;
  }
}

/// [track] with its gaps filled, or null when it has none to fill. Throws
/// when the router cannot be reached.
Future<RunTrack?> fillTrack(RunTrack track, http.Client client) async {
  final out = <RunPoint>[];
  var shift = 0.0;
  var changed = false;
  for (final p in track.points) {
    final before = out.isEmpty ? null : out.last;
    final next = _shifted(p, shift);
    if (before != null && isFillableGap(before, next)) {
      final route = await _route(before, next, client);
      final fill = route == null
          ? null
          : fillGap(
              before,
              next,
              route,
              recredit: track.source == RunSource.app,
            );
      if (fill != null) {
        changed = true;
        shift = before.distanceM + fill.creditedM - p.distanceM;
        out.addAll(fill.points);
      }
    }
    out.add(_shifted(p, shift));
  }
  if (!changed) return null;
  return RunTrack(
    id: track.id,
    sport: track.sport,
    startedAt: track.startedAt,
    points: out,
    totalSeconds: track.totalSeconds,
    distanceM: track.distanceM + shift,
    source: track.source,
  );
}

RunPoint _shifted(RunPoint p, double by) => by == 0
    ? p
    : RunPoint(
        time: p.time,
        latitude: p.latitude,
        longitude: p.longitude,
        altitudeM: p.altitudeM,
        distanceM: p.distanceM + by,
        link: p.link,
      );

/// The route as (latitude, longitude) pairs; null when there is none.
Future<List<(double, double)>?> _route(
  RunPoint a,
  RunPoint b,
  http.Client client,
) async {
  final response = await client
      .get(
        Uri.parse(
          '$kRouteBase/${a.longitude},${a.latitude};'
          '${b.longitude},${b.latitude}?overview=full&geometries=geojson',
        ),
        headers: {'User-Agent': osmUserAgentPackage},
      )
      .timeout(const Duration(seconds: 20));
  // OSRM says "no route" with a 400; anything else is worth another try.
  if (response.statusCode == 400) return null;
  if (response.statusCode != 200) {
    throw http.ClientException('router answered ${response.statusCode}');
  }
  final body = jsonDecode(response.body) as Map<String, dynamic>;
  final routes = body['routes'] as List<dynamic>? ?? const [];
  if (routes.isEmpty) return null;
  final geometry =
      (routes.first as Map<String, dynamic>)['geometry']
          as Map<String, dynamic>;
  return [
    for (final c in geometry['coordinates'] as List<dynamic>)
      (((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
  ];
}
