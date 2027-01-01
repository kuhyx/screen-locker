/// Shares what the gates earned with the other PCs, sealed.
library;

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:crdt_sync/crdt_sync.dart';
import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/earned/gates.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/signed/gate_facts.dart';
import 'package:screen_locker_pc/src/sync/firebase_access.dart';
import 'package:screen_locker_pc/src/sync/workout_push.dart';

/// The name of the folder before the seal; nothing ever was in it.
const gateDevices = 'screen-locker-gates/devices';

/// Shares them.
class GateShare {
  /// Shares [gates] over the store of [access]; tests pass a cheap key.
  const new(this.access, this.gates, {this.params = Argon2Params.recommended});

  /// Gives the store.
  final FirebaseAccess access;

  /// The gates of this PC.
  final Gates gates;

  /// The cost of the key.
  final Argon2Params params;

  LockerHome get _home => gates.home;

  /// What the ledgers of this PC alone say of [day].
  Future<DeviceFacts> own(Day day) async {
    final firsts = gates.firstCredits(day, shared: false) ?? const {};
    final progress = await gates.progress(day, shared: false);
    return DeviceFacts(
      day: day,
      gates: {
        for (final gate in gates.on(day))
          gate.name: Fact(
            answer: await gates.units(gate, day, shared: false) ?? 0,
            firstCredit: firsts[gate.name],
            progress: progress[gate.name],
          ),
      },
    );
  }

  /// Publishes those of this PC and keeps those of the others.
  ///
  /// Says whether a gate paid earlier on another PC than this one knew: that
  /// starts a penalty, so the day must be reset once more. Without a store the
  /// last results stay.
  Future<bool> share() async {
    final (:store, reason: _) = await access.connect();
    if (store == null) return false;
    final day = _home.today();
    final Map<String, DeviceFacts>? others;
    try {
      others = await _exchange(store, day);
    } on RemoteSyncError catch (error) {
      _home.warn('Could not share the gates: $error');
      return false;
    }
    if (others == null) return false;
    final before = gates.firstCredits(day);
    if (!gates.facts.save(others)) return false;
    return !const MapEquality<String, Day?>().equals(
      gates.firstCredits(day),
      before,
    );
  }

  Future<Map<String, DeviceFacts>?> _exchange(
    RemoteStore remote,
    Day day,
  ) async {
    final folder = _home.gateFacts.parent;
    final state = await openEncryptedStore(
      store: remote,
      oldPrefix: gateDevices,
      readPassphrase: () async => _passphrase(),
      params: params,
      keyCache: fileE2eKeyCache(folder, gateDevices),
      copyMemo: fileE2eCopyMemo(folder, gateDevices),
    );
    if (state is! E2eReady) {
      _home.warn('Could not share the gates: the sync password does not open');
      return null;
    }
    final prefix = E2eLayout.of(gateDevices).prefix;
    final texts = {...await state.store.getStringMap(prefix)};
    final me = await deviceNameOf(_home);
    final text = pythonJsonEncode((await own(day)).toJson(), sortKeys: true);
    if (texts.remove(me) != text) {
      await state.store.putFileText(
        '$prefix/$me',
        text,
        message: 'gate results',
      );
      _home.tell('Shared the gates of this PC: $text');
    }
    return {
      for (final MapEntry(key: name, value: text) in texts.entries)
        name: ?gates.facts.parse(_decode(text), name),
    };
  }

  String _passphrase() {
    try {
      return pythonStrip(_home.syncPassword.readAsStringSync());
    } on FileSystemException catch (error) {
      _home.warn('The sync password is unreadable: $error');
      return '';
    }
  }

  Object? _decode(String text) {
    try {
      return pythonJsonDecode(text);
    } on FormatException catch (error) {
      _home.warn('The gates of a PC are not JSON: ${error.message}');
      return null;
    }
  }
}
