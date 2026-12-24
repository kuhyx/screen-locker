import 'dart:io';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Lets the real database and file work a screen started come to its end.
///
/// For use inside `runAsync`, in place of a wait of fixed length: that is too
/// short on a busy PC and too long on a free one. Each round asks the database
/// and the disk something, so a round takes as long as one step of the
/// screen's own work, however slow the PC is.
Future<void> realWork() async {
  for (var round = 0; round < _rounds; round++) {
    await databaseFactoryFfi.databaseExists('/nonexistent/real_work.db');
    await FileStat.stat('/nonexistent/real_work');
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

/// More steps than any screen takes one after the other.
const _rounds = 20;
