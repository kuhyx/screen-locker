/// Starts a sync the moment a run of the phone is complete on this PC.
///
/// It listens to `inotifywait`. The watch of Dart shows a file that was moved
/// in as a new one, like an upload that has just begun; a `.path` unit of
/// systemd does so too.
library;

import 'dart:convert';
import 'dart:io';

import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

const _unit = 'workout-sync.service';

/// A sync may take long when the phone or the network is slow.
const _syncLimit = Duration(minutes: 10);

/// Names the files that are complete, one by one, until the watch ends.
typedef WatchFolder = Stream<String> Function(Directory folder);

/// Watches the folder of the runs.
class WatchRuns {
  /// Starts the sync through [run].
  new(this.home, this.run, {this.watch = finishedFiles});

  /// The folders and the clock.
  final LockerHome home;

  /// Runs `systemctl`.
  final RunCommand run;

  /// Tells of each complete file.
  final WatchFolder watch;

  DateTime? _toldAt;

  /// Watches until the watch breaks, which is always a failure: systemd starts
  /// it again.
  Future<int> watchAll() async {
    final [folder, done] = home.runExports;
    if (!folder.existsSync()) {
      home.warn(
        '${folder.path} does not exist — is dufs-cloud set up? Runs only count '
        'every 15 minutes',
      );
      return 1;
    }
    home.tell('Watching ${folder.path} for finished runs');
    try {
      await for (final name in watch(folder)) {
        if (!name.endsWith('.tcx') || name.startsWith('.')) continue;
        // The import fetches old runs again and again.
        if (File('${done.path}/$name').existsSync()) {
          _tellOld(name);
        } else {
          await _sync(name);
        }
      }
    } on ProcessException catch (error) {
      home.warn('inotifywait does not run (inotify-tools): ${error.message}');
      return 1;
    }
    home.warn('inotifywait on ${folder.path} ended; systemd starts it again');
    return 1;
  }

  /// One line for a burst of them.
  void _tellOld(String name) {
    final now = home.clock();
    final last = _toldAt;
    if (last != null && now.difference(last).inSeconds <= 60) return;
    _toldAt = now;
    home.tell('Ignoring $name, which was imported before, and others like it');
  }

  Future<void> _sync(String name) async {
    final state = await run(['systemctl', '--user', 'is-active', _unit]);
    home.tell('The run $name is here; starting $_unit');
    if (!await _start()) return;
    // A sync that ran already began before this file was complete.
    if (state.out.trim() == 'activating') await _start();
  }

  Future<bool> _start() async {
    final answer = await run([
      ...['systemctl', '--user', 'start', _unit],
    ], limit: _syncLimit);
    if (answer.code == 0) return true;
    home.warn(
      '$_unit failed after a run arrived, so it does not count yet; the timer '
      'tries again within 15 minutes',
    );
    return false;
  }
}

/// The name of each file in [folder] that was written to its end or moved in.
Stream<String> finishedFiles(Directory folder) async* {
  final watch = await Process.start('inotifywait', [
    ...['-m', '-q', '-e', 'close_write', '-e', 'moved_to'],
    ...['--format', '%f', folder.path],
  ]);
  // `addStream` would keep everybody else from writing there.
  watch.stderr.listen(stderr.add);
  try {
    yield* watch.stdout.transform(utf8.decoder).transform(const LineSplitter());
  } finally {
    watch.kill();
  }
}
