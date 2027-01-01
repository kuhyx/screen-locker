/// Reads one exported run or walk (a TCX file) from its track.
library;

import 'dart:io';
import 'dart:math';

import 'package:gatelock/gatelock.dart' show GateLog;
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:xml/xml.dart';

/// Below this he stands still, in metres a second.
const _slowest = 0.5;

/// Above this he sits in a car or a train: 25 km/h.
const double _fastest = 25 / 3.6;

/// Without a signal for longer than [_gap] seconds only this counts as moving.
const _slowestBlind = 1.0;
const _gap = 30;

/// One second of GPS jumps about, so the speed is that of this many seconds.
const _window = 10;

const _walking = 'Walking';

/// The sports as an export names them. They are not the labels of a message.
const Map<String, int> _sports = {
  'Running': 0,
  'Cycling': 1,
  'Other': 2,
  'Orienteering': 3,
  _walking: 4,
  'Skiing': 5,
  'Swimming': 6,
  'Stationary Bike': 7,
};

/// A place on the track: when, and how many metres since the start.
typedef _Point = ({double at, double metres});

/// The activity in [file]; null, with a warning, when it cannot be read. It
/// counts for nothing then.
Activity? readTcx(File file, {required GateLog warn}) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(file.readAsStringSync());
  } on Exception catch (error) {
    warn('The run in ${file.path} cannot be read ($error): it does not count');
    return null;
  }
  final activity = document.findAllElements('Activity').firstOrNull;
  if (activity == null) {
    warn('There is no activity in ${file.path}: it does not count');
    return null;
  }
  final sport = activity.getAttribute('Sport') ?? '';
  final points = _pointsOf(activity, file, warn);
  final (:metres, :moving) = _sum(points);
  return Activity(
    id: activity.getElement('Id')?.innerText,
    metres: metres,
    movingSeconds: moving,
    endedAt: points.lastOrNull?.at,
    walking: sport == _walking || file.path.endsWith('_$_walking.tcx'),
    sport: _sports[sport] ?? -1,
  );
}

List<_Point> _pointsOf(XmlElement activity, File file, GateLog warn) {
  final points = <_Point>[];
  var broken = 0;
  for (final point in activity.findAllElements('Trackpoint')) {
    final time = point.getElement('Time')?.innerText ?? '';
    final distance = point.getElement('DistanceMeters')?.innerText ?? '';
    // A point without a place is usual: the phone had no signal yet.
    if (time.isEmpty || distance.isEmpty) continue;
    final (at, metres) = (pythonInstantOf(time), pythonFloatOf(distance));
    if (at == null || metres == null) {
      broken++;
    } else {
      points.add((at: secondsOf(at), metres: metres));
    }
  }
  if (broken > 0) warn('$broken points of ${file.path} cannot be read');
  return points..sort((a, b) {
    final byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.metres.compareTo(b.metres);
  });
}

({double metres, double moving}) _sum(List<_Point> points) {
  var (metres, moving) = (0.0, 0.0);
  for (final (:seconds, :travelled) in _pieces(points)) {
    if (seconds <= 0) continue;
    final speed = travelled / seconds;
    if (speed > _fastest) continue;
    metres += max(travelled, 0);
    if (speed >= (seconds <= _gap ? _slowest : _slowestBlind)) {
      moving += seconds;
    }
  }
  return (metres: metres, moving: moving);
}

/// The track in pieces of [_window] seconds or more, and the rest of it.
Iterable<({double seconds, double travelled})> _pieces(
  List<_Point> points,
) sync* {
  var from = 0;
  for (var to = 1; to < points.length; to++) {
    final seconds = points[to].at - points[from].at;
    if (seconds < _window && to < points.length - 1) continue;
    yield (
      seconds: seconds,
      travelled: points[to].metres - points[from].metres,
    );
    from = to;
  }
}
