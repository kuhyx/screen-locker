/// How times and spans are shown. Every time is in minutes after midnight.
library;

String _two(int number) => '$number'.padLeft(2, '0');

/// The time of day [minutes] as `HH:MM`.
String hhmm(int minutes) => '${_two(minutes ~/ 60)}:${_two(minutes % 60)}';

/// A span of [minutes] as `2h`, `30m` or `1h30m`.
String span(int minutes) {
  final (hours, rest) = (minutes ~/ 60, minutes % 60);
  if (rest == 0) return '${hours}h';
  return hours == 0 ? '${rest}m' : '${hours}h${_two(rest)}m';
}
