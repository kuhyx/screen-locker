/// Pays a workout within a second when the phone is not at home.
///
/// Away from home the phone reaches only Firebase. Without this, a workout
/// would wait for the 15-minute sync, which stays the safety net: a fault here
/// is a warning and a new try, never the end of the server.
///
/// Each connection downloads all logs once (376 KB on 2026-10-09). A token
/// lives an hour, so that is about 9 MB a day, of 10 GB a month that are free.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/python_repr.dart';
import 'package:screen_locker_pc/src/stream/device_logs.dart';
import 'package:screen_locker_pc/src/stream/sse.dart';
import 'package:screen_locker_pc/src/stream/stream_auth.dart';

const _fallback =
    'off-LAN workouts will only be credited by the 15-min workout-sync until '
    'this recovers';

/// Holds the stream, one connection at a time.
class SessionStream {
  /// Streams into [logs], with a token from [auth] for each connection.
  /// [uptime] and [wait] are for the tests, [silence] too.
  new(
    this.logs, {
    required this.auth,
    this.silence = const Duration(seconds: 90),
    this.wait = Future<void>.delayed,
    Duration Function()? uptime,
    Random? random,
  }) : _uptime = uptime ?? _stopwatch(),
       _random = random ?? Random.secure();

  /// Keeps the logs and pays.
  final DeviceLogs logs;

  /// Gets the address and the token; throws a [StreamException].
  final Future<StreamAuth> Function() auth;

  /// Firebase says something each 30 s, so after this the link is dead.
  final Duration silence;

  /// Waits before the next try.
  final Future<void> Function(Duration pause) wait;

  final Duration Function() _uptime;
  final Random _random;

  static const _firstPause = Duration(seconds: 1);
  static const _longestPause = Duration(seconds: 60);

  /// A connection that ends sooner waits before the next, even when it ended
  /// on purpose: each one downloads all logs again.
  static const _longLife = Duration(minutes: 5);
  static const _toldKeepAlives = 3;

  final Completer<void> _stop = Completer();
  bool _hadSnapshot = false;

  LockerHome get _home => logs.home;

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// Ends [run] after the connection of now.
  void stop() {
    if (!_stop.isCompleted) _stop.complete();
  }

  /// Connects again and again until [stop]; it never throws.
  Future<void> run() async {
    var pause = _firstPause;
    while (!_stop.isCompleted) {
      _hadSnapshot = false;
      final opened = _uptime();
      final isPlanned = await _runOne();
      final isLong = _uptime() - opened >= _longLife;
      if (_hadSnapshot && isLong) pause = _firstPause;
      if (isPlanned && isLong) continue;
      final shorter = pause * (0.5 + _random.nextDouble() / 2);
      pause = pause * 2 > _longestPause ? _longestPause : pause * 2;
      final seconds = (shorter.inMilliseconds / 1000).toStringAsFixed(1);
      _home.warn('Reconnecting the session stream in $seconds s');
      await Future.any([wait(shorter), _stop.future]);
    }
  }

  /// One connection; returns whether it ended on purpose.
  Future<bool> _runOne() async {
    try {
      await _connect();
      return true;
    } on StreamException catch (error) {
      _home.warn('Firebase session stream failed: $error; $_fallback');
    } on Object catch (error, stack) {
      _home.warn('Firebase session stream crashed; $_fallback: $error\n$stack');
    }
    return false;
  }

  Future<void> _connect() async {
    final (:url, :renewAt) = await auth();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientResponse response;
      try {
        final request = await client.getUrl(url);
        request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
        response = await request.close().timeout(silence);
      } on Exception catch (error) {
        throw StreamException(
          'network error opening the stream: ${_plain(error)}',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 400) {
        throw StreamException(await _refusalOf(response));
      }
      _home.tell('Firebase session stream connected to $devicesPath');
      await _consume(response, renewAt);
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _refusalOf(HttpClientResponse response) async {
    final code = response.statusCode;
    final kind = code == 401 || code == 403
        ? 'rejected (token or rules)'
        : 'failed';
    String body;
    try {
      body = await utf8
          .decodeStream(response.cast<List<int>>())
          .timeout(silence);
    } on Exception catch (error) {
      _home.warn('Cannot read why Firebase refused: ${_plain(error)}');
      body = '';
    }
    final start = body.length > 200 ? body.substring(0, 200) : body;
    return 'stream $kind: HTTP $code $start';
  }

  /// Takes events until the token is about to end or was revoked. Throws a
  /// [StreamException] when the stream broke or ended by itself.
  Future<void> _consume(Stream<List<int>> body, DateTime renewAt) async {
    var total = 0;
    var keepAlives = 0;
    final events = sseEvents(
      sseLines(_guarded(body, () => total), onBytes: (size) => total += size),
    );
    await for (final event in events) {
      switch (event.name) {
        case 'keep-alive':
          keepAlives++;
          if (keepAlives <= _toldKeepAlives) {
            _home.tell('Session stream keep-alive #$keepAlives');
          }
        case 'put' || 'patch':
          await _dispatch(event, total);
        case 'auth_revoked':
          _home.warn(
            'Session stream token revoked/expired (${event.data}); '
            'reconnecting',
          );
          return;
        case 'cancel':
          throw StreamException(
            'the database cancelled the stream (${event.data})',
          );
        default:
          _home.warn(
            'Session stream ignored event ${pythonReprOfAny(event.name)}',
          );
      }
      if (!_home.clock().isBefore(renewAt)) {
        _home.tell('Session stream renewing its ID token before expiry');
        return;
      }
    }
    throw StreamException('the server closed the stream after $total bytes');
  }

  /// [body], where a fault of the network or [silence] is a [StreamException].
  Stream<List<int>> _guarded(Stream<List<int>> body, int Function() total) =>
      body
          .timeout(silence)
          .handleError(
            (Object error) => throw StreamException(
              'stream broke after ${total()} bytes: ${_plain(error)}',
            ),
            test: (error) => error is Exception,
          );

  Future<void> _dispatch(SseEvent event, int total) async {
    final EventResult result;
    try {
      result = await logs.handle(event);
    } on FormatException catch (error) {
      _home.warn(
        'Session stream event undecodable (${error.message}); $_fallback',
      );
      return;
    }
    _hadSnapshot |= result.isSnapshot;
    final what = result.isSnapshot ? 'snapshot' : event.name;
    _home.tell(
      'Session stream $what ($total bytes read on this connection): '
      '${result.report}',
    );
  }

  /// The text of [error] without the address: that has the token in it.
  static String _plain(Object error) => switch (error) {
    HttpException(:final message) => message,
    SocketException(:final message, :final osError) =>
      osError == null ? message : '$message (${osError.message})',
    TimeoutException(:final duration) => 'silent for ${duration?.inSeconds} s',
    _ => '$error',
  };
}
