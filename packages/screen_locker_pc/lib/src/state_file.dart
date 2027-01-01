/// Small files of state: one JSON object, which may be missing or broken.
library;

import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// Reads and writes the object in [file].
class StateFile {
  /// Creates it; [label] names the file in a warning.
  const new(this.home, this.file, {required this.label});

  /// Where a warning goes.
  final LockerHome home;

  /// Where the object is.
  final File file;

  /// What a warning calls the file.
  final String label;

  /// The object; empty, with a warning, when it cannot be read.
  Map<String, Object?> read() {
    if (!file.existsSync()) return {};
    Object? body;
    try {
      body = pythonJsonDecodeBytes(file.readAsBytesSync());
    } on Exception catch (error) {
      home.warn('$label ${file.path} is unreadable ($error); taken as empty');
      return {};
    }
    if (body is Map<String, Object?>) return body;
    home.warn('$label ${file.path} is not an object; taken as empty');
    return {};
  }

  /// Replaces the file in one step; false, with a warning, if that fails.
  bool write(
    Map<String, Object?> json, {
    int? indent = 2,
    bool sortKeys = false,
    String end = '',
  }) {
    final text = pythonJsonEncode(json, indent: indent, sortKeys: sortKeys);
    final staged = File('${file.path}.$pid.tmp');
    try {
      file.parent.createSync(recursive: true);
      staged
        ..writeAsStringSync('$text$end', flush: true)
        ..renameSync(file.path);
      return true;
    } on FileSystemException catch (error) {
      home.warn('$label ${file.path} was NOT written: $error');
      return false;
    }
  }
}
