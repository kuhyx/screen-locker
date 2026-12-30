// Draft validation: duration, per-sport rules, and the shared minimums.
//
// A `part` so the constants and the draft stay one library -- this file is
// a cross-language contract with the Python side, and the JSON keys it
// emits must not move or change.
part of 'manual_workout.dart';

int? _parseHhmm(String value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
  if (match == null) return null;
  final hours = int.parse(match.group(1)!);
  final minutes = int.parse(match.group(2)!);
  if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return null;
  return hours * 60 + minutes;
}

/// Minutes between start and end, or null if unparsable / not end-after-start.
double? durationMinutes(ManualWorkoutDraft draft) {
  final start = _parseHhmm(draft.startTime);
  final end = _parseHhmm(draft.endTime);
  if (start == null || end == null || end <= start) return null;
  return (end - start).toDouble();
}

/// Why a draft cannot be submitted.
///
/// [message] is the whole reason, for the screen reader and the log. The
/// form paints [word], [detail] and the icon of [field].
typedef ManualProblem = ({
  String spoken,
  String word,
  String detail,
  String? field,
});

ManualProblem _missing(String field, {required String spoken}) =>
    (spoken: spoken, word: 'Missing', detail: '', field: field);

/// Returns an error message if [draft] is invalid, else null.
///
/// Ports `validate_manual_workout`: required fields, HH:MM with end after
/// start, minimum duration, RPE range, per-sport rules, and reflection length.
String? validateManualWorkout(ManualWorkoutDraft draft) =>
    manualWorkoutProblem(draft)?.spoken;

/// The first thing that is wrong with [draft], or null when nothing is.
ManualProblem? manualWorkoutProblem(ManualWorkoutDraft draft) {
  if (!kSportChoices.contains(draft.sport)) {
    return _missing(spoken: 'Please choose a sport', 'sport');
  }

  final required = <String, ({String spoken, String value})>{
    'start_time': (spoken: 'Start time', value: draft.startTime),
    'end_time': (spoken: 'End time', value: draft.endTime),
    'location_name': (spoken: 'Location name', value: draft.locationName),
    'transport_method': (
      spoken: 'Transport method',
      value: draft.transportMethod,
    ),
    'cost': (spoken: 'Cost', value: draft.cost),
  };
  for (final entry in required.entries) {
    final (spoken: name, :value) = entry.value;
    if (value.trim().isEmpty) {
      return _missing(spoken: '$name is required', entry.key);
    }
  }

  final duration = durationMinutes(draft);
  if (duration == null) {
    return (
      spoken: 'Start/end time must be valid HH:MM, with end after start',
      word: 'Time',
      detail: '${draft.startTime}–${draft.endTime}',
      field: 'end_time',
    );
  }
  // Accept bar carries the hidden leeway; the message advertises the round
  // number only.
  if (duration < kWorkoutDurationAcceptMinutes) {
    final current = duration.toStringAsFixed(0);
    return (
      spoken:
          'Session must be at least $kMinWorkoutDurationMinutes '
          'minutes (currently $current)',
      word: 'Short',
      detail: '$current/$kMinWorkoutDurationMinutes min',
      field: 'end_time',
    );
  }

  if (draft.rpe < kManualWorkoutRpeMin || draft.rpe > kManualWorkoutRpeMax) {
    return (
      spoken:
          'RPE must be between $kManualWorkoutRpeMin '
          'and $kManualWorkoutRpeMax',
      word: 'RPE',
      detail: '$kManualWorkoutRpeMin–$kManualWorkoutRpeMax',
      field: null,
    );
  }

  final sportError = draft.sport == kSportTableTennis
      ? _validateTableTennis(draft)
      : _validateOtherSport(draft);
  if (sportError != null) return sportError;

  final reflections = <String, ({String spoken, String value})>{
    'went_well': (spoken: 'What went well', value: draft.wentWell),
    'to_improve': (spoken: 'What to improve', value: draft.toImprove),
    'overall_feeling': (spoken: 'Overall feeling', value: draft.overallFeeling),
  };
  for (final entry in reflections.entries) {
    final (spoken: name, :value) = entry.value;
    final length = value.trim().length;
    if (length < kManualWorkoutReflectionMinChars) {
      return (
        spoken:
            '$name must be at least $kManualWorkoutReflectionMinChars '
            'characters (currently $length)',
        word: 'Short',
        detail: '$length/$kManualWorkoutReflectionMinChars',
        field: entry.key,
      );
    }
  }
  return null;
}

ManualProblem? _validateTableTennis(ManualWorkoutDraft draft) {
  final scores = <String, ({String spoken, int value})>{
    'matches_won': (spoken: 'Matches won', value: draft.matchesWon),
    'matches_lost': (spoken: 'Matches lost', value: draft.matchesLost),
    'sets_won': (spoken: 'Sets won', value: draft.setsWon),
    'sets_lost': (spoken: 'Sets lost', value: draft.setsLost),
  };
  for (final entry in scores.entries) {
    final (spoken: name, :value) = entry.value;
    if (value < 0) {
      return (
        spoken: '$name cannot be negative',
        word: 'Negative',
        detail: '$value',
        field: entry.key,
      );
    }
  }
  if (draft.matchesWon + draft.matchesLost == 0) {
    return (
      spoken: 'Enter at least one match played (won + lost)',
      word: 'Matches',
      detail: '0',
      field: 'matches_won',
    );
  }
  if (draft.racket.trim().isEmpty) {
    return _missing(spoken: 'Racket is required', 'racket');
  }
  if (draft.balls.trim().isEmpty) {
    return _missing(spoken: 'Balls are required', 'balls');
  }
  return null;
}

ManualProblem? _validateOtherSport(ManualWorkoutDraft draft) {
  if (draft.activityTypeOther.trim().isEmpty) {
    return _missing(spoken: 'Activity type is required', 'activity_type_other');
  }
  final length = draft.activityDetails.trim().length;
  if (length < kManualWorkoutDescriptionMinChars) {
    return (
      spoken:
          'What was done must be at least '
          '$kManualWorkoutDescriptionMinChars characters (currently $length)',
      word: 'Short',
      detail: '$length/$kManualWorkoutDescriptionMinChars',
      field: 'activity_details',
    );
  }
  return null;
}
