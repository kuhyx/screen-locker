/// A file of signed rows: `{"entries": [...]}`.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// One row.
typedef SignedRow = Map<String, Object?>;

/// Reads and writes the rows of [file].
class SignedRows {
  /// Creates it.
  const new(this.home, this.file, {required this.label});

  /// The key and the warnings.
  final LockerHome home;

  /// Where the rows are.
  final File file;

  /// What a warning calls the file.
  final String label;

  /// The rows, none when there is no file, and null when it cannot be read.
  List<Object?>? read() {
    if (!file.existsSync()) return [];
    final Object? body;
    try {
      body = pythonJsonDecodeBytes(file.readAsBytesSync());
    } on Exception catch (error) {
      home.warn('$label ${file.path} is unreadable ($error)');
      return null;
    }
    final rows = body is Map<String, Object?> ? body['entries'] : null;
    if (rows is List<Object?>) return rows;
    home.warn('$label ${file.path} has no entries array');
    return null;
  }

  /// Adds the signature to [row]; false without a key.
  bool sign(SignedRow row) {
    final signature = home.integrity.sign(row);
    if (signature != null) row['hmac'] = signature;
    return signature != null;
  }

  /// Replaces the file with [rows] in one step; false, with a warning, if that
  /// fails.
  bool write(List<Object?> rows) =>
      writeWhole(home, file, {'entries': rows}, label: label);
}

/// Replaces [file] with [json] in one step, so no reader sees half of it.
///
/// False, with a warning that names [label], when that fails.
bool writeWhole(
  LockerHome home,
  File file,
  Object? json, {
  required String label,
}) {
  final staged = File('${file.path}.$pid.tmp');
  try {
    file.parent.createSync(recursive: true);
    staged
      ..writeAsStringSync(pythonJsonEncode(json, indent: 2), flush: true)
      ..renameSync(file.path);
    return true;
  } on FileSystemException catch (error) {
    home.warn('$label ${file.path} was NOT written: $error');
    return false;
  }
}
