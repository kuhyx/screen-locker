/// Runs a program of the system, with a limit on its time.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:screen_locker_pc/src/locker_home.dart';

/// What a program said: [code] is null when it could not run or took too long.
typedef CommandResult = ({int? code, String out, String err});

/// How to run a program; tests pass their own.
typedef RunCommand = Future<CommandResult> Function(
  List<String> command, {
  Duration limit,
});

/// Runs programs, and reports those that cannot run to [home].
RunCommand commandsOf(LockerHome home) =>
    (command, {limit = const Duration(seconds: 10)}) async {
      final Process process;
      try {
        process = await Process.start(command.first, command.sublist(1));
      } on ProcessException catch (error) {
        home.warn('Could not run ${command.join(' ')}: ${error.message}');
        return (code: null, out: '', err: error.message);
      }
      const lenient = Utf8Decoder(allowMalformed: true);
      // A child that outlives the program may hold the pipes, so these wait
      // within the limit too.
      final all = (
        process.exitCode,
        process.stdout.transform(lenient).join(),
        process.stderr.transform(lenient).join(),
        process.stdin.close().then((_) {}, onError: (Object _) {}),
      ).wait;
      try {
        final (code, out, err, _) = await all.timeout(limit);
        return (code: code, out: out, err: err);
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
        home.warn('${command.join(' ')} took more than ${limit.inSeconds} s');
        return (code: null, out: '', err: 'timed out');
      }
    };
