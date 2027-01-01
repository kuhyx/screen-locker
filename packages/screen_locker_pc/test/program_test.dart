import 'dart:async';
import 'dart:io';

import 'package:gatelock/gatelock.dart';
import 'package:screen_locker_pc/src/cli/program.dart';
import 'package:test/test.dart';

void main() {
  /// Runs [program]; returns its exit code and the report of its error.
  Future<(int, String)> run(Future<int> Function() program) async {
    final spool = Directory.systemTemp.createTempSync('spool');
    addTearDown(() => spool.deleteSync(recursive: true));
    final errors = ErrorReporter(
      app: 'screen-locker',
      repo: 'kuhyx/screen-locker',
      spool: spool.path,
    );
    final code = await runReporting(errors, program);
    final reports = spool.listSync(recursive: true).whereType<File>();
    return (code, reports.map((file) => file.readAsStringSync()).join());
  }

  test('a mode gives the program its exit code', () async {
    expect(await run(() async => 7), (7, ''));
  });

  test('a mode that throws is reported and gives 1', () async {
    final (code, report) = await run(() async => throw StateError('at once'));
    expect(code, 1);
    expect(report, contains('at once'));
  });

  test('so is an error that nothing waits for', () async {
    final (code, report) = await run(() {
      unawaited(Future<void>.error(StateError('on the side')));
      return Completer<int>().future;
    });
    expect(code, 1);
    expect(report, contains('on the side'));
  });
}
