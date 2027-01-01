import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:screen_locker_pc/src/checks/command.dart';
import 'package:screen_locker_pc/src/phone/adb.dart';
import 'package:screen_locker_pc/src/phone/clock_check.dart';
import 'package:screen_locker_pc/src/phone/lan.dart';
import 'package:screen_locker_pc/src/phone/phone_check.dart';
import 'package:screen_locker_pc/src/phone/phone_files.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

/// Both sides run this as `adb`; what it was asked lands in `asked`.
const _adb = r'''
#!/bin/sh
dir=$(dirname "$0")
echo "$1 $2 $3 $4" | sed 's#/tmp/.*##; s#/var/.*##; s#/dev/shm/.*##' >> "$dir/asked"
[ "$1" = -s ] && shift 2
case "$1" in
  devices) cat "$dir/devices" ;;
  pull) cp "$dir/$(echo "$2" | cut -d/ -f2)" "$3" 2>/dev/null ;;
  connect) cat "$dir/connect"; cp "$dir/devices_after" "$dir/devices" ;;
esac
''';

const _python = '''
import shutil
shutil.which = lambda name: str(_home / name)
from screen_locker import _phone_verification as _pv
case = json.loads((_home / 'case.json').read_text())
_pv.check_clock_skew = lambda: (True, '')
_pv.pull_synced_workout = lambda: (case['synced'], case['error'])
class App(_pv.PhoneVerificationMixin):
    def _try_wireless_reconnect(self):
        return self._try_adb_connect('10.0.0.7:5555') and self._has_adb_device()
    def _fetch_http_workout(self): return case['http']
app = App()
out([app._try_fill_stronglifts_for_week(LOG), *app._verify_phone_workout()])
''';

const _none = 'List of devices attached\n\n';
const _cable = 'List of devices attached\nABC123\tdevice\n\n';
const _wifi =
    'List of devices attached\nABC123\tdevice\n10.0.0.7:5555\tdevice\n\n';
const _offline = 'List of devices attached\n10.0.0.7:5555\toffline\n\n';

Map<String, Object?> _workout(
  String date, {
  Object? seconds = 2400,
  Object? exercises = const ['Row'],
  Object? succeeded = true,
}) => {
  'date': date,
  'exercises': exercises,
  'duration_seconds': seconds,
  'succeeded': succeeded,
};

PhoneCheck _checkOf(TwinHomes homes, Map<String, Object?> made) {
  final home = homes.ours;
  final commands = commandsOf(home);
  Future<CommandResult> run(
    List<String> command, {
    Duration limit = const Duration(seconds: 10),
  }) async => command.first == 'ip'
      ? (code: 0, out: '8.8.8.8 via 10.0.0.1 dev x src 10.0.0.2 uid 1', err: '')
      : await commands(['${home.home}/adb', ...command.skip(1)], limit: limit);
  final lan = Lan(
    run,
    at: (host, port, _) async => host == '10.0.0.7' && port == 5555,
  );
  return PhoneCheck(
    home,
    ClockCheck(home, () async => 1),
    _Files(home, Adb(run, lan), lan, made['http'] as PhoneWorkout?),
    synced: () async => (
      workout: made['synced'] as PhoneWorkout?,
      error: made['error'] as String?,
    ),
  );
}

class _Files extends PhoneFiles {
  const new(super.home, super.adb, super.lan, this.served);

  final PhoneWorkout? served;

  @override
  Future<PhoneWorkout?> fetch() async => served;
}

void main() {
  const today = '2027-01-01';
  final good = _workout(today);
  final cases = <String, Map<String, Object?>>{
    'nothing anywhere': {},
    'the sync has it': {'synced': good},
    'the sync is old, the phone is not': {
      'synced': _workout('2026-12-28'),
      'devices': _cable,
      'sdcard': good,
    },
    'an old file in the first place': {
      'devices': _wifi,
      'sdcard': _workout('2026-12-29'),
      'storage': good,
    },
    'only a day of this week': {
      'devices': _cable,
      'storage': _workout('2026-12-30', seconds: 1501, succeeded: false),
    },
    'a day of last week': {'devices': _cable, 'sdcard': _workout('2026-12-27')},
    'tomorrow': {'devices': _cable, 'sdcard': _workout('2027-01-02')},
    'a broken file': {'devices': _cable, 'sdcard': '{"date"', 'http': good},
    'too short': {'http': _workout(today, seconds: 1499)},
    'no exercises': {'http': _workout(today, exercises: <Object>[])},
    'no date': {
      'devices': _cable,
      'sdcard': {'exercises': <Object>[]},
    },
    'the sync is broken': {'error': 'no network'},
    'the sync is broken and the phone is old': {
      'error': 'no network',
      'http': _workout('2026-12-31'),
    },
    'connected, but without the app': {'devices': _cable},
    'comes back over wifi': {
      'devices': _offline,
      'connect': 'connected to 10.0.0.7:5555',
      'devices_after': _wifi,
      'sdcard': good,
    },
    'does not come back': {
      'devices': _offline,
      'connect': 'failed to connect to 10.0.0.7:5555',
      'devices_after': _wifi,
    },
  };
  for (final MapEntry(key: name, value: made) in cases.entries) {
    test('$name: as in Python', () async {
      final homes = TwinHomes()
        ..seed('adb', _adb.trimLeft())
        ..seed('devices', _none)
        ..seed('case.json', {
          for (final key in ['synced', 'error', 'http']) key: made[key],
        });
      for (final key in [
        'devices',
        'connect',
        'devices_after',
        'sdcard',
        'storage',
      ]) {
        if (made[key] != null) homes.seed(key, made[key]);
      }
      for (final home in [homes.ours.home, homes.theirs]) {
        Process.runSync('chmod', ['+x', '$home/adb']);
      }
      final theirs = homes.python(_python);
      final check = _checkOf(homes, made);
      final filled = await check.fillWeek();
      final (:status, :message) = await check.today();
      expect([if (filled) 1 else 0, status.code, message], theirs);
      homes.expectSame('asked');
      if (filled) homes.expectSame('code/log.json');
    });
  }

  test('a wrong clock counts for nothing', () async {
    final homes = TwinHomes();
    for (final offset in [300.0, 301.0, -5000.4, -299.0, 0.0]) {
      final theirs = homes.python('''
from screen_locker import _time_check
_time_check._query_ntp_offset = lambda: $offset
ok, text = _time_check.check_clock_skew()
out(None if ok else text)
''');
      final clock = ClockCheck(homes.ours, () async => offset);
      expect(await clock.problem(), theirs);
    }
  });

  test(
    'a time server is asked, and one that is silent is not waited for',
    () async {
      final homes = TwinHomes();
      final server = await RawDatagramSocket.bind('127.0.0.1', 0);
      addTearDown(server.close);
      var isSilent = false;
      server.listen((_) {
        final asked = server.receive();
        if (asked == null || isSilent) return;
        expect(asked.data, hasLength(48));
        final answer = ByteData(48)
          ..setUint32(40, kTwinNow.floor() + 2208988800 + 400)
          ..setUint32(44, 0x40000000);
        server.send(answer.buffer.asUint8List(), asked.address, asked.port);
      });
      Future<double?> ask() => askNtp(
        homes.ours,
        server: '127.0.0.1',
        port: server.port,
        limit: const Duration(milliseconds: 300),
      );
      expect(await ask(), closeTo(400, 1e-3));
      isSilent = true;
      expect(await ask(), isNull);
      expect(homes.warnings.single, contains('not checked'));
    },
  );

  test('the workout that the app serves is read', () async {
    final homes = TwinHomes();
    final server = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => server.close(force: true));
    var (code, body) = (200, jsonEncode(good));
    server.listen((request) async {
      expect(request.uri.path, '/workout');
      request.response
        ..statusCode = code
        ..write(body);
      await request.response.close();
    });
    Future<CommandResult> ip(List<String> _, {Duration? limit}) async =>
        (code: 0, out: 'src 127.0.0.5', err: '');
    final lan = Lan(
      ip,
      at: (host, port, limit) async =>
          host == '127.0.0.1' &&
          await knocking(homes.warnings.add)(host, port, limit),
    );
    final files = PhoneFiles(homes.ours, Adb(ip, lan), lan, port: server.port);
    expect(await files.fetch(), good);
    (code, body) = (200, '[1]');
    expect(await files.fetch(), isNull);
    (code, body) = (500, '{}');
    expect(await files.fetch(), isNull);
    await server.close(force: true);
    expect(await files.fetch(), isNull);
    expect(homes.warnings, hasLength(1));
  });
}
