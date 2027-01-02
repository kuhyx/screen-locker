/// Both versions of the lock on a real X server that nobody sees.
///
/// Usage: `scripts/verify_nested.sh [WORD]`; with a word, only the cases that
/// have it in their name.
///
/// A widget test cannot say that the lock holds the keyboard and the mouse, or
/// that one that dies gives them back. Each case starts the real program, with
/// a screen, a home folder, system files and a lock queue of its own, so the
/// screen and the workouts of whoever runs it are never touched.
///
/// Nearly all of a case is a wait for a screen. So they run side by side, and
/// a case waits for nothing that cannot come: not for a lock that has ended,
/// and not for long once a check has failed.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:gatelock_window/nested.dart';

import 'src/gate_run.dart';

/// Longer than a lock needs to take back what it lost.
const _settle = Duration(seconds: 4);

/// How long a check waits, and how long it does after one that failed.
const (Duration, Duration) _patience = (
  Duration(seconds: 40),
  Duration(seconds: 1),
);

/// How many cases run at once.
final int _wide = max(2, min(8, Platform.numberOfProcessors ~/ 2));

class _Case {
  new(this.screen, this.home, this.shots);

  final HiddenScreen screen;
  final LockHome home;
  final Directory shots;
  final List<LockRun> runs = [];

  /// What it says. Cases run side by side, so each says it at its end.
  final List<String> said = [];
  int failed = 0;

  Future<LockRun> start(Kind kind, {String mode = '--production'}) async {
    final run = await home.start(kind, screen.display, mode: mode);
    runs.add(run);
    return run;
  }

  void check(String what, {required bool isTrue}) {
    said.add('  ${isTrue ? 'ok     ' : 'FAILED '} $what');
    if (!isTrue) failed++;
  }

  /// Whether [isTrue] comes; with [of], it comes only while that lock runs.
  Future<bool> comes(FutureOr<bool> Function() isTrue, {LockRun? of}) async {
    var came = false;
    await becomes(() async {
      // Asked first, so that the last look is after the end of the lock.
      final ended = !(of?.runs ?? true);
      came = await isTrue();
      return came || ended;
    }, limit: failed == 0 ? _patience.$1 : _patience.$2);
    return came;
  }

  Future<void> isLocked(LockRun run, [String when = 'at the start']) async {
    check(
      '$when: it covers the screen',
      isTrue: await comes(screen.isCovered, of: run),
    );
    check(
      '$when: it has the keys and the mouse',
      isTrue: await comes(() => screen.other.isHeld ?? false, of: run),
    );
    check(
      '$when: the consoles are off',
      isTrue: await comes(screen.consolesOff, of: run),
    );
    check('$when: it runs', isTrue: run.runs);
  }

  Future<void> isOpen({bool withConsoles = true}) async {
    check(
      'the keys and the mouse are free',
      isTrue: await comes(() => screen.other.isHeld == false),
    );
    check(
      'the screen is free',
      isTrue: await comes(() async => !await screen.isCovered()),
    );
    if (withConsoles) {
      check(
        'the consoles are back',
        isTrue: await comes(() async => !await screen.consolesOff()),
      );
    }
  }

  Future<void> endsWell(LockRun run) async {
    check('the lock ends', isTrue: await run.ends());
    check('its code is 0 (${run.code})', isTrue: run.code == 0);
    await isOpen();
  }

  Future<void> shot(String name) => Process.run('import', [
    '-display', screen.display, '-window', 'root', //
    '${shots.path}/$name.png',
  ]);
}

typedef _Body = Future<void> Function(_Case at, Kind kind);

Future<void> _trained(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  await Future<void>.delayed(_settle);
  await at.shot('${kind.name}-lock');
  await at.isLocked(run, 'without a workout');
  at.home.train();
  await at.endsWell(run);
  for (final one in Kind.values) {
    final next = await at.start(one);
    at
      ..check(
        '${one.name} does not lock again',
        isTrue: await next.ends(const Duration(seconds: 40)),
      )
      ..check('its code is 0 (${next.code})', isTrue: next.code == 0);
  }
}

Future<void> _broken(_Case at, Kind kind) async {
  at.home.log.writeAsStringSync('{"2027-01-');
  final run = await at.start(kind);
  await at.isLocked(run);
  at.home.log.deleteSync();
  Directory(at.home.log.path).createSync();
  await Future<void>.delayed(_settle);
  await at.isLocked(run, 'with a log that cannot be read');
  Directory(at.home.log.path).deleteSync();
  at.home.train();
  await at.endsWell(run);
}

/// Between two keys of a hand that is in a hurry.
const _hand = Duration(milliseconds: 400);

// The window under the lock has the focus, so a lock that only holds the keys
// gets none of them. The form says no to twenty minutes only when it has read
// all five fields.
Future<void> _typed(_Case at, Kind kind) async {
  Future<void> keys(List<String> args) =>
      Process.run('xdotool', args, environment: {'DISPLAY': at.screen.display});
  Future<void> tabs(int count) =>
      keys(['key', '--delay', '100', for (var i = 0; i < count; i++) 'Tab']);

  at.home.plugPhoneIn();
  final run = await at.start(kind);
  await at.isLocked(run);
  at.check(
    'it asks for a workout',
    isTrue: await at.comes(
      () => run.said.any((line) => line.contains('No workout (')),
      of: run,
    ),
  );
  await Future<void>.delayed(_settle);
  // From the new check over both sick buttons to the form.
  await tabs(3);
  await keys(['key', 'Return']);
  await Future<void>.delayed(_settle);
  for (final text in ['10:00', '10:20', 'hall', 'bus', '5']) {
    // The form writes a letter a moment after its key. A Tab at once, faster
    // than any hand, would leave the last one out.
    await keys(['type', '--delay', '60', text]);
    await Future<void>.delayed(_hand);
    await tabs(1);
    await Future<void>.delayed(_hand);
  }
  await at.shot('${kind.name}-typed');
  // Over the other fields and the way back to the main button.
  await tabs(16);
  await keys(['key', 'Return']);
  at.check(
    'the form has read what was typed',
    isTrue: await at.comes(
      () => run.said.any((line) => line.contains('(currently 20)')),
      of: run,
    ),
  );
  await at.isLocked(run, 'after a workout that is too short');
}

Future<void> _crash(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  await run.crash();
  at
    ..check('the lock ends', isTrue: await run.ends())
    ..check('its code says so (${run.code})', isTrue: run.code != 0);
  await at.isOpen(withConsoles: false);
  final next = await at.start(kind.twin);
  await at.isLocked(next, 'at the next tick');
  next.stop();
  at.check('the next one ends', isTrue: await next.ends());
  await at.isOpen();
}

Future<void> _stopped(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  run.stop();
  at.check('the lock ends', isTrue: await run.ends());
  await at.isOpen();
}

Future<void> _second(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  for (final one in Kind.values) {
    final second = await at.start(one);
    at
      ..check('${one.name} ends at once', isTrue: await second.ends())
      ..check('its code is 0 (${second.code})', isTrue: second.code == 0);
  }
  await at.isLocked(run, 'after both');
}

Future<void> _busy(_Case at, Kind kind) async {
  at.screen.other.take();
  final run = await at.start(kind);
  at.check(
    'it covers the screen',
    isTrue: await at.comes(at.screen.isCovered, of: run),
  );
  await Future<void>.delayed(_settle);
  at.screen.other.letGo();
  await at.isLocked(run, 'when the keys are free');
}

Future<void> _hold(_Case at, Kind kind) async {
  final run = await at.start(kind);
  await at.isLocked(run);
  String local(Duration from) => DateTime.now()
      .subtract(Duration(days: at.home.daysBack))
      .add(from)
      .toIso8601String()
      .substring(0, 16);
  File('${at.home.folder.path}/.local/share/holds/holds.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'holds': [
          {
            'id': 'nested',
            'start': local(const Duration(minutes: -5)),
            'end': local(const Duration(hours: 1)),
            'reason': 'a test',
            'created': local(const Duration(days: -2)),
          },
        ],
      }),
    );
  at.check(
    'the lock ends within its look',
    isTrue: await run.ends(const Duration(seconds: 40)),
  );
  await at.endsWell(run);
}

Future<void> _demo(_Case at, Kind kind) async {
  final run = await at.start(kind, mode: '--demo');
  at.check(
    'it covers the screen',
    isTrue: await at.comes(at.screen.isCovered, of: run),
  );
  await Future<void>.delayed(_settle);
  await at.shot('${kind.name}-demo');
  at.check('the consoles stay', isTrue: !await at.screen.consolesOff());
  await at.screen.click((1330, 24));
  await at.endsWell(run);
  final long = run.said.where((line) => line.contains('too tall'));
  at.check('all of it fits (${long.join(' ')})', isTrue: long.isEmpty);
}

Future<void> _relaxed(_Case at, Kind kind) async {
  final run = await at.start(kind);
  at.check(
    'it offers a workout',
    isTrue: await at.comes(
      () => run.said.any((line) => line.contains('reason=relaxed_day')),
      of: run,
    ),
  );
  await Future<void>.delayed(_settle);
  await at.shot('${kind.name}-relaxed');
  // Beside the small window: it must leave the rest of the screen alone.
  await at.screen.click((1120, 980));
  at
    ..check('it runs', isTrue: run.runs)
    ..check('the keys stay free', isTrue: at.screen.other.isHeld == false)
    ..check(
      'the rest of the screen stays free',
      isTrue: !await at.screen.isCovered(),
    );
  at.home.train();
  await at.endsWell(run);
}

/// Says what broke a case off, apart from its checks.
void warn(String why) => stderr.writeln(why);

/// The days that lock, and one that only offers.
const (int, int) _days = (DateTime.friday, DateTime.wednesday);

const List<(String, _Body, List<Kind>)> _cases = [
  // The longest one comes first, as the whole takes at least as long as it.
  // The Python one finds no `holds` package on this PC.
  ('hold: a hold opens it', _hold, [Kind.dart]),
  ('typed: the form reads what is typed', _typed, [Kind.dart]),
  ('trained: a signed workout opens it', _trained, Kind.values),
  ('crash: a dead lock frees all, the next tick locks', _crash, Kind.values),
  ('broken: a log that cannot be read keeps it', _broken, Kind.values),
  ('second: no second lock', _second, Kind.values),
  ('stopped: a stopped lock frees all', _stopped, Kind.values),
  ('busy: another program has the keys', _busy, Kind.values),
  ('demo: 1366 x 768 and its way out', _demo, [Kind.dart]),
  ('relaxed: a day that only offers', _relaxed, Kind.values),
];

/// Runs a case, and says how it went. Whether it holds.
Future<bool> _run(String title, _Body body, Kind kind, String built) async {
  final spent = Stopwatch()..start();
  final screen = title.contains(' demo')
      ? await HiddenScreen.start(width: 1366, height: 768)
      : await HiddenScreen.start();
  final shots = Directory('${Directory.systemTemp.path}/screen_locker_nested')
    ..createSync();
  final at = _Case(
    screen,
    LockHome(
      built,
      daysBack: daysBackTo(title.contains(' relaxed') ? _days.$2 : _days.$1),
    ),
    shots,
  );
  try {
    await body(at, kind);
  } on Object catch (error, trace) {
    // The other cases go on.
    warn('$title broke off: $error\n$trace');
    at.check('it goes through', isTrue: false);
  } finally {
    for (final run in at.runs) {
      if (run.runs) run.stop();
      await run.ends();
    }
    await screen.stop();
    at.home.folder.deleteSync(recursive: true);
  }
  stdout.writeln('$title (${spent.elapsed.inSeconds} s)');
  at.said.forEach(stdout.writeln);
  if (at.failed > 0) {
    for (final run in at.runs) {
      run.said.take(40).forEach(stdout.writeln);
    }
  }
  return at.failed == 0;
}

Future<void> main(List<String> args) async {
  final [built, ...words] = args;
  final left = [
    for (final (name, body, kinds) in _cases)
      for (final kind in kinds)
        if (words.every('${kind.name} $name'.contains))
          (title: '${kind.name} $name', body: body, kind: kind),
  ];
  final ran = left.length;
  var bad = 0;
  Future<void> work() async {
    while (left.isNotEmpty) {
      final (:title, :body, :kind) = left.removeAt(0);
      if (!await _run(title, body, kind, built)) bad++;
    }
  }

  await Future.wait([for (var i = 0; i < _wide; i++) work()]);
  stdout.writeln(bad == 0 ? 'all $ran cases hold' : '$bad of $ran cases fail');
  // A word that fits no case is a mistake too.
  exit(bad == 0 && ran > 0 ? 0 : 1);
}
