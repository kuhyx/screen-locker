/// Where to listen, and with which token.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:http/http.dart' as http;

/// A connection that failed, so the next one waits a while.
class StreamException implements Exception {
  /// With the [reason].
  const new(this.reason);

  /// What failed, as a sentence.
  final String reason;

  @override
  String toString() => reason;
}

/// The address with its token, and when to connect again with a new token.
typedef StreamAuth = ({Uri url, DateTime renewAt});

/// Gets a token for each connection.
///
/// It never signs in with the password, which is out of date: only the kept
/// session counts, and [recover] gets one back when there is none.
class StreamSession {
  /// For the user with the folder [home].
  const new(
    this.home, {
    required this.recover,
    this.clock = DateTime.now,
    this.client = syncHttpClient,
  });

  /// The home folder, with the config of the database and the session.
  final String home;

  /// Gets a lost session back: null when that worked, else why not.
  final Future<String?> Function() recover;

  /// The time now.
  final DateTime Function() clock;

  /// Makes what asks for a token.
  final http.Client Function() client;

  /// The library renews a token 5 minutes before its end. This is later, so a
  /// new connection never gets the old token once more.
  static const _renewBefore = Duration(minutes: 4);

  FileCredentialStore get _store => FileCredentialStore(
    File('$home/.config/screen_locker/firebase_auth.json'),
  );

  /// A token for [path]. It reads the session from its file each time, so it
  /// takes the token that the sync got in between.
  ///
  /// Throws a [StreamException] when the config, the session or the token is
  /// of no use.
  Future<StreamAuth> authFor(String path) async {
    final asking = client();
    try {
      final config = await loadFirebaseConfig(
        file: File('$home/.config/crdt-sync/firebase.json'),
      );
      if (await _store.load() == null) {
        if (await recover() case final reason?) {
          throw StreamException(
            'no cached Firebase session and recovery failed: $reason',
          );
        }
      }
      final token = await FirebaseTokenProvider(
        apiKey: config.apiKey,
        store: _store,
        httpClient: asking,
        clock: clock,
      ).idToken();
      final end =
          (await _store.load())?.expiresAt ??
          clock().add(const Duration(hours: 1));
      final root = config.databaseUrl.replaceFirst(RegExp(r'/+$'), '');
      return (
        url: Uri.parse('$root/${encodePath(path)}.json')
            .replace(queryParameters: {'auth': token}),
        renewAt: end.subtract(_renewBefore),
      );
    } on ConfigException catch (error) {
      throw StreamException('Firebase config unusable: ${error.message}');
    } on FirebaseAuthError catch (error) {
      throw StreamException('could not get an ID token: ${error.message}');
    } finally {
      asking.close();
    }
  }
}
