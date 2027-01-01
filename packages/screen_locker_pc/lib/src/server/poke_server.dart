/// The server that pays a workout of the phone within a second.
///
/// It answers `POST /v1/workout` as `docs/DOCS-workout-poke-contract.md` says.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/server/poke_wire.dart';

/// The largest body it reads.
const int maxPokeBytes = 64 * 1024;

/// The only path.
const pokePath = '/v1/workout';

typedef _Answer = (int status, Map<String, Object?> reply);

/// Listens for the phone.
class PokeServer {
  new _(this._http, this._key, this._credit, this._gate, this._patience) {
    _http
      ..serverHeader = 'workout-poke/1'
      ..idleTimeout = _patience
      ..listen((request) => unawaited(_answer(request)));
  }

  /// Binds [address] and answers until [close]. Throws a [SocketException]
  /// when it cannot bind. A phone that is silent for [patience] is given up.
  static Future<PokeServer> start(
    InternetAddress address,
    int port, {
    required List<int> key,
    required PokeCredit credit,
    required Gate gate,
    Duration patience = const Duration(seconds: 10),
  }) async => PokeServer._(
    await HttpServer.bind(address, port),
    key,
    credit,
    gate,
    patience,
  );

  final HttpServer _http;
  final List<int> _key;
  final PokeCredit _credit;
  final Gate _gate;
  final Duration _patience;
  final NonceCache _nonces = NonceCache();

  LockerHome get _home => _credit.home;

  /// The port that it got.
  int get port => _http.port;

  /// Stops, also in the middle of a request.
  Future<void> close() => _http.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final watch = Stopwatch()..start();
    final from = request.connectionInfo?.remoteAddress.address;
    _Answer answer;
    try {
      final handled = await _handle(request);
      if (handled == null) return;
      answer = handled;
      if (answer case (final status, {'reason': final reason})
          when status != HttpStatus.ok) {
        _home.warn('Workout poke from $from rejected ($status): $reason');
      }
    } on Object catch (error, stack) {
      _home.warn('Workout poke from $from crashed: $error\n$stack');
      answer = (
        HttpStatus.internalServerError,
        _refused(
          'the PC hit an internal error (see its journal); the regular sync '
          'will still credit this session',
        ),
      );
    }
    final (status, reply) = answer;
    reply['pc_ms'] = watch.elapsedMilliseconds;
    final data = utf8.encode(pythonJsonEncode(reply, ascii: false));
    try {
      request.response
        ..statusCode = status
        ..persistentConnection = false
        ..headers.contentType = ContentType.json
        ..contentLength = data.length;
      // The server itself would wait for the rest of a body that was refused.
      final link = await request.response.detachSocket();
      link.add(data);
      await link.flush();
      await link.close();
      link.destroy();
    } on Exception catch (error) {
      _home.warn('Workout poke from $from left before its answer: $error');
    }
  }

  /// Null when the phone hung up or fell silent: the link is closed then, and
  /// nobody is there for an answer.
  Future<_Answer?> _handle(HttpRequest request) async {
    if (request.method != 'POST') {
      return (
        HttpStatus.methodNotAllowed,
        _refused('only POST $pokePath exists'),
      );
    }
    if ('${request.uri}' != pokePath) {
      final path = pythonReprOf('${request.uri}');
      return (
        HttpStatus.notFound,
        _refused('unknown path $path; use $pokePath'),
      );
    }
    final length = request.contentLength;
    if (length < 0) {
      return (
        HttpStatus.lengthRequired,
        _refused('Content-Length is required'),
      );
    }
    if (length > maxPokeBytes) {
      return (
        HttpStatus.requestEntityTooLarge,
        _refused('body is $length bytes; the limit is $maxPokeBytes'),
      );
    }
    final body = BytesBuilder(copy: false);
    try {
      await request.timeout(_patience).forEach(body.add);
    } on Exception catch (error) {
      _home.warn(
        'Workout poke: the body ended after ${body.length} of $length bytes '
        '($error)',
      );
      return null;
    }
    return await _gate.run(
      () => _checkAndPay(
        body.takeBytes(),
        request.headers.value('X-Poke-Signature'),
      ),
    );
  }

  Future<_Answer> _checkAndPay(Uint8List body, String? signature) async {
    final verdict = checkPoke(
      key: _key,
      body: body,
      signature: signature,
      nonces: _nonces,
      nowMs: _home.clock().millisecondsSinceEpoch,
    );
    switch (verdict) {
      case PokeRejection(:final status, :final reason):
        return (status, _refused(reason));
      case PokeRequest(:final recordId, :final payload, :final sandbox):
        final outcome = sandbox
            ? const PokeOutcome(
                'sandbox request verified; nothing written or credited',
              )
            : await _credit.one(recordId, payload);
        _home.tell(
          'Workout poke $recordId (sandbox=$sandbox): ${outcome.reason}',
        );
        return (
          HttpStatus.ok,
          _reply(outcome, sandbox: sandbox, shutdown: _credit.shutdown),
        );
    }
  }
}

/// A refusal says nothing of the shutdown: the caller is not known.
Map<String, Object?> _refused(String reason) =>
    _reply(PokeOutcome(reason, isOk: false));

Map<String, Object?> _reply(
  PokeOutcome outcome, {
  bool sandbox = false,
  String? shutdown,
}) => {
  'ok': outcome.isOk,
  'credited': outcome.isCredited,
  'duplicate': outcome.isDuplicate,
  'sandbox': sandbox,
  'shutdown': shutdown,
  'pc_ms': 0,
  'reason': outcome.reason,
};
