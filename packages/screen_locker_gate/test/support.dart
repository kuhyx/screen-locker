/// A lock without a screen, a phone, a network or a home of its own.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// 2027-01-08 at 15:45, a Friday: the lock comes.
final DateTime kFriday = DateTime(2027, 1, 8, 15, 45);

/// 2027-01-06 at 15:45, a Wednesday: a workout is only offered.
final DateTime kWednesday = DateTime(2027, 1, 6, 15, 45);

/// A monitor of this size at [left].
Monitor monitorOf(int width, int height, {int left = 0}) => (
  name: '$width',
  area: (left: left, top: 0, width: width, height: height),
  primary: left == 0,
);

/// Says yes to all.
class FakeScreen implements XScreen {
  /// The monitors.
  List<Monitor> on = [monitorOf(1366, 768)];

  /// What was asked, in order.
  final asked = <String>[];

  /// Where the window went when it was not over all.
  Area? cornered;

  /// Whether the lock has the keys and the mouse.
  bool held = false;

  @override
  List<Monitor>? monitors() => on;

  @override
  void cover({required bool raise}) => asked.add('cover');

  @override
  void raise() => asked.add('raise');

  @override
  bool grab() {
    asked.add('grab');
    return held = true;
  }

  @override
  void ungrab() {
    asked.add('ungrab');
    held = false;
  }

  @override
  void focus() => asked.add('focus');

  @override
  List<String> raisePrompts() => const [];

  @override
  void corner(Area area) {
    asked.add('corner');
    cornered = area;
  }

  @override
  void hide() => asked.add('hide');
}

/// The consoles, which only write down what was asked.
VtSwitch quietVt(List<String> asked) => VtSwitch(
  run: (program, args) async {
    asked.add(program);
    return 'options:       srvrkeys:none\n';
  },
  devices: () => 'keyboard',
  warn: asked.add,
);

/// The home folder of one test, and what the checks of it answer.
class LockBench {
  /// A home without workouts, at [now].
  new({DateTime? now}) : now = now ?? kFriday {
    addTearDown(() => _root.deleteSync(recursive: true));
    File('${_root.path}/hmac.key').writeAsStringSync('a key of the tests\n');
    config.writeAsStringSync(
      'MON_WED_MINUTES=1200\nTHU_SUN_MINUTES=1200\nMORNING_END_MINUTES=300\n',
    );
  }

  /// The time; it stands.
  final DateTime now;

  final Directory _root = Directory.systemTemp.createTempSync('lock_gate');

  /// What was warned of.
  final warnings = <String>[];

  /// The programs that were started, each with its words.
  final commands = <List<String>>[];

  /// What the jobs did, in order.
  final done = <String>[];

  /// The answers of the phone, in order; the last one stays.
  List<Check> phone = [(status: CheckStatus.noPhone, message: 'no phone')];

  /// The answer of the runs.
  Check run = (status: CheckStatus.notVerified, message: 'no run');

  /// The answer to a sick day.
  MarkResult sick = (ok: true, message: 'Get well soon.');

  /// Whether the sick day switches this lock off.
  bool isOff = true;

  /// Why a workout does not fit on its day.
  String? problem;

  /// What a payment does first.
  void Function()? onPay;

  /// The weather.
  double? celsius;

  /// The folder of the claims.
  late final Directory runtime = Directory('${_root.path}/run')..createSync();

  /// The shutdown.
  late final File config = File('${_root.path}/shutdown.conf');

  /// The files.
  late final LockerHome home = LockerHome(
    _root.path,
    code: '${_root.path}/code',
    clock: () => now,
    warn: warnings.add,
    tell: warnings.add,
    keyFile: File('${_root.path}/hmac.key'),
  );

  /// The app.
  late final LockerParts parts = LockerParts(
    home,
    run: _command,
    config: ShutdownConfig(home, run: _command, file: config),
    focus: (_) => null,
    cs2: (_) => null,
    ask: () async => throw StateError('no network here'),
    inputs: DecisionInputs(home, lockdownStamp: File('${_root.path}/stamp')),
  );

  Future<({int? code, String out, String err})> _command(
    List<String> command, {
    Duration limit = Duration.zero,
  }) async {
    commands.add(command);
    return (code: 0, out: '', err: '');
  }

  /// The steps before the decision.
  LadderJobs ladder(Future<bool?> Function(double celsius) offer) => LadderJobs(
    ingest: () async => done.add('ingest'),
    backfill: () async => done.add('backfill'),
    upgrade: () async => false,
    temperature: (_) async => (celsius: celsius, timedOut: false),
    offerHeatSkip: offer,
  );

  /// What the lock asks for.
  late final FlowJobs flow = FlowJobs(
    checkPhone: () async {
      done.add('phone');
      return phone.length > 1 ? phone.removeAt(0) : phone.single;
    },
    checkRun: () async {
      done.add('run');
      return run;
    },
    pay: (data) async {
      done.add('pay ${data['type']}');
      onPay?.call();
      return await parts.credit.add(data);
    },
    findings: () async => const [],
    problemOn: (_) async => problem,
    plan: (_, day) async {
      done.add('plan $day');
      return (isPlanned: problem == null, id: '1', reason: problem ?? 'ok');
    },
    markSick: () async {
      done.add('sick');
      return sick;
    },
    raiseIfSick: () async => done.add('raise'),
    isWorkoutOff: () async => isOff,
    pushSick: () async => done.add('push'),
  );

  /// Writes a file of the state, signed.
  void seedSigned(File file, Map<String, Object?> json) => file
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({...json, 'hmac': home.integrity.sign(json)}),
    );

  /// The log gets a workout of today, as the phone or a terminal writes it.
  void workOut({bool isSigned = true}) {
    final entry = {
      'timestamp': now.toUtc().toIso8601String(),
      'workout_data': {'type': 'phone_verified', 'source': 'elsewhere'},
    };
    home.log
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          '${home.today()}': [
            {
              ...entry,
              'hmac': isSigned ? home.integrity.sign(entry) : 'forged',
            },
          ],
        }),
      );
  }

  /// A test hold begins.
  void hold() {
    String at(Duration from) =>
        now.add(from).toIso8601String().substring(0, 16);
    File('${home.home}/.local/share/holds/holds.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({
          'holds': [
            {
              'id': 'test',
              'start': at(const Duration(minutes: -5)),
              'end': at(const Duration(hours: 1)),
              'reason': 'a test',
              'created': at(const Duration(days: -2)),
            },
          ],
        }),
      );
  }

  /// The alarm signs the skip of this morning.
  void signMorning() => seedSigned(home.morningSession, {
    'date': '${home.today()}',
    'outcome': 'completed',
    'workout_exempt_until': now
        .add(const Duration(hours: 1))
        .toUtc()
        .toIso8601String(),
  });

  /// The reasons of all decisions so far.
  List<Object?> get reasons => [
    if (home.decisions.existsSync())
      for (final text in home.decisions.readAsLinesSync())
        (jsonDecode(text) as Map<String, Object?>)['reason'],
  ];
}

/// Loads the fonts that the lock has on the PC, as the sizes depend on them.
Future<void> loadFonts() async {
  for (final family in ['Arial', 'DejaVu Sans', 'DejaVu Sans Mono']) {
    final found = Process.runSync('fc-match', ['-f', '%{file}', family]);
    final bytes = File(found.stdout as String).readAsBytesSync();
    await (FontLoader(
      family,
    )..addFont(Future.syncValue(ByteData.sublistView(bytes)))).load();
  }
}
