/// The last workout that the app on the phone wrote down.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/phone/adb.dart';
import 'package:screen_locker_pc/src/phone/lan.dart';

/// The app writes to the first of these that it may.
const _places = [
  '/sdcard/workout_result.json',
  '$_ownFolder/workout_result.json',
];
const _ownFolder =
    '/storage/emulated/0/Android/data/com.kuhy.workout_app/files';

/// A workout as the app writes it.
typedef PhoneWorkout = Map<String, Object?>;

/// Gets it by cable or through the network.
class PhoneFiles {
  /// Creates it.
  const new(this.home, this.adb, this.lan, {this.port = 8765});

  /// The day and the warnings.
  final LockerHome home;

  /// The phone over adb.
  final Adb adb;

  /// The phone in the network.
  final Lan lan;

  /// Where the app listens.
  final int port;

  /// The workout of today over adb, or else the first one that can be read: an
  /// old file may lie in one of the places.
  Future<PhoneWorkout?> pull() async {
    final folder = Directory.systemTemp.createTempSync('workout');
    PhoneWorkout? first;
    try {
      for (final place in _places) {
        final file = File('${folder.path}/workout.json');
        if (await adb(['pull', place, file.path]) == null) continue;
        final workout = _read(place, file.readAsBytesSync);
        if (workout?['date'] == '${home.today()}') return workout;
        first ??= workout;
      }
      return first;
    } finally {
      folder.deleteSync(recursive: true);
    }
  }

  /// The workout that the app serves in the network.
  Future<PhoneWorkout?> fetch() async {
    final hosts = await lan.listening(
      port,
      limit: const Duration(milliseconds: 300),
    );
    if (hosts.isEmpty) return null;
    final url = Uri.http('${hosts.first}:$port', '/workout');
    const limit = Duration(seconds: 5);
    final client = HttpClient()..connectionTimeout = limit;
    try {
      final request = await client.getUrl(url).timeout(limit);
      final answer = await request.close().timeout(limit);
      if (answer.statusCode != HttpStatus.ok) return null;
      final text = await utf8.decodeStream(answer).timeout(limit);
      return _read('$url', () => utf8.encode(text));
    } on Exception catch (error) {
      home.warn('The phone did not send its workout from $url: $error');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  PhoneWorkout? _read(String place, List<int> Function() bytes) {
    try {
      final read = pythonJsonDecodeBytes(bytes());
      if (read is PhoneWorkout) return read;
      home.warn('The workout at $place is not an object');
    } on Exception catch (error) {
      home.warn('The workout at $place cannot be read: $error');
    }
    return null;
  }
}
