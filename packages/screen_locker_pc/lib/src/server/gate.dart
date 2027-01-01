/// Lets one job run at a time.
library;

/// Runs each job after the one before it. The server and the stream share one,
/// so two copies of a workout are never paid at the same time.
class Gate {
  Future<void> _last = Future.value();

  /// Runs [job] when its turn comes; its error goes to the caller only.
  Future<T> run<T>(Future<T> Function() job) {
    final turn = _last.then((_) => job());
    _last = turn.then<void>((_) {}, onError: (_) {});
    return turn;
  }
}
