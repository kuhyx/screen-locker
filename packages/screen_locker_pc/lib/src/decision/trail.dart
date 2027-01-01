/// The decisions of the lock, one JSON object in a line: `decisions.jsonl`.
///
/// It outlives the journal, so it can say when the lock last came.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// How many lines stay.
const maxDecisions = 3000;

const _equality = DeepCollectionEquality();

/// Reads and adds them.
class DecisionTrail {
  /// Over the file of [home].
  const new(this.home);

  /// The file and the warnings.
  final LockerHome home;

  List<String> _lines() => [
    for (final line in const LineSplitter().convert(
      home.decisions.readAsStringSync(),
    ))
      if (pythonStrip(line).isNotEmpty) line,
  ];

  Map<String, Object?>? _parse(String line) {
    try {
      if (pythonJsonDecode(line) case final Map<String, Object?> row) {
        return row;
      }
      home.warn('A line of ${home.decisions.path} is not an object');
    } on FormatException catch (error) {
      home.warn('A line of ${home.decisions.path} is broken: $error');
    }
    return null;
  }

  /// Adds [record]. A repeat of the last one only counts it up, so that a loop
  /// of restarts cannot push the history out.
  ///
  /// A failure is only reported: it must not stop the lock.
  void add(Map<String, Object?> record) {
    final file = home.decisions;
    try {
      file.parent.createSync(recursive: true);
      final lines = file.existsSync() ? _lines() : <String>[];
      final last = lines.isEmpty ? null : _parse(lines.last);
      if (last != null && _equality.equals(_event(last), _event(record))) {
        lines.last = pythonJsonEncode({
          ...record,
          // The first time stays: it says when the repeats began.
          'timestamp': last['timestamp'] ?? record['timestamp'],
          'repeat_count': _countOf(last) + 1,
          'last_timestamp': record['timestamp'],
        });
      } else {
        lines
          ..removeRange(0, max(0, lines.length - maxDecisions + 1))
          ..add(pythonJsonEncode(record));
      }
      file.writeAsStringSync('${lines.join('\n')}\n');
    } on FileSystemException catch (error) {
      home.warn('This decision is in the journal only: $error');
    }
  }

  static int _countOf(Map<String, Object?> row) => switch (row) {
    {'repeat_count': final num count} => count.toInt(),
    _ => 1,
  };

  /// What [row] says, without when and how often.
  static Map<String, Object?> _event(Map<String, Object?> row) => {...row}
    ..remove('timestamp')
    ..remove('repeat_count')
    ..remove('last_timestamp');

  /// All of them, the oldest first. Broken lines are left out.
  List<Map<String, Object?>> read() {
    final file = home.decisions;
    if (!file.existsSync()) {
      home.warn('No decisions at ${file.path} yet; normal before the first');
      return [];
    }
    try {
      return [for (final line in _lines()) ?_parse(line)];
    } on FileSystemException catch (error) {
      home.warn('The decisions cannot be read: $error');
      return [];
    }
  }
}
