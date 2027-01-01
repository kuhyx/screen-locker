/// How hot it is now, from wttr.in. Nobody's word counts for it.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:python_compat/python_compat.dart';

/// The temperature; null when it is not known, and then the lock comes.
typedef TemperatureCheck = ({double? celsius, bool timedOut});

/// Where the weather of [city] is.
Uri weatherOf(String city) =>
    Uri.parse('https://wttr.in/${Uri.encodeComponent(city)}?format=j1');

/// Asks [url], and waits [limit] at most, whatever the network does.
Future<TemperatureCheck> fetchTemperature(
  Uri url, {
  required GateLog warn,
  Duration limit = const Duration(seconds: 5),
}) async {
  final client = HttpClient()..connectionTimeout = limit * 0.8;
  try {
    final celsius = await _ask(client, url).timeout(limit);
    return (celsius: celsius, timedOut: false);
  } on TimeoutException {
    warn('The temperature took too long, so the lock must come');
    return (celsius: null, timedOut: true);
  } on Exception catch (error) {
    warn('No temperature ($error), so the lock must come');
    return (celsius: null, timedOut: false);
  } finally {
    client.close(force: true);
  }
}

Future<double> _ask(HttpClient client, Uri url) async {
  final answer = await (await client.getUrl(url)).close();
  if (answer.statusCode != HttpStatus.ok) {
    throw HttpException('status ${answer.statusCode}', uri: url);
  }
  final body = pythonJsonDecode(await utf8.decodeStream(answer));
  if (body case {'current_condition': [{'temp_C': final Object? said}, ...]}) {
    final celsius = pythonFloatOf(said);
    if (celsius != null && celsius.isFinite) return celsius;
  }
  throw const FormatException('the answer has no temperature');
}
