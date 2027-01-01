/// Made-up runs and walks, as the phone exports them.
library;

import 'dart:math';

const _schema = 'http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2';
const _head = '<TrainingCenterDatabase xmlns="$_schema"><Activities>';
const _lap = '<Lap><DistanceMeters>100</DistanceMeters><Track>';

/// An export that starts at [start] and lasts about [minutes]; with pauses,
/// dropouts, a ride by car and jumps of the GPS, as [random] has it.
String madeUpTcx(Random random, DateTime start, int minutes) {
  final sport = ['Running', 'Walking', 'Other', 'Biking'][random.nextInt(4)];
  final text = StringBuffer(
    '$_head<Activity Sport="$sport"><Id>${start.toIso8601String()}</Id>$_lap',
  );
  var (at, metres) = (0.0, 0.0);
  final pace = 0.3 + random.nextDouble() * 3;
  while (at < minutes * 60) {
    final odd = random.nextInt(60);
    final step = odd == 0
        ? 20.0 + random.nextInt(120)
        : 1.0 + random.nextInt(4) + (random.nextInt(9) == 0 ? 0.25 : 0);
    at += step;
    metres += switch (odd) {
      1 => 200,
      2 => -3,
      < 12 => 0,
      _ => step * pace * (0.5 + random.nextDouble()),
    };
    final time = start
        .add(Duration(microseconds: (at * 1e6).round()))
        .toIso8601String();
    text.write('<Trackpoint><Time>$time</Time>');
    if (random.nextInt(20) != 0) {
      text.write('<DistanceMeters>$metres</DistanceMeters>');
    }
    text.write('</Trackpoint>');
  }
  text.write('</Track></Lap></Activity></Activities></TrainingCenterDatabase>');
  return '$text';
}

/// An export of a run of 40 minutes and 6 km, without a stop.
String steadyRun(DateTime start) {
  String time(int second) =>
      start.add(Duration(seconds: second)).toIso8601String();
  final text = StringBuffer(
    '$_head<Activity Sport="Running"><Id>${time(0)}</Id>$_lap',
  );
  for (var second = 0; second <= 2400; second += 5) {
    text
      ..write('<Trackpoint><Time>${time(second)}</Time>')
      ..write('<DistanceMeters>${second * 2.5}</DistanceMeters></Trackpoint>');
  }
  text.write('</Track></Lap></Activity></Activities></TrainingCenterDatabase>');
  return '$text';
}
