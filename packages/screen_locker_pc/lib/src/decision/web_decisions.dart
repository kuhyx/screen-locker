/// The decisions for the web page, with times in the zone of this PC.
///
/// The browser of the user hides its zone, so it shows each time as UTC.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/decision/trail.dart';
import 'package:screen_locker_pc/src/locker_home.dart';

/// How many the page gets.
const decisionLimit = 200;

const _months = [
  ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
  ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
];

/// The newest [limit] decisions, newest first; 0 means all.
Map<String, Object?> decisionsPayload(
  LockerHome home, {
  int limit = decisionLimit,
}) {
  final all = DecisionTrail(home).read();
  final tail = limit > 0 && all.length > limit
      ? all.sublist(all.length - limit)
      : all;
  String? local(Object? stamp) => _localStamp(home, stamp);
  return {
    'total': all.length,
    'returned': tail.length,
    'decisions': [
      for (final entry in tail.reversed)
        {
          ...entry,
          'local_time': ?local(entry['timestamp']),
          'local_last_time': ?local(entry['last_timestamp']),
        },
    ],
  };
}

String? _localStamp(LockerHome home, Object? stamp) {
  if (stamp is! String) return null;
  final moment = pythonInstantOf(stamp)?.toLocal();
  if (moment == null) {
    home.warn('The time $stamp of a decision is unreadable; not shown');
    return null;
  }
  String two(int number) => '$number'.padLeft(2, '0');
  return '${_months[moment.month - 1]} ${two(moment.day)}, '
      '${two(moment.hour)}:${two(moment.minute)}';
}
