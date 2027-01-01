/// Asks the same thing again and again.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:screen_locker_web/src/status_api.dart';

/// The time between two questions.
const pollEvery = Duration(seconds: 15);

/// The word for an [error]; the console has the rest.
String wordOfError(Object error) => switch (error) {
  HttpFailure() => '$error',
  ClientException() => 'Offline',
  _ => 'Unreadable',
};

/// Loads something at once and then every [pollEvery].
///
/// An error keeps the last good [data] and tells it next to it, so that old
/// data never looks fresh.
class Poller<T> extends ChangeNotifier {
  /// Loads with [_load].
  new(this._load);

  final Future<T> Function() _load;
  Timer? _timer;
  bool _isDisposed = false;

  /// The last good answer.
  T? data;

  /// The word of the last error; null after a good answer.
  String? error;

  /// Loads now, and again after each [pollEvery].
  void start() {
    stop();
    unawaited(load());
    _timer = Timer.periodic(pollEvery, (_) => unawaited(load()));
  }

  /// Asks no more until [start], as when nobody looks at the page.
  void stop() => _timer?.cancel();

  /// Loads once.
  Future<void> load() async {
    String? problem;
    T? fresh;
    try {
      fresh = await _load();
    } on Object catch (failure, stack) {
      problem = wordOfError(failure);
      debugPrint('The page could not load: $failure\n$stack');
    }
    if (_isDisposed) return;
    data = fresh ?? data;
    error = problem;
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    stop();
    super.dispose();
  }
}
