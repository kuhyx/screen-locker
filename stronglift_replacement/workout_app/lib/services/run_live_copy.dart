/// Sends the run in progress to the PC every few minutes, so a copy exists
/// there before the run is finished.
///
/// The copy lands in its own folder, which the PC never credits: only the
/// finished run, uploaded to the inbox itself, counts. The phone's checkpoint
/// stays the truth; a copy that fails is logged and the next one replaces it.
library;

import 'dart:async';
import 'dart:developer';

import 'package:http/http.dart' as http;
import 'package:workout_app/models/run_track.dart';
import 'package:workout_app/services/run_checkpoint.dart';
import 'package:workout_app/services/run_checkpoint_store.dart';
import 'package:workout_app/services/run_upload_credentials.dart';
import 'package:workout_app/services/tcx_codec.dart';

/// Server folder of the copies of runs in progress.
const String kRunLiveFolder = 'RunnerUp/live';

/// The least time between two copies.
const Duration kLiveCopyEvery = Duration(minutes: 5);

const _timeout = Duration(seconds: 30);

/// The track [c] holds so far, or null when it is too short to be one. It has
/// the id and file name the finished run will have.
RunTrack? trackOfCheckpoint(RunCheckpoint c) => c.points.length < 2
    ? null
    : RunTrack.started(
        sport: RunSport.running,
        startedAt: c.points.first.time,
        points: c.points,
        totalSeconds: c.movingSeconds,
        distanceM: c.distanceM,
      );

/// A checkpoint store that also sends what it saves to the PC.
class LiveCopyCheckpointStore implements RunCheckpointStore {
  /// Wraps [_inner]; the other parameters are the test seams.
  LiveCopyCheckpointStore(
    this._inner, {
    required this._credentials,
    this._client,
    this._clock = DateTime.now,
  });

  final RunCheckpointStore _inner;
  final RunCredentialStore _credentials;
  final http.Client? _client;
  final DateTime Function() _clock;
  DateTime? _lastTry;
  bool _sending = false;

  @override
  Future<void> save(RunCheckpoint c) async {
    // Never awaited: a slow network must not hold up the checkpoint.
    unawaited(_maybeSend(c));
    await _inner.save(c);
  }

  @override
  Future<RunCheckpoint?> load() => _inner.load();

  @override
  Future<void> clear() => _inner.clear();

  Future<void> _maybeSend(RunCheckpoint c) async {
    final now = _clock();
    final last = _lastTry;
    if (_sending || (last != null && now.difference(last) < kLiveCopyEvery)) {
      return;
    }
    final track = trackOfCheckpoint(c);
    if (track == null) return;
    _lastTry = now;
    _sending = true;
    try {
      await _send(track);
    } on Exception catch (error, stack) {
      log(
        'RunLiveCopy: the copy of the run in progress was not sent ($error); '
        'the phone has the run, and the next copy is tried in '
        '${kLiveCopyEvery.inMinutes} min.',
        level: 900,
        error: error,
        stackTrace: stack,
      );
    } finally {
      _sending = false;
    }
  }

  Future<void> _send(RunTrack track) async {
    final login = await _credentials.read();
    if (login == null) {
      log('RunLiveCopy: no upload login, so no copy is sent.', level: 900);
      return;
    }
    final client = _client ?? http.Client();
    try {
      final response = await client
          .put(
            Uri.parse('${login.url}/$kRunLiveFolder/${tcxFilename(track)}'),
            headers: {
              'Authorization': login.authorization,
              'Content-Type': 'application/vnd.garmin.tcx+xml',
            },
            body: encodeTcx(track),
          )
          .timeout(_timeout);
      if (response.statusCode < 200 || response.statusCode > 299) {
        throw http.ClientException('the PC answered ${response.statusCode}');
      }
    } finally {
      if (_client == null) client.close();
    }
  }
}
