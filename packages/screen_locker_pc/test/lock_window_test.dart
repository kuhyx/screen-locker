import 'dart:io';

import 'package:screen_locker_pc/src/cli/lock_window.dart';
import 'package:test/test.dart';

void main() {
  late Directory folder;
  late List<String> reasons;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('lock_window');
    addTearDown(() => folder.deleteSync(recursive: true));
    reasons = [];
  });

  /// A lock program that runs [script], and writes its words to `words`.
  LockWindow windowOf(String script, {bool hasScreen = true}) {
    final program = File('${folder.path}/gate')
      ..writeAsStringSync(
        '#!/bin/bash\necho "[$script] \$*" > ${folder.path}/words\n$script\n',
      );
    Process.runSync('chmod', ['+x', program.path]);
    return LockWindow(
      program.path,
      aborted: (reason, _) => reasons.add(reason),
      waitForScreen: () async => hasScreen,
    );
  }

  String words() => File('${folder.path}/words').readAsStringSync();

  test('the exit code of the lock comes back', () async {
    expect(await windowOf('exit 0').show(isDemo: false), 0);
    expect(words(), '[exit 0] \n');
    expect(await windowOf('exit 7').show(isDemo: true), 7);
    expect(words(), '[exit 7] --demo\n');
    expect(reasons, isEmpty);
  });

  test('a lock that a signal ended is not settled', () async {
    expect(await windowOf(r'kill -9 $$').show(isDemo: false), 137);
  });

  test('without a screen no lock starts, and systemd does not retry', () async {
    final window = windowOf('exit 7', hasScreen: false);
    expect(await window.show(isDemo: false), 0);
    expect(reasons, ['no_display']);
    expect(File('${folder.path}/words').existsSync(), isFalse);
  });
}
