/// Talks to the phone over adb, by cable or wifi.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/phone/lan.dart';

const _limit = Duration(seconds: 15);
const _wifiPort = 5555;

/// The phone.
class Adb {
  /// Creates it.
  const new(this.run, this.lan);

  /// Runs `adb`.
  final RunCommand run;

  /// Finds the phone in the wifi.
  final Lan lan;

  /// Runs adb with [args] on the phone; null when that failed.
  ///
  /// With a cable and wifi at once adb wants to know which, so it is the wifi.
  Future<String?> call(List<String> args) async {
    final overWifi = (await _devices())
        .where((serial) => serial.contains(':'))
        .firstOrNull;
    return await _run([
      if (overWifi != null) ...['-s', overWifi],
      ...args,
    ]);
  }

  /// Whether a phone is connected.
  Future<bool> isConnected() async => (await _devices()).isNotEmpty;

  /// The same, but it looks for the phone in the wifi first.
  Future<bool> connect() async {
    if (await isConnected()) return true;
    const limit = Duration(milliseconds: 500);
    for (final host in await lan.listening(_wifiPort, limit: limit)) {
      final said = (await _run(['connect', '$host:$_wifiPort']) ?? '')
          .toLowerCase();
      final isIn =
          said.contains('connected') &&
          !said.contains('unable') &&
          !said.contains('failed');
      if (isIn && await isConnected()) return true;
    }
    return false;
  }

  Future<List<String>> _devices() async {
    final lines = pythonSplitLines(await _run(const ['devices']) ?? '').skip(1);
    return [
      for (final line in lines)
        if (line.contains('device') && !line.contains('offline'))
          line.split(RegExp(r'\s')).first,
    ];
  }

  Future<String?> _run(List<String> args) async {
    final said = await run(['adb', ...args], limit: _limit);
    return said.code == 0 ? said.out : null;
  }
}
