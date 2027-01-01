/// One writer at a time, in Dart and Python alike.
library;

import 'dart:io';

import 'package:gatelock/gatelock.dart';

/// Runs [body] while this process holds the lock file next to [state].
///
/// It waits for as long as another one holds it: a pass takes a second or two,
/// and to skip one would lose a bonus.
Future<T> withFileLock<T>(File state, Future<T> Function() body) async {
  final path = state.path.replaceFirst(RegExp(r'\.[^./]+$'), '');
  final lock = LockableFile.open('$path.lock', create: true);
  if (lock == null) throw FileSystemException('Cannot lock', '$path.lock');
  try {
    while (!lock.tryLock()) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return await body();
  } finally {
    lock.close();
  }
}
