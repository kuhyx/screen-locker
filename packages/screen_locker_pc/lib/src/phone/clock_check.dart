/// Whether the clock of this PC is right, so that no old workout counts as one
/// of today.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// How far the clock may be off, in seconds.
const maxSkewSeconds = 300;

/// The server time minus the clock here, in seconds; null when nobody answers.
typedef AskOffset = Future<double?> Function();

/// Compares the clock with the internet.
class ClockCheck {
  /// Creates it.
  const new(this.home, this.ask);

  /// Where a warning goes.
  final LockerHome home;

  /// Asks for the time.
  final AskOffset ask;

  /// What is wrong, or null. Without an answer nothing is: a bad network may
  /// not take his workout away.
  Future<String?> problem() async {
    final offset = await ask();
    if (offset == null || offset.abs() <= maxSkewSeconds) return null;
    final direction = offset < 0 ? 'ahead' : 'behind';
    final seconds = pythonFixed(offset.abs(), 0);
    home.warn('The clock is $seconds s $direction');
    return 'System clock is ${seconds}s $direction of NTP time. '
        'Max allowed skew: ${maxSkewSeconds}s.';
  }
}

/// Seconds from 1900, where NTP starts, to 1970.
const _from1900 = 2208988800;

/// Asks [server] over SNTP (RFC 4330).
Future<double?> askNtp(
  LockerHome home, {
  String server = 'pool.ntp.org',
  int port = 123,
  Duration limit = const Duration(seconds: 5),
}) async {
  RawDatagramSocket? socket;
  try {
    final found = await InternetAddress.lookup(
      server,
      type: InternetAddressType.IPv4,
    ).timeout(limit);
    // nosemgrep: dart-bind-any-interface - an NTP client socket, not a server
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final sentAt = secondsOf(home.clock());
    // Version 3, mode 3: a client.
    socket.send(Uint8List(48)..[0] = 0x1b, found.first, port);
    await for (final event in socket.timeout(limit)) {
      if (event != RawSocketEvent.read) continue;
      final answer = socket.receive()?.data;
      if (answer == null) continue;
      if (answer.length < 48) return null;
      final time = ByteData.sublistView(answer);
      final there =
          time.getUint32(40) - _from1900 + time.getUint32(44) / 0x100000000;
      return there - (sentAt + secondsOf(home.clock())) / 2;
    }
    return null;
  } on Exception catch (error) {
    home.warn('Nobody at $server tells the time, so it is not checked: $error');
    return null;
  } finally {
    socket?.close();
  }
}
