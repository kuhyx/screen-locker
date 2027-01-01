/// Two home folders with the same clock: one for Dart, one for Python.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:test/test.dart';

import 'python_twin.dart';

/// The moment that both clocks show: 2027-01-01 at 15:45:45.25 in Warsaw.
const double kTwinNow = 1798814745.25;

/// Points every path of the Python side at its home folder: the files that lie
/// next to the code move to `code`, and the key of the test signs.
const _paths = r'''
import pathlib as _p, sys
import gatelock.log_integrity as _li
_home = _p.Path(os.environ['HOME'])
_li.DEFAULT_HMAC_KEY_FILE = _home / 'hmac.key'
import screen_locker._constants as _c
_code = _p.Path(_c.__file__).resolve().parent
for _name, _value in list(vars(_c).items()):
    if isinstance(_value, _p.Path) and _value.is_relative_to(_code) \
            and _value.suffix != '.sh':
        setattr(_c, _name, _home / 'code' / _value.relative_to(_code))
LOG = _home / 'code' / 'log.json'
def out(value):
    print(json.dumps(value, default=str))
''';

/// The two folders of one test.
class TwinHomes {
  /// Creates both, for the running test.
  new({this.now = kTwinNow}) {
    addTearDown(() => _root.deleteSync(recursive: true));
    for (final home in [ours.home, theirs]) {
      File('$home/hmac.key')
        ..createSync(recursive: true)
        ..writeAsStringSync('a key of the tests\n');
      Directory('$home/code').createSync();
    }
  }

  /// The time in both, as unix seconds.
  final double now;

  final Directory _root = Directory.systemTemp.createTempSync('locker_twin');

  /// The warnings of the Dart side.
  final List<String> warnings = [];

  /// What the Dart side said that it did.
  final List<String> told = [];

  /// The home folder of the Dart side.
  late final LockerHome ours = homeAt('${_root.path}/dart');

  /// The home folder of the Python side.
  late final String theirs = '${_root.path}/python';

  /// The Dart side over another folder.
  LockerHome homeAt(String path) => LockerHome(
    path,
    code: '$path/code',
    clock: () => DateTime.fromMicrosecondsSinceEpoch((now * 1e6).round()),
    warn: warnings.add,
    tell: told.add,
    keyFile: File('$path/hmac.key'),
  );

  /// Writes the same file into both homes.
  void seed(String name, Object? json) {
    for (final home in [ours.home, theirs]) {
      File('$home/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(json is String ? json : jsonEncode(json));
    }
  }

  /// Writes [json] with its signature into both homes.
  void seedSigned(String name, Map<String, Object?> json) =>
      seed(name, {...json, 'hmac': ours.integrity.sign(json)});

  /// Runs [code] over the folder of Python, and returns what it prints.
  Object? python(String code) => runPython(theirs, '$_paths$code', now: now);

  /// Runs [code] over the folder of Dart.
  Object? pythonOnOurs(String code) =>
      runPython(ours.home, '$_paths$code', now: now);

  /// Expects the same bytes in the file [name] of both.
  void expectSame(String name) {
    String read(String home) => File('$home/$name').readAsStringSync();
    expect(read(ours.home), read(theirs), reason: name);
  }
}

/// [value] as JSON reads it back, so Python and Dart compare as data.
Object? asJson(Object? value) => jsonDecode(jsonEncode(value));

/// A stream of made-up input that is the same in each run.
Random seeded(int seed) => Random(seed);
