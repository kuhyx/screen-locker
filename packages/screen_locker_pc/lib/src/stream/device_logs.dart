/// What the stream does with one event: keep the logs, and pay what is new.
library;

import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/python_repr.dart';
import 'package:screen_locker_pc/src/server/gate.dart';
import 'package:screen_locker_pc/src/server/poke_credit.dart';
import 'package:screen_locker_pc/src/stream/sse.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';

/// Where the logs of all devices are in the sync.
const devicesPath = 'screen-locker-sync/devices';

/// What one event did. [isSnapshot] is whether it had the logs of all devices.
typedef EventResult = ({bool isSnapshot, String report});

/// Pays a batch: [PokeCredit.sessions] or [PokeCredit.manuals].
typedef PayBatch = Future<BatchOutcome> Function(
  Iterable<SyncedRecord> records,
);

typedef _Pending = List<(String id, Payload payload, String stamp)>;

/// The last log of each device, and which records were paid or refused.
///
/// The log of this PC is in there too: it has the deletions, without which a
/// workout that was taken back would count again.
class DeviceLogs {
  /// For the PC with the names [ownIds]. All payments go through [gate].
  new(
    this.home, {
    required this.ownIds,
    required this.gate,
    required this.sessions,
    required this.manuals,
  });

  /// Where the reports go.
  final LockerHome home;

  /// The names of this PC in the sync. An event with nothing but its own log
  /// pays nothing.
  final Set<String> ownIds;

  /// Lets one payment run at a time.
  final Gate gate;

  /// Pays the sessions.
  final PayBatch sessions;

  /// Pays the workouts that were written down by hand.
  final PayBatch manuals;

  Map<String, String> _texts = {};
  final Set<(String, String)> _seen = {};

  /// Takes in one `put` or `patch`, and pays what it brought. Throws a
  /// [FormatException] when it cannot be read.
  Future<EventResult> handle(SseEvent event) async {
    final watch = Stopwatch()..start();
    final (:isFull, :updates) = deviceUpdates(event);
    final changed = _apply(updates, isFull: isFull);
    final devices = changed.isEmpty
        ? 'none'
        : (changed.toList()..sort()).join(', ');
    if (!isFull && changed.isEmpty) {
      return (
        isSnapshot: false,
        report: 'byte-identical rewrite; nothing to do',
      );
    }
    if (!isFull && ownIds.containsAll(changed)) {
      return (
        isSnapshot: false,
        report: "only this PC's own log changed ($devices); no credit",
      );
    }
    final batches = [
      (_pending(isSessionPayload, 'sessions'), sessions, 'session'),
      (_pending(isManualPayload, 'manual workouts'), manuals, 'manual workout'),
    ].where((batch) => batch.$1.isNotEmpty).toList();
    final cached = '${_texts.length} device log(s) cached, changed: $devices';
    if (batches.isEmpty) {
      return (
        isSnapshot: isFull,
        report:
            '$cached; every session and manual workout already handed to the '
            'ingest -- no-op, no file I/O (${watch.elapsedMilliseconds} ms)',
      );
    }
    final List<String> done;
    try {
      done = await gate.run(
        () async => [
          for (final (pending, pay, what) in batches)
            await _pay(pending, pay, what),
        ],
      );
    } on Object catch (error, stack) {
      // No reason to connect again: that would bring the same logs and fail
      // the same way. Nothing counts as seen, so the next event tries again.
      final counts = [
        for (final (pending, _, what) in batches) '${pending.length} $what(s)',
      ].join(' and ');
      home.warn(
        'Crediting $counts from the stream failed; the next event tries '
        'again, and the 15-minute sync still covers them: $error\n$stack',
      );
      return (isSnapshot: isFull, report: 'crediting failed (see above)');
    }
    for (final (pending, _, _) in batches) {
      _seen.addAll([for (final (id, _, stamp) in pending) (id, stamp)]);
    }
    return (
      isSnapshot: isFull,
      report: '$cached; ${done.join('; ')} (${watch.elapsedMilliseconds} ms)',
    );
  }

  /// Keeps the new texts; returns the devices whose text is another now.
  Set<String> _apply(Map<String, String?> updates, {required bool isFull}) {
    final before = _texts;
    final after = {if (!isFull) ...before};
    for (final MapEntry(key: device, value: text) in updates.entries) {
      if (text == null) {
        after.remove(device);
      } else {
        after[device] = text;
      }
    }
    _texts = after;
    return {
      for (final device in {...before.keys, ...after.keys})
        if (before[device] != after[device]) device,
    };
  }

  /// The [wanted] records that were not paid or refused yet.
  _Pending _pending(bool Function(Payload payload) wanted, String what) {
    final union = unionOfDevices(
      home,
      [
        for (final device in _texts.keys.toList()..sort())
          ('$devicesPath/$device/$logLeaf', _texts[device]!),
      ],
      wanted,
      what,
    );
    return [
      for (final id in union.keys.toList()..sort())
        if (union[id] case (final payload, final stamp)?
            when !_seen.contains((id, stamp.toStr())))
          (id, payload, stamp.toStr()),
    ];
  }

  static Future<String> _pay(
    _Pending pending,
    PayBatch pay,
    String what,
  ) async {
    final (:ingested, :credited) = await pay([
      for (final (id, payload, _) in pending) (id, payload),
    ]);
    return '${pending.length} $what(s) checked, ${ingested.length} newly '
        'logged ${pythonReprOfAny(ingested)}, $credited credited';
  }
}
