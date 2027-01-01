/// Why a source of workouts cannot be trusted now, in words for the lock.
///
/// A source that fails says so. One that answers with old data does not, and
/// then the lock blames the user for a workout that he did.
library;

import 'package:python_compat/python_compat.dart';

/// A phone that wrote nothing for so long is broken, not quiet.
const staleAfter = Duration(days: 2);

/// A source that could not be read in this run, and its own error.
typedef DegradedSource = ({String name, String reason});

/// Those of one run. They are never saved: an old failure says nothing.
class DegradedSources {
  final List<DegradedSource> _all = [];

  /// What failed so far.
  List<DegradedSource> get all => List.unmodifiable(_all);

  /// Notes that [name] could not be read.
  void add(String name, String reason) =>
      _all.add((name: name, reason: reason));

  /// Forgets them, before a new check.
  void clear() => _all.clear();

  /// A clause for after "no workout", or nothing when all could be read.
  String get note {
    if (_all.isEmpty) return '';
    final named = [for (final (:name, :reason) in _all) '$name ($reason)']
        .join(', ');
    return ' Could not read: $named — a workout logged there would be '
        "invisible here, so this is 'unverified', not 'no workout'.";
  }
}

/// One reason to doubt a source.
typedef SourceFinding = ({String name, String headline, String detail});

/// Judges the source [name] by its [newest] record, null when it has none.
SourceFinding? stalenessOf(String name, DateTime? newest, DateTime now) {
  if (newest == null) {
    return (
      name: name,
      headline: '$name returned no workouts at all',
      detail:
          '$name answered, but with an empty log. Either nothing has ever '
          'synced from your phone, or this backend is not the one your phone '
          'writes to.',
    );
  }
  final age = now.difference(newest);
  if (age < staleAfter) return null;
  final days = age.inDays;
  return (
    name: name,
    headline: '$name has not changed in $days days',
    detail:
        'The newest workout $name knows about is from ${Day.of(newest)} — '
        '$days days ago. It is answering, so nothing looks broken, but your '
        'phone has stopped writing to it. A workout logged today would not '
        'appear here.',
  );
}

/// Every reason to doubt the sources now.
List<SourceFinding> sourceFindings(
  DegradedSources degraded, {
  required DateTime? newestSynced,
  required DateTime now,
}) => [
  for (final (:name, :reason) in degraded.all)
    (
      name: name,
      headline: '$name could not be read at all',
      detail:
          '$name refused the connection: $reason. Your phone syncs workouts '
          'there, so anything logged today is invisible to this machine until '
          'that is fixed.',
    ),
  ?stalenessOf('the workout sync', newestSynced, now),
];

/// The [findings] as the text that the lock shows.
String explainFindings(List<SourceFinding> findings) => findings.isEmpty
    ? ''
    : [
        'Why this may be wrong:',
        for (final (name: _, :headline, :detail) in findings)
          '• $headline\n  $detail',
        _syncFault,
      ].join('\n');

const _syncFault =
    'If you did work out, this is a sync fault, not a missed workout — use '
    'TRY AGAIN, or log it once sync is restored.';
