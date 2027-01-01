import 'dart:async';
import 'dart:io';

import 'package:screen_locker_pc/src/checks/armed.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/checks/post_sync.dart';
import 'package:screen_locker_pc/src/checks/run_inbox.dart';
import 'package:screen_locker_pc/src/checks/watch_runs.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

/// A systemd that says what a test wants.
class _Systemd {
  /// By the first words that fit; else it says `active`.
  final Map<String, CommandResult> answers = {};
  final List<String> asked = [];

  Future<CommandResult> run(
    List<String> command, {
    Duration limit = Duration.zero,
  }) async {
    final text = command.join(' ');
    asked.add(text);
    for (final MapEntry(:key, :value) in answers.entries) {
      if (text.contains(key)) return value;
    }
    if (text.contains('list-timers')) {
      return (code: 0, out: requiredTimers.join('\n'), err: '');
    }
    final word = text.contains('is-enabled') ? 'enabled' : 'active';
    return (code: 0, out: '$word\n', err: '');
  }
}

const CommandResult _no = (code: 3, out: 'inactive\n', err: '');

void main() {
  const homes = TwinHomes.new;

  /// A server that answers each request with [status], and the login for it.
  Future<(TwinHomes, _Systemd)> inbox(int status) async {
    final pc = homes();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      final login = request.headers.value('authorization');
      request.response.statusCode =
          request.uri.path == '/RunnerUp/' && login == 'Basic bWU6cGFzcw=='
          ? status
          : 404;
      unawaited(request.response.close());
    });
    pc.seed(
      '.config/dufs/logins/workout_app.env',
      'DUFS_URL=http://127.0.0.1:${server.port}/\nDUFS_USER=me\n'
          'DUFS_PASSWORD = pass\n',
    );
    return (pc, _Systemd());
  }

  Future<(int, List<String>)> check(
    TwinHomes homes,
    _Systemd systemd, {
    bool isQuiet = true,
    bool canAsk = true,
  }) async {
    final said = <String>[];
    final code = await PostSync(
      homes.ours,
      run: systemd.run,
      complain: said.add,
      canAsk: canAsk,
    ).check(isQuiet: isQuiet);
    return (code, said);
  }

  group('after a sync', () {
    test('nothing is said when all is well, unless he asks', () async {
      final (pc, systemd) = await inbox(207);
      final (quiet, nothing) = await check(pc, systemd);
      expect((quiet, nothing.length), (0, 0));
      final (code, said) = await check(pc, systemd, isQuiet: false);
      expect(code, 0);
      expect(said, contains('Screen locker enforcement is armed.'));
      expect(said.last, startsWith('OK: $inboxUnit is active'));
    });

    test('a timer that is off is told, and the inbox still checked', () async {
      final (pc, systemd) = await inbox(503);
      systemd.answers['is-enabled ${requiredTimers.first}'] = (
        code: 1,
        out: 'disabled\n',
        err: '',
      );
      final (code, said) = await check(pc, systemd);
      expect(code, 1);
      expect(said.first, contains('NOT armed'));
      expect(said.join(), contains('enable --now ${requiredTimers.first}'));
      expect(said.last, contains('Caddy cannot reach dufs (HTTP 503)'));
      expect(systemd.asked.last, startsWith('notify-send'));
      expect(pc.warnings.last, endsWith('enforcement armed, run inbox'));
    });

    test('a PC without systemctl never passes', () async {
      final (pc, systemd) = await inbox(200);
      final (code, said) = await check(pc, systemd, canAsk: false);
      expect(code, 1);
      expect(said.single, contains('did NOT pass'));
    });

    test('each broken inbox has its reason', () async {
      for (final (status, why) in [
        (401, 'login was rejected'),
        (404, 'unexpected HTTP 404'),
      ]) {
        final (pc, systemd) = await inbox(status);
        final state = await RunInbox(pc.ours, systemd.run).state();
        expect(state.problems.single, contains(why));
      }
      final (pc, systemd) = await inbox(200);
      systemd.answers['is-active $inboxUnit'] = _no;
      pc.seed('.config/dufs/logins/workout_app.env', 'DUFS_USER=me\n');
      final state = await RunInbox(pc.ours, systemd.run).state();
      expect(state.problems, [
        contains('is inactive'),
        contains('lacks DUFS_URL, DUFS_PASSWORD'),
      ]);
    });

    test('a PC that takes no files has nothing to check', () async {
      final systemd = _Systemd()
        ..answers['LoadState'] = (code: 0, out: 'not-found\n', err: '');
      final state = await RunInbox(homes().ours, systemd.run).state();
      expect(state.isHere, isFalse);
      expect(state.problems, isEmpty);
    });
  });

  group('a run that arrives', () {
    TwinHomes withFolder() =>
        homes()..seed('data/cloud/RunnerUp/processed/old.tcx', 'x');

    test('starts a sync, and again if one was under way', () async {
      final pc = withFolder();
      final systemd = _Systemd()..answers['is-active'] = _no;
      Stream<String> names(Directory _) async* {
        yield 'note.txt';
        yield '.hidden.tcx';
        yield 'old.tcx';
        yield 'old.tcx';
        yield 'new.tcx';
        systemd.answers['is-active'] = (code: 3, out: 'activating', err: '');
        yield 'late.tcx';
      }

      expect(await WatchRuns(pc.ours, systemd.run, watch: names).watchAll(), 1);
      const start = 'systemctl --user start workout-sync.service';
      expect(systemd.asked.where((text) => text == start), hasLength(3));
      expect(pc.told.where((text) => text.contains('old.tcx')), hasLength(1));
      expect(pc.warnings.single, contains('ended'));
    });

    test('is seen when it is moved in or written to its end', () async {
      final folder = withFolder().ours.runExports.first;
      final seen = finishedFiles(folder).take(2).toList();
      // inotifywait says nothing when it is ready.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      File('${folder.parent.path}/a.tcx')
        ..writeAsStringSync('x')
        ..renameSync('${folder.path}/a.tcx');
      File('${folder.path}/b.tcx').writeAsStringSync('x');
      expect(await seen, ['a.tcx', 'b.tcx']);
    });

    test('without the folder it says so', () async {
      final pc = homes();
      expect(await WatchRuns(pc.ours, _Systemd().run).watchAll(), 1);
      expect(pc.warnings.single, contains('does not exist'));
    });
  });
}
