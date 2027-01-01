import 'dart:io';

import 'package:screen_locker_pc/src/cli/lock_window.dart';
import 'package:screen_locker_pc/src/cli/program.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// The command line of screen_locker: `screen_locker --status`, `web`, ...
Future<void> main(List<String> arguments) async {
  final folder = File(Platform.resolvedExecutable).parent;
  final user = Platform.environment['HOME'] ?? '/';
  final home = LockerHome(user, code: '$user/src/screen-locker/screen_locker');
  final code = await runReporting(lockerErrors(), () {
    final parts = LockerParts(home);
    return parts
        .commandLine(
          emit: stdout.writeln,
          complain: stderr.writeln,
          lock: LockWindow(
            '${folder.path}/gate/screen_locker_gate',
            aborted: parts.recorder.aborted,
          ).show,
          page: Directory('${folder.path}/web'),
        )
        .start(arguments);
  });
  await stdout.flush();
  await stderr.flush();
  exit(code);
}
