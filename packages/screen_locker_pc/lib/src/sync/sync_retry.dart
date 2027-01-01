/// Tries a request again while the network comes up.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:gatelock/gatelock.dart' show GateLog;

const _tries = 4;
const _firstWait = Duration(seconds: 2);

/// Waits; tests pass one that does not.
typedef Pause = Future<void> Function(Duration time);

/// Runs [ask], and again after 2, 4 and 8 seconds when it fails: a sync often
/// starts right after the PC does. The last error goes to the caller. [what]
/// names the request in a warning.
Future<T> withRetry<T>(
  Future<T> Function() ask, {
  required String what,
  required GateLog warn,
  Pause pause = Future.delayed,
}) async {
  for (var turn = 1; turn < _tries; turn++) {
    try {
      return await ask();
    } on RemoteSyncError catch (error) {
      final wait = _firstWait * (1 << (turn - 1));
      warn(
        'Could not $what (try $turn of $_tries): $error; again in '
        '${wait.inSeconds} s',
      );
      await pause(wait);
    }
  }
  return await ask();
}
