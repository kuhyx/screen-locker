/// What a check of today's workout found.
library;

/// The result of a check, as the log and the status page name it.
enum CheckStatus {
  /// There is a workout that counts.
  verified('verified'),

  /// There is one, but it is too short.
  tooShort('too_short'),

  /// There is none.
  notVerified('not_verified'),

  /// Nothing could be asked.
  noPhone('no_phone'),

  /// The sync is broken, and the phone did not answer either.
  syncFailed('sync_failed'),

  /// The newest workout is not from today.
  stale('stale'),

  /// The workout has no exercises.
  noExercises('no_exercises'),

  /// The clock of this PC is wrong, so "today" means nothing.
  clockTampered('clock_tampered');

  new(this.code);

  /// The word in the files.
  final String code;
}

/// A status, and a line that says why.
typedef Check = ({CheckStatus status, String message});
