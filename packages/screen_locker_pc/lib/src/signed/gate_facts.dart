/// What the gates on the other PCs earned: the signed copy of this PC.
///
/// A result of another PC can only add. It never takes back what this PC knows.
library;

import 'dart:math';

import 'package:earned_time/earned_time.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/signed/signed_rows.dart';

const _kind = 'gate_facts';

/// The result of one gate on one PC.
class Fact {
  /// Creates it.
  const new({this.answer = 0, this.firstCredit, this.progress});

  /// The units that count for the day; the yes of a daily gate is 1.
  final int answer;

  /// The first day on which the gate paid there.
  final Day? firstCredit;

  /// The signed "done N of M" of the day.
  final Progress? progress;
}

/// The result of every gate on one PC, for one day.
class DeviceFacts {
  /// Creates it.
  const new({required this.day, required this.gates});

  /// The day it is about.
  final Day day;

  /// The results by gate.
  final Map<String, Fact> gates;

  /// As JSON; [GateFacts.parse] reads it. It holds no time of writing, so the
  /// same results give the same text.
  Map<String, Object?> toJson() => {
    'kind': _kind,
    'day': '$day',
    'gates': {
      for (final MapEntry(key: name, value: fact) in gates.entries)
        name: {
          'answer': fact.answer,
          if (fact.firstCredit case final first?) 'first_credit': '$first',
          if (fact.progress case final plan?) ...{
            'done': plan.done,
            'target': plan.target,
          },
        },
    },
  };
}

/// Keeps and reads the results of the other PCs.
class GateFacts {
  /// Over the copy of [home].
  const new(this.home);

  /// The file, the key and the warnings.
  final LockerHome home;

  /// What the PC [source] shared; null, with a warning, when it is malformed.
  DeviceFacts? parse(Object? raw, String source) {
    try {
      return _device(raw);
    } on FormatException catch (error) {
      home.warn(
        'Gate results of $source are malformed (${error.message}); they count '
        'for nothing',
      );
      return null;
    }
  }

  /// Signs and keeps the results of the other PCs; false when that fails.
  bool save(Map<String, DeviceFacts> devices) {
    final body = <String, Object?>{
      'devices': {
        for (final MapEntry(key: name, value: facts) in devices.entries)
          name: facts.toJson(),
      },
    };
    final signature = home.hasKey ? home.integrity.sign(body) : null;
    if (signature == null) return false;
    return writeWhole(home, home.gateFacts, {
      ...body,
      'hmac': signature,
    }, label: 'Gate results');
  }

  /// The results of the other PCs; none when there are none to trust.
  Map<String, DeviceFacts> load() {
    final file = home.gateFacts;
    if (!file.existsSync() || !home.hasKey) return {};
    final Object? body;
    try {
      body = pythonJsonDecodeBytes(file.readAsBytesSync());
    } on Exception catch (error) {
      home.warn('Gate results ${file.path} are unreadable ($error)');
      return {};
    }
    final devices = body is SignedRow && home.integrity.verify(body)
        ? body['devices']
        : null;
    if (devices is! Map<String, Object?>) {
      home.warn('Gate results ${file.path} fail their signature; ignored');
      return {};
    }
    return {
      for (final MapEntry(key: name, value: raw) in devices.entries)
        name: ?parse(raw, name),
    };
  }

  Iterable<Fact> _on(String gate, Day day) => [
    for (final facts in load().values)
      if (facts.day == day) ?facts.gates[gate],
  ];

  /// The most units that another PC counted on [day]. It is not the sum: two
  /// PCs that read one synced ledger both report it.
  int units(String gate, Day day) =>
      _on(gate, day).fold(0, (most, fact) => max(most, fact.answer));

  /// The larger share of [own] and what the other PCs signed for [day].
  Progress? betterProgress(String gate, Day day, Progress? own) {
    var best = own;
    for (final Fact(progress: plan) in _on(gate, day)) {
      if (plan == null) continue;
      if (best == null || plan.done * best.target > best.done * plan.target) {
        best = plan;
      }
    }
    return best;
  }

  /// The first day up to [day] on which [gate] paid, on any PC.
  ///
  /// The results of every day count here, as a first credit does not change.
  Day? earliestCredit(String gate, Day day, Day? own) {
    var first = own;
    for (final facts in load().values) {
      final there = facts.gates[gate]?.firstCredit;
      if (there == null || there > day) continue;
      if (first == null || there < first) first = there;
    }
    return first;
  }
}

DeviceFacts _device(Object? raw) => switch (raw) {
  {
    'kind': _kind,
    'day': final day,
    'gates': final Map<String, Object?> gates,
  } =>
    DeviceFacts(
      day: _date(day),
      gates: {
        for (final MapEntry(key: name, value: fact) in gates.entries)
          name: _fact(fact),
      },
    ),
  _ => throw const FormatException('not a $_kind document'),
};

Fact _fact(Object? raw) {
  if (raw is! Map<String, Object?>) {
    throw const FormatException('a gate is not an object');
  }
  final first = raw['first_credit'];
  final target = _count(raw['target']);
  return Fact(
    answer: _count(raw['answer']),
    firstCredit: first == null ? null : _date(first),
    progress: target == 0
        ? null
        : (done: min(_count(raw['done']), target), target: target),
  );
}

Day _date(Object? raw) =>
    (raw is String ? Day.tryParse(raw) : null) ??
    (throw const FormatException('not a date'));

int _count(Object? raw) => switch (raw) {
  // Python counts `true` as 1.
  true => 1,
  final int count when count > 0 => count,
  _ => 0,
};
