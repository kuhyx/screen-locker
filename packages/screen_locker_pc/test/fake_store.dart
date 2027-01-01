/// A shared store in memory, the same for Dart and for Python.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/sync/firebase_access.dart';

import 'twin_homes.dart';

/// A key that costs nothing.
const cheapKey = Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1);

/// How the store behaves: `refused` takes no login, `broken` takes it and then
/// fails each request.
enum StoreMood {
  /// It works.
  good,

  /// It takes no login.
  refused,

  /// It takes the login, and then fails.
  broken,
}

/// Files by path, and the paths in the order of writing.
class MemoryStore implements RemoteStore, BulkMapReader {
  /// Creates it with [files].
  new(this.files);

  /// The files by path.
  final Map<String, String> files;

  /// The written paths.
  final List<String> puts = [];

  /// How it behaves now.
  StoreMood mood = .good;

  void _check() {
    if (mood != .good) throw RemoteSyncError('store is down');
  }

  Map<String, String> _under(String path) => {
    for (final MapEntry(:key, :value) in files.entries)
      if (key.startsWith('$path/')) key.substring(path.length + 1): value,
  };

  @override
  Future<List<String>> listDirectory(String path) async {
    _check();
    return {for (final name in _under(path).keys) name.split('/').first}
        .toList();
  }

  @override
  Future<String?> getFileText(String path) async {
    _check();
    return files[path];
  }

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    _check();
    puts.add(path);
    files[path] = text;
  }

  @override
  Future<void> deleteFile(String path, {String message = ''}) async {
    _check();
    files.remove(path);
  }

  @override
  Future<Map<String, String>> getStringMap(String path) async {
    _check();
    return {
      for (final MapEntry(:key, :value) in _under(path).entries)
        if (!key.contains('/')) key: value,
    };
  }

  @override
  Future<bool> canAccessRemote() async => mood != .refused;

  @override
  void close() {}
}

/// The Python side: `mem` is the store, `keep()` writes it back.
const _python = '''
from crdt_sync import Argon2Params, RemoteSyncError, open_encrypted_client
_c.SYNC_RETRY_DELAY_SECONDS = 0
from screen_locker import _gate_share, _sync_client, _sync_retry
_sync_retry.sleep = lambda _: None
_gate_share.PARAMS = Argon2Params(8, 1, 1)
class Mem:
    def __init__(self, files):
        self.files, self.puts, self.mood = files, [], 'good'
    def _check(self):
        if self.mood != 'good':
            raise RemoteSyncError('store is down')
    def _under(self, path):
        return {k[len(path) + 1:]: v for k, v in self.files.items()
                if k.startswith(path + '/')}
    def list_directory(self, path):
        self._check()
        return list(dict.fromkeys(k.split('/')[0] for k in self._under(path)))
    def get_file_text(self, path):
        self._check()
        return self.files.get(path)
    def put_file_text(self, path, text, *, message):
        self._check()
        self.puts.append(path)
        self.files[path] = text
    def delete_file(self, path, message=''):
        self._check()
        self.files.pop(path, None)
    def get_string_map(self, path):
        self._check()
        return {k: v for k, v in self._under(path).items() if '/' not in k}
    def can_access_remote(self):
        return self.mood != 'refused'
    def close(self):
        pass
mem = Mem(json.loads((_home / 'remote.json').read_text()))
_sync_client.firebase_client_for = lambda *_, **__: mem
def gates():
    return open_encrypted_client(mem, _gate_share._OLD_PREFIX,
        passphrase='a test password', params=_gate_share.PARAMS,
        state_dir=_home)
def keep():
    (_home / 'remote.json').write_text(json.dumps(mem.files))
def plain():
    mood, mem.mood = mem.mood, 'good'
    store, layout = gates()
    mem.mood = mood
    return {p: store.get_file_text(p) if p.startswith(layout.prefix + '/')
            else text for p, text in sorted(mem.files.items())}
''';

/// The store of one test.
class TwinStore {
  /// Creates it with [files] by path, and the sealed [gates] by device.
  new(
    this.homes, {
    Map<String, Object?> files = const {},
    Map<String, Object?> gates = const {},
  }) {
    homes
      ..seed('.config/crdt-sync/password', 'a test password\n')
      ..seed('.config/crdt-sync/firebase.json', const <String, Object?>{})
      ..seed('.local/share/screen_locker/.device_id', 'desk-1\n')
      ..seed('remote.json', {
        for (final MapEntry(:key, :value) in files.entries)
          key: value is String ? value : jsonEncode(value),
      })
      ..seed('gates.json', gates)
      ..python('''
$_python
store, layout = gates()
for device, facts in json.loads((_home / 'gates.json').read_text()).items():
    text = facts if isinstance(facts, str) else json.dumps(facts)
    store.put_file_text(f'{layout.prefix}/{device}', text, message='')
keep()
''');
    final sealed = File('${homes.theirs}/remote.json').readAsStringSync();
    File('${homes.ours.home}/remote.json').writeAsStringSync(sealed);
    ours = MemoryStore((jsonDecode(sealed) as Map<String, Object?>).cast());
  }

  /// The two homes.
  final TwinHomes homes;

  /// The store of the Dart side.
  late final MemoryStore ours;

  /// The sources that the Dart side found broken.
  final DegradedSources degraded = DegradedSources();

  /// What opens it. Every other login of the user is refused.
  FirebaseAccess access() => FirebaseAccess(
    homes.ours,
    degraded,
    open: () async => ours,
    mint: (_) => throw const FormatException('no login in a test'),
  );

  /// Runs [code] over the store of the Python side, which behaves as that of
  /// the Dart side; returns what it puts in `said`, the written paths and the
  /// store in plain text.
  Object? python(String code) => homes.python('''
$_python
mem.mood, said = '${ours.mood.name}', None
$code
out([said, mem.puts, plain()])
keep()
''');

  /// The same for the Dart side, where [said] is what it said. Python opens
  /// the files, so this also shows that it can read them.
  Object? oursAfter(Object? said) {
    File('${homes.ours.home}/remote.json')
        .writeAsStringSync(jsonEncode(ours.files));
    final text = homes.pythonOnOurs('$_python\nout(plain())');
    final puts = [...ours.puts];
    ours.puts.clear();
    return [asJson(said), puts, text];
  }
}
