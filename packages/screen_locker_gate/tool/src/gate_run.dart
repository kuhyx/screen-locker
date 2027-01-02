/// The lock of either version, over a home folder of its own.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gatelock_window/nested.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// The version of the lock.
enum Kind {
  /// `python -m screen_locker.screen_lock`.
  python,

  /// The folder of `scripts/build_pc.sh`.
  dart;

  /// The other one.
  Kind get twin => this == python ? dart : python;
}

final Directory _tool = File.fromUri(Platform.script).parent;
final String _repo = _tool.parent.parent.parent.path;
final String _real = Platform.environment['HOME'] ?? '/root';

// The packages of the user are found by HOME, which is another one here.
const _python = '''
import runpy, site, sys
site.addsitedir(sys.argv.pop(1))
sys.path.insert(0, sys.argv.pop(1))
runpy.run_module('screen_locker.screen_lock', run_name='__main__', alter_sys=True)
''';

/// The days back from today to the last day [weekday].
int daysBackTo(int weekday) => (DateTime.now().weekday - weekday) % 7;

/// A home folder without a workout, on the day [daysBack] before today.
class LockHome {
  /// An empty one; [built] is the folder of `scripts/build_pc.sh`.
  new(this.built, {required this.daysBack}) {
    Directory(code).createSync(recursive: true);
    for (final file in Directory('$_repo/screen_locker').listSync()) {
      final name = file.uri.pathSegments.last;
      if (file is! File || !(name.endsWith('.py') || name.endsWith('.sh'))) {
        continue;
      }
      file.copySync('$code/$name');
    }
    File('$_own/hmac.key').writeAsStringSync('a key of the tests\n');
    File('/etc/shutdown-schedule.conf').copySync('$_own/shutdown.conf');
    File('$_own/sudo').writeAsStringSync(
      '#!/bin/bash\n'
      r'[[ "${1:-}" == -n ]] && shift'
      '\n'
      r'exec "$@"'
      '\n',
    );
    Process.runSync('chmod', ['755', '$_own/sudo']);
    _writeAdb('');
    _endMorning();
  }

  LockerHome get _home =>
      LockerHome(folder.path, code: code, keyFile: File('$_own/hmac.key'));

  /// Writes a signed morning down that is over. Without one, a lock that
  /// starts from 5:00 to 11:00 waits three minutes for it, longer than a case.
  void _endMorning() {
    final day = DateTime.now().subtract(Duration(days: daysBack));
    final row = <String, Object?>{
      'date': day.toIso8601String().substring(0, 10),
      'outcome': 'a test',
      'exempt_until': '2000-01-01T00:00:00+00:00',
    };
    final home = _home;
    home.morningSession
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({...row, 'hmac': home.integrity.sign(row)}),
      );
  }

  /// The folder of the Dart version.
  final String built;

  /// How far the clock is back.
  final int daysBack;

  /// The folder.
  final Directory folder = Directory.systemTemp.createTempSync('lock_nested');

  String get _own => folder.path;

  /// Where the app looks for its code and its log.
  String get code => '${folder.path}/src/screen-locker/screen_locker';

  /// The workouts.
  File get log => File('$code/log.json');

  /// Plugs in a phone without a workout, so the lock asks for one at once. With
  /// no phone it waits ten minutes first.
  void plugPhoneIn() => _writeAdb(r'nested\tdevice\n');

  /// An adb that knows [devices]. The real one would leave a server behind that
  /// never ends, one for each lock.
  void _writeAdb(String devices) {
    final adb = File('$_own/bin/adb')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '#!/bin/bash\n'
        r'[[ "$1" == devices ]] || exit 1'
        '\n'
        "printf 'List of devices attached\\n$devices'\n",
      );
    Process.runSync('chmod', ['755', adb.path]);
  }

  /// Writes the workout of today down, signed, as another program does.
  void train() {
    final now = DateTime.now().toUtc().subtract(Duration(days: daysBack));
    final day = now.toLocal().toIso8601String().substring(0, 10);
    final row = <String, Object?>{
      'timestamp': now.toIso8601String().replaceFirst('Z', '+00:00'),
      'workout_data': {'type': 'runnerup_verified', 'source': 'a test'},
      'workout_id': 'runnerup_verified:$day',
    };
    File('$code/log.new')
      ..writeAsStringSync(
        jsonEncode({
          day: [
            {...row, 'hmac': _home.integrity.sign(row)},
          ],
        }),
      )
      ..renameSync(log.path);
  }

  late final String _site =
      Process.runSync('/usr/bin/python3', [
            '-c',
            'import site; print(site.getusersitepackages(), end="")',
          ]).stdout
          as String;

  /// Starts the lock on [display]. It gets nothing of this session, and no
  /// network: it must not ask the phone or the cloud of whoever runs it.
  Future<LockRun> start(
    Kind kind,
    String display, {
    String mode = '--production',
  }) async => LockRun._(
    await Process.start(
      'unshare',
      [
        '--map-root-user', '--mount', '--net', //
        '${_tool.path}/src/own_world.sh', _own, _real,
        // Not the `faketime` program: that one starts the lock as a child, and
        // ends only when all that the lock has left behind has ended too.
        if (daysBack > 0) ...[
          'env', 'LD_PRELOAD=/usr/lib/faketime/libfaketime.so.1', //
          'FAKETIME=-${daysBack}d',
        ],
        ...switch (kind) {
          .python => [
            '/usr/bin/python3', '-c', _python, _site, //
            '${folder.path}/src/screen-locker',
          ],
          .dart => ['$built/screen_locker'],
        },
        mode,
      ],
      includeParentEnvironment: false,
      environment: {
        'DISPLAY': display,
        'HOME': folder.path,
        'XDG_RUNTIME_DIR': folder.path,
        'GATELOCK_RUNTIME_DIR': folder.path,
        'LC_ALL': 'C.UTF-8',
        'PATH': '$_own/bin:/usr/bin',
        'PYTHONDONTWRITEBYTECODE': '1',
        'FAKETIME_DONT_FAKE_MONOTONIC': '1',
      },
    ),
  );
}

/// A running lock, and what it has said.
class LockRun {
  new _(this._process) {
    for (final stream in [_process.stdout, _process.stderr]) {
      stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(said.add);
    }
    unawaited(_process.exitCode.then((code) => _code = code));
  }

  final Process _process;
  int? _code;

  /// All lines, of both streams.
  final List<String> said = [];

  /// The exit code, or minus the signal; null while it runs.
  int? get code => _code;

  /// Whether it runs.
  bool get runs => _code == null;

  /// Whether it ends within [limit].
  Future<bool> ends([Duration limit = const Duration(seconds: 20)]) =>
      becomes(() => !runs, limit: limit);

  /// Ends the program that holds the screen, as a crash does. The Python one
  /// is the command itself.
  Future<void> crash() async {
    final child = await Process.run('pgrep', [
      '-P', '${_process.pid}', '-f', 'screen_locker_gate', //
    ]);
    final window = int.tryParse('${child.stdout}'.trim().split('\n').first);
    Process.killPid(window ?? _process.pid, ProcessSignal.sigkill);
  }

  /// Asks it to end.
  void stop([ProcessSignal signal = ProcessSignal.sigterm]) =>
      _process.kill(signal);
}
