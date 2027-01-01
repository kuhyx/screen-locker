/// The server of the status page, for this PC only.
///
/// It only reads: a page that could log a workout would open the lock.
/// steam-backlog-enforcer also asks `/api/status` for the workout of today, and
/// gives less time to play when nobody answers.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/decision/web_decisions.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Not 8000: that one is of steam-backlog-enforcer.
const statusPort = 8770;

/// Builds what one address answers with.
typedef BuildPayload = FutureOr<Map<String, Object?>> Function();

typedef _Answer = (int status, String type, List<int> body);

const _text = 'text/plain; charset=utf-8';

const Map<String, String> _types = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'css': 'text/css; charset=utf-8',
  'txt': _text,
  'json': 'application/json; charset=utf-8',
  'svg': 'image/svg+xml; charset=utf-8',
  'png': 'image/png',
  'ico': 'image/vnd.microsoft.icon',
  'wasm': 'application/wasm',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff2': 'font/woff2',
};

/// Answers the page, the command line and the other apps.
class StatusServer {
  new _(this._http, this._home, this._page, this._status, this._health) {
    _http.listen((request) => unawaited(_answer(request)));
  }

  /// Listens on this PC only, as the answers need no password. [page] is the
  /// folder of the built page. Throws a [SocketException] when the [port] is
  /// taken.
  static Future<StatusServer> start(
    LockerHome home, {
    required Directory page,
    required BuildPayload status,
    required BuildPayload health,
    int port = statusPort,
  }) async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    home.tell('Screen locker status UI: http://127.0.0.1:${http.port}');
    return StatusServer._(http, home, page, status, health);
  }

  final HttpServer _http;
  final LockerHome _home;
  final Directory _page;
  final BuildPayload _status;
  final BuildPayload _health;

  /// The port that it got.
  int get port => _http.port;

  /// Stops, also in the middle of a request.
  Future<void> close() => _http.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final path = request.uri.path;
    _Answer answer;
    try {
      answer = await _answerTo(request);
    } on Object catch (error, stack) {
      _home.warn('The status server failed at $path: $error\n$stack');
      answer = (
        HttpStatus.internalServerError,
        _text,
        utf8.encode('${path.split('/').last} error - see the journal'),
      );
    }
    final (status, type, body) = answer;
    try {
      request.response
        ..statusCode = status
        ..headers.set(HttpHeaders.contentTypeHeader, type)
        ..contentLength = body.length
        ..add(body);
      await request.response.close();
    } on Exception catch (error) {
      _home.warn('Nobody waited for the answer at $path: $error');
    }
  }

  Future<_Answer> _answerTo(HttpRequest request) async {
    if (request.method != 'GET') {
      return (HttpStatus.notImplemented, _text, utf8.encode('only GET exists'));
    }
    final uri = request.uri;
    return switch (uri.path) {
      '/api/status' => _json(await _status()),
      '/api/health' => _json(await _health()),
      '/api/decisions' => _json(
        decisionsPayload(_home, limit: _limitOf(uri.queryParameters['limit'])),
      ),
      '/version' => _version(),
      _ => _file(uri.pathSegments),
    };
  }

  static _Answer _json(Map<String, Object?> payload) =>
      (HttpStatus.ok, _types['json']!, utf8.encode(pythonJsonEncode(payload)));

  int _limitOf(String? raw) {
    final limit = int.tryParse(raw ?? '');
    if (limit == null && raw != null && raw.isNotEmpty) {
      _home.warn(
        'Ignoring unparsable ?limit=${pythonReprOf(raw)}; serving the default '
        '$decisionLimit decisions',
      );
    }
    return limit != null && limit > 0 ? limit : decisionLimit;
  }

  /// The commit that the page was built from. Never the page itself: a build
  /// without a stamp would look live to whoever checks a deploy.
  _Answer _version() {
    final stamp = File('${_page.path}/version.txt');
    if (!stamp.existsSync()) {
      _home.warn('No build stamp at ${stamp.path}; /version answers 404');
      return (HttpStatus.notFound, _text, utf8.encode('Build not stamped.'));
    }
    final text = stamp.readAsStringSync().trim();
    return (HttpStatus.ok, _text, utf8.encode(text));
  }

  _Answer _file(List<String> segments) {
    final file =
        _inPage(segments.where((part) => part.isNotEmpty).join('/')) ??
        _inPage('index.html');
    if (file == null) {
      return (
        HttpStatus.notFound,
        _text,
        utf8.encode('Frontend not built. Run: scripts/build_web.sh'),
      );
    }
    final type = _types[file.path.split('.').last];
    return (
      HttpStatus.ok,
      type ?? 'application/octet-stream',
      file.readAsBytesSync(),
    );
  }

  /// The file [name] of the page; null when it is none, or lies elsewhere.
  File? _inPage(String name) {
    final file = File('${_page.path}/$name');
    if (!file.existsSync()) return null;
    final real = file.resolveSymbolicLinksSync();
    final root = _page.resolveSymbolicLinksSync();
    return real.startsWith('$root/') ? File(real) : null;
  }
}
