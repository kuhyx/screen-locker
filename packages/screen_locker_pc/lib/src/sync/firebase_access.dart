/// Opens the Firebase store that all devices share, and mends a lost login.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/decision/source_health.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// How long one request may take.
const Duration syncTimeout = Duration(seconds: 10);

const _app = 'screen_locker';
const _login = 'firebase_auth.json';

/// Opens the store, whether it answers or not.
typedef OpenStore = Future<RemoteStore> Function();

/// Trades the login of another program for one of this program.
typedef Mint = Future<void> Function(String refreshToken);

/// The store, or why there is none.
typedef Access = ({RemoteStore? store, String reason});

/// Gives the store to one pass of the sync.
class FirebaseAccess {
  /// Creates it; tests pass their own [open] and [mint].
  new(this.home, this.degraded, {OpenStore? open, Mint? mint})
    : _open = open ?? (() => _openReal(home)),
      _mint = mint ?? ((token) => _mintReal(home, token));

  /// The files and the warnings.
  final LockerHome home;

  /// Gets a word when Firebase is set up but cannot be used.
  final DegradedSources degraded;

  final OpenStore _open;
  final Mint _mint;
  RemoteStore? _live;

  /// The store once it has answered. A login that is there can be refused, so
  /// only an answer counts.
  Future<Access> connect() async {
    if (_live case final store?) return (store: store, reason: '');
    if (!home.firebaseConfig.existsSync()) {
      final reason = 'no Firebase config at ${home.firebaseConfig.path}';
      home.warn('The sync is off: $reason. $_cost');
      return (store: null, reason: reason);
    }
    final first = await _try();
    if (first.store != null) return first;
    final problem = await recover();
    final String reason;
    if (problem == null) {
      final second = await _try();
      if (second.store != null) return second;
      reason = 'still unusable with a new login: ${second.reason}';
    } else {
      reason = '${first.reason}; automatic recovery failed: $problem';
    }
    home.warn('Firebase is set up but unusable: $reason. $_cost');
    degraded.add('firebase', reason);
    return (store: null, reason: 'Firebase unusable: $reason');
  }

  Future<Access> _try() async {
    final RemoteStore store;
    try {
      store = await _open();
    } on ConfigException catch (error) {
      home.warn('Could not open Firebase: $error');
      return (store: null, reason: '$error');
    } on RemoteSyncError catch (error) {
      home.warn('Could not open Firebase: $error');
      return (store: null, reason: '$error');
    }
    if (await store.canAccessRemote()) {
      _live = store;
      return (store: store, reason: '');
    }
    store.close();
    return (
      store: null,
      reason:
          'the cached Firebase credential was rejected by the server, or the '
          'database is unreachable — every read and write is refused',
    );
  }

  /// Gets a new login out of the one that another program of the user keeps;
  /// null when it worked, else why not.
  Future<String?> recover() async {
    final donors = _donors();
    if (donors.isEmpty) {
      return 'no program under ${home.settings.path} has a Firebase login; '
          'sign in once on this PC';
    }
    final refused = <String>[];
    for (final (:name, :token) in donors) {
      try {
        await _mint(token);
      } on Exception catch (error) {
        home.warn('The Firebase login of $name was refused: $error');
        refused.add('$name ($error)');
        continue;
      }
      home.tell('Took a new Firebase login from the one of $name');
      return null;
    }
    return 'every login was refused: ${refused.join(', ')}';
  }

  /// All of them, as the first may be an old one.
  List<({String name, String token})> _donors() {
    if (!home.settings.existsSync()) return [];
    final names = [
      for (final folder in home.settings.listSync().whereType<Directory>())
        folder.path.split('/').last,
    ]..sort(compareByCodePoint);
    return [
      for (final name in names)
        if (name != _app)
          if (_tokenOf(File('${home.settings.path}/$name/$_login'))
              case final token?)
            (name: name, token: token),
    ];
  }

  String? _tokenOf(File file) {
    if (!file.existsSync()) return null;
    try {
      final body = pythonJsonDecodeBytes(file.readAsBytesSync());
      return switch (body) {
        {'refresh_token': final String token} when token.isNotEmpty => token,
        _ => null,
      };
    } on Exception catch (error) {
      home.warn('The login ${file.path} is unreadable: $error');
      return null;
    }
  }

  /// Releases the connection.
  void close() {
    _live?.close();
    _live = null;
  }
}

const _cost =
    'The workouts of this PC do not go out and those of the phone do not come '
    'in; only the phone itself can prove a workout here';

FileCredentialStore _ownLogin(LockerHome home) =>
    FileCredentialStore(File('${home.settings.path}/$_app/$_login'));

Future<RemoteStore> _openReal(LockerHome home) async =>
    await firebaseClientForApp(
      _app,
      config: await loadFirebaseConfig(file: home.firebaseConfig),
      store: _ownLogin(home),
      passwordFile: home.syncPassword,
      timeout: syncTimeout,
    );

Future<void> _mintReal(LockerHome home, String refreshToken) async {
  final config = await loadFirebaseConfig(file: home.firebaseConfig);
  // An expired login makes the provider ask for a new one at once.
  final kept = InMemoryCredentialStore(
    FirebaseCredentials(
      idToken: '',
      refreshToken: refreshToken,
      expiresAt: DateTime.utc(2000),
    ),
  );
  final provider = FirebaseTokenProvider(
    apiKey: config.apiKey,
    store: kept,
    httpClient: syncHttpClient(timeout: syncTimeout),
  );
  try {
    await provider.idToken();
  } finally {
    provider.close();
  }
  if (await kept.load() case final fresh?) await _ownLogin(home).save(fresh);
}
