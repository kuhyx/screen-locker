/// The exported runs and walks of the phone that lie on this PC.
///
/// The Python side also looked on the phone. Nothing writes there since the
/// workout app replaced RunnerUp (2026-11-19): it sends each run here itself.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/activity/tcx.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Finds them. It reads each file once, so make a new one for each pass.
class RunExports {
  /// Creates it.
  new(this.home);

  /// The folders and the warnings.
  final LockerHome home;

  final Map<String, Activity?> _read = {};

  /// Whether this PC gets runs at all. Only one of his PCs does.
  bool get isHere => home.runExports.any((folder) => folder.existsSync());

  /// The files that are named for [day], the day they STARTED on.
  List<File> named(Day day) => [
    for (final folder in home.runExports)
      if (folder.existsSync())
        ...folder.listSync().whereType<File>().where((file) {
          final name = file.uri.pathSegments.last;
          return name.endsWith('.tcx') && name.contains('$day');
        }).toList()..sort((a, b) => compareByCodePoint(a.path, b.path)),
  ];

  /// What is in [file]; null when it cannot be read.
  Activity? activityIn(File file) =>
      _read.putIfAbsent(file.path, () => readTcx(file, warn: home.warn));

  /// The activities that ENDED on [day]: a run over midnight is one of the
  /// later day. One without a track has no end, and stays with its name.
  ///
  /// [credited] is the day of each end that the log has. One that it has on
  /// another day is left out, or it would count twice.
  List<Activity> endingOn(Day day, {Map<double, String> credited = const {}}) {
    final found = <Activity>[];
    for (final named in [day, day - 1]) {
      for (final file in this.named(named)) {
        final activity = activityIn(file);
        if (activity == null) continue;
        final end = activity.endedAt;
        if ((end == null ? named : dayOfSeconds(end)) != day) continue;
        final elsewhere = credited[end];
        if (elsewhere != null && elsewhere != '$day') {
          home.warn(
            'The run in ${file.path} ended on $day, but the log has it on '
            '$elsewhere: it does not count again',
          );
          continue;
        }
        found.add(activity);
      }
    }
    return found;
  }
}
