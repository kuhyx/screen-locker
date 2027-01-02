/// What `workout-poke.service` runs: the server for the phone at home, and the
/// stream for the phone elsewhere.
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/server/poke_server.dart';
import 'package:screen_locker_pc/src/server/poke_wire.dart';

/// Not 8773: that one is of book-guard.
const pokePort = 8774;

const _fallback =
    'workouts away from home will only be credited by the 15-minute sync';

/// Reads the key of [file]. Throws a [FormatException] when others may read it
/// or it is no key, and a [FileSystemException] when it cannot be read.
List<int> loadPokeKey(File file) {
  final text = file.readAsStringSync();
  final mode = file.statSync().mode & 0xfff;
  if (mode & 0x3f != 0) {
    throw FormatException(
      '${file.path} has mode ${mode.toRadixString(8)}; it must be 600 '
      '(chmod 600 ${file.path})',
    );
  }
  return parsePokeKey(text);
}

/// Starts the server and, without `--no-stream`, the stream through
/// [startStream]; returns the server, or null with a warning when it cannot.
///
/// A stream that does not start never stops the server.
Future<PokeServer?> startPoke(
  List<String> arguments, {
  required PokeCredit credit,
  required Future<void> Function(Gate gate) startStream,
}) async {
  final home = credit.home;
  final parser = ArgParser()
    ..addOption('bind', defaultsTo: '')
    ..addOption('port', defaultsTo: '$pokePort')
    ..addOption('key-file', defaultsTo: '${home.home}/.config/workout_poke/key')
    ..addFlag('no-stream', negatable: false);
  final gate = Gate();
  final PokeServer server;
  final ArgResults flags;
  try {
    flags = parser.parse(arguments);
    final bind = flags.option('bind')!;
    server = await PokeServer.start(
      // The firewall lets in the home network only.
      // nosemgrep: dart-bind-any-interface - every request needs an HMAC of the key
      bind.isEmpty ? InternetAddress.anyIPv4 : InternetAddress(bind),
      int.parse(flags.option('port')!),
      key: loadPokeKey(File(flags.option('key-file')!)),
      credit: credit,
      gate: gate,
    );
  } on Exception catch (error) {
    home.warn(
      'The workout poke does not start: $error; for a new key run '
      'scripts/workout_poke_keygen.sh',
    );
    return null;
  }
  home.tell('Workout poke listens on port ${server.port}$pokePath');
  if (flags.flag('no-stream')) {
    home.warn('No Firebase stream (--no-stream); $_fallback');
    return server;
  }
  try {
    await startStream(gate);
  } on Object catch (error, stack) {
    home.warn('The Firebase stream does not start; $_fallback: $error\n$stack');
  }
  return server;
}
