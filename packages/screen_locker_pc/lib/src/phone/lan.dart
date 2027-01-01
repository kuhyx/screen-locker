/// The devices in the network of the house.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart' show GateLog;
import 'package:screen_locker_pc/src/checks/command.dart';

/// Whether somebody listens at [port] of [host].
typedef Knock = Future<bool> Function(String host, int port, Duration limit);

/// The codes of Linux for: out of time, refused, and nobody has the address.
const Set<int?> _nobody = {null, 101, 110, 111, 113};

/// Opens a connection and closes it again. That nobody listens is the usual
/// answer; [warn] hears of every other trouble.
Knock knocking(GateLog warn) => (host, port, limit) async {
  try {
    (await Socket.connect(host, port, timeout: limit)).destroy();
    return true;
  } on SocketException catch (error) {
    if (!_nobody.contains(error.osError?.errorCode)) {
      warn('Cannot look for a device at $host:$port: $error');
    }
    return false;
  }
};

/// Looks for devices.
class Lan {
  /// Creates it.
  const new(this.run, {required this.at});

  /// Runs `ip`.
  final RunCommand run;

  /// Tries one address.
  final Knock at;

  static final _source = RegExp(r'\bsrc ([0-9]+\.[0-9]+\.[0-9]+)\.[0-9]+\b');

  /// The addresses next to this PC that listen at [port]; none without a
  /// network.
  Future<List<String>> listening(int port, {required Duration limit}) async {
    // The route to the internet tells the network of the house from those of
    // containers.
    final route = await run(const ['ip', 'route', 'get', '8.8.8.8']);
    final network = _source.firstMatch(route.out)?[1];
    if (network == null) return const [];
    final hosts = [for (var i = 1; i < 255; i++) '$network.$i'];
    final answers = await Future.wait([
      for (final host in hosts) at(host, port, limit),
    ]);
    return [
      for (final (place, host) in hosts.indexed)
        if (answers[place]) host,
    ];
  }
}
