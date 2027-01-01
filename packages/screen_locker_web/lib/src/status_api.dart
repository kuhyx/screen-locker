/// Asks the server of this page.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:screen_locker_web/src/answers.dart';

/// How many past decisions the page shows.
const decisionLimit = 200;

/// The server answered, but not with what was asked.
class HttpFailure implements Exception {
  /// An answer with this [status].
  const new(this.status);

  /// The HTTP status.
  final int status;

  @override
  String toString() => 'HTTP $status';
}

/// The three questions of the page.
class StatusApi {
  /// Asks the server at [_base] with [_client].
  const new(this._client, this._base);

  final http.Client _client;
  final Uri _base;

  /// The decision as it stands now.
  Future<StatusAnswer> status() async =>
      StatusAnswer.fromJson(await _get('/api/status'));

  /// Whether the locker could lock.
  Future<HealthAnswer> health() async =>
      HealthAnswer.fromJson(await _get('/api/health'));

  /// The past decisions.
  Future<DecisionsAnswer> decisions() async => DecisionsAnswer.fromJson(
    await _get('/api/decisions?limit=$decisionLimit'),
  );

  Future<Json> _get(String path) async {
    final answer = await _client.get(_base.resolve(path));
    if (answer.statusCode != 200) throw HttpFailure(answer.statusCode);
    return jsonDecode(utf8.decode(answer.bodyBytes)) as Json;
  }
}
