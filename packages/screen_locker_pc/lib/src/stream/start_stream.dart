/// Starts the stream inside the server of the poke.
library;

import 'dart:async';

import 'package:crdt_sync/crdt_sync_io.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/stream/device_logs.dart';
import 'package:screen_locker_pc/src/stream/session_stream.dart';
import 'package:screen_locker_pc/src/stream/stream_auth.dart';

/// The log that this PC wrote before each PC had a name of its own.
const legacyDeviceId = 'pc';

/// Runs the stream from now on, paying through [credit] when [gate] is free.
/// [recover] gets a lost session back; see [StreamSession.recover].
Future<SessionStream> startSessionStream(
  PokeCredit credit,
  Gate gate, {
  required Future<String?> Function() recover,
}) async {
  final home = credit.home;
  final identity = await loadDeviceIdentity(
    home.deviceId,
    legacyId: legacyDeviceId,
  );
  final session = StreamSession(home.home, recover: recover, clock: home.clock);
  final stream = SessionStream(
    DeviceLogs(
      home,
      ownIds: {identity.deviceId, legacyDeviceId},
      gate: gate,
      sessions: credit.sessions,
      manuals: credit.manuals,
    ),
    auth: () => session.authFor(devicesPath),
  );
  unawaited(stream.run());
  return stream;
}
