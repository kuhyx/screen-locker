/// Whether the runs of the phone can reach this PC at all.
///
/// The phone keeps a run that it cannot send and tries again, and the PC sees
/// nothing: a walk would earn nothing, and nobody would know.
library;

import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// The unit of the system that takes the files of the phone.
const inboxUnit = 'dufs.service';

const _limit = Duration(seconds: 10);

const _needed = ['DUFS_URL', 'DUFS_USER', 'DUFS_PASSWORD'];

/// What the checks found; [isHere] is false on a PC that takes no files.
typedef InboxState = ({bool isHere, List<String> problems});

/// Checks the way of a run.
class RunInbox {
  /// Asks systemd through [run].
  const new(this.home, this.run);

  /// The folders and the warnings.
  final LockerHome home;

  /// Runs `systemctl`.
  final RunCommand run;

  /// The login that the phone sends its files with.
  File get login => File('${home.settings.path}/dufs/logins/workout_app.env');

  /// Does all checks. Only one PC takes the files; on another there is nothing
  /// to check.
  Future<InboxState> state() async {
    if (!await _isHere()) return (isHere: false, problems: const <String>[]);
    return (
      isHere: true,
      problems: [?await serviceProblem(), ?await routeProblem()],
    );
  }

  /// The unit or the login is enough, so a PC that lost one still reports it.
  Future<bool> _isHere() async {
    if (login.existsSync()) return true;
    final answer = await run([
      ...['systemctl', 'show', '--property=LoadState', '--value', inboxUnit],
    ], limit: _limit);
    return answer.out.trim() != 'not-found';
  }

  /// Why the unit does not run, or null. No answer is a problem too.
  Future<String?> serviceProblem() async {
    final answer = await run([
      'systemctl',
      'is-active',
      inboxUnit,
    ], limit: _limit);
    if (answer.code == null) return 'could not check $inboxUnit: ${answer.err}';
    final said = answer.out.trim();
    if (said == 'active') return null;
    return '$inboxUnit is ${said.isEmpty ? 'unknown' : said} -- start it: '
        'sudo systemctl start $inboxUnit';
  }

  /// Asks for the folder at the address that the phone uses, with its login: so
  /// the name, the router, the certificate and both servers are checked.
  Future<String?> routeProblem() async {
    final Map<String, String> given;
    try {
      given = _read();
    } on FileSystemException catch (error) {
      home.warn('Cannot read ${login.path}: $error');
      return "cannot read the phone's upload login ${login.path} "
          '(${error.osError?.message ?? error.message}) -- route not checked';
    }
    final missing = _needed.where((key) => (given[key] ?? '').isEmpty);
    if (missing.isNotEmpty) {
      return '${login.path} lacks ${missing.join(', ')} -- route not checked';
    }
    String bare(String text) => text.replaceFirst(RegExp(r'/+$'), '');
    final url =
        '${bare(given['DUFS_URL']!)}'
        '${bare(given['DUFS_PATH'] ?? '/RunnerUp')}/';
    final int status;
    try {
      status = await _head(
        Uri.parse(url),
        '${given['DUFS_USER']}:${given['DUFS_PASSWORD']}',
      );
    } on TlsException catch (error) {
      home.warn('TLS failed for $url: $error');
      return "$url: TLS failed (${error.message}) -- check Caddy's certificate";
    } on Exception catch (error) {
      home.warn('Could not reach $url: $error');
      if (error is SocketException &&
          error.message.startsWith('Failed host lookup')) {
        return '$url: DNS lookup failed (${error.message}) -- is DuckDNS up to '
            'date?';
      }
      return "$url: unreachable ($error) -- check the router's port forward "
          'and that Caddy is running';
    }
    return switch (status) {
      200 || 207 => null,
      401 || 403 =>
        "$url: the phone's login was rejected (HTTP $status) -- re-run "
            'provision_run_upload.sh',
      502 || 503 || 504 => '$url: Caddy cannot reach dufs (HTTP $status)',
      _ => '$url: unexpected HTTP $status',
    };
  }

  /// The `KEY=value` lines of the login. Nothing in it is run.
  Map<String, String> _read() => {
    for (final line in const LineSplitter().convert(login.readAsStringSync()))
      if (line.indexOf('=') case final cut when cut > 0)
        pythonStrip(line.substring(0, cut)): pythonStrip(
          line.substring(cut + 1),
        ),
  };

  static Future<int> _head(Uri url, String login) async {
    final client = HttpClient()..connectionTimeout = _limit;
    try {
      final request = await client.headUrl(url);
      request
        ..followRedirects = false
        ..headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode(login))}',
        );
      final answer = await request.close().timeout(_limit);
      return answer.statusCode;
    } finally {
      client.close(force: true);
    }
  }
}
