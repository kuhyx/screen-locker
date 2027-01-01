/// A workout that the user wrote down by hand, with what he says about it.
library;

import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/activity/activity_day.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/sync/sync_records.dart';

/// The sport with a form of its own.
const tableTennis = 'table_tennis';

/// Any other sport.
const otherSport = 'other';

/// The sports to choose from.
const Set<String> sports = {tableTennis, otherSport};

/// How hard a workout can have been, from 1.
const hardestEffort = 10;

/// So many characters must say what was done.
const detailsLength = 40;

/// So many characters must each thought on it have.
const thoughtLength = 20;

/// What he wrote. Texts are kept as typed; [toData] trims them.
class ManualDraft {
  /// Creates it. The fields from [matchesWon] to [balls] are of table tennis,
  /// those from [otherActivity] on of any other sport.
  const new({
    required this.sport,
    required this.start,
    required this.end,
    required this.place,
    required this.transport,
    required this.cost,
    required this.effort,
    required this.wentWell,
    required this.toImprove,
    required this.feeling,
    this.reservationPhone = '',
    this.techniques = '',
    this.warmUp = '',
    this.pain = 'none',
    this.matchesWon = 0,
    this.matchesLost = 0,
    this.setsWon = 0,
    this.setsLost = 0,
    this.racket = '',
    this.balls = '',
    this.otherActivity = '',
    this.details = '',
    this.equipment = '',
  });

  /// Reads the draft out of a synced [payload]: only what was typed, as this PC
  /// works out the rest again. Throws a [FormatException] for a missing field
  /// or a number that is none.
  factory fromPayload(Payload payload) {
    String needed(String key) => payload.containsKey(key)
        ? pythonStrOf(payload[key])
        : throw FormatException('it has no $key');
    String text(String key, [String without = '']) =>
        payload.containsKey(key) ? pythonStrOf(payload[key]) : without;
    int count(String key) =>
        payload.containsKey(key) ? _intOf(key, payload[key]) : 0;
    final sport = needed('sport');
    return ManualDraft(
      sport: sport,
      start: needed('start_time'),
      end: needed('end_time'),
      place: needed('location_name'),
      transport: needed('transport_method'),
      cost: needed('cost'),
      effort: _intOf('rpe', payload['rpe']),
      wentWell: needed('went_well'),
      toImprove: needed('to_improve'),
      feeling: needed('overall_feeling'),
      reservationPhone: text('reservation_phone'),
      techniques: text('techniques_practiced'),
      warmUp: text('warm_up_minutes'),
      pain: text('pain_or_injury', 'none'),
      matchesWon: count('matches_won'),
      matchesLost: count('matches_lost'),
      setsWon: count('sets_won'),
      setsLost: count('sets_lost'),
      racket: text('racket'),
      balls: text('balls'),
      otherActivity: sport == otherSport ? text('activity_type') : '',
      details: text('activity_details'),
      equipment: text('equipment'),
    );
  }

  /// One of [sports].
  final String sport;

  /// When it began, as `HH:MM`.
  final String start;

  /// When it ended, as `HH:MM` of the same day.
  final String end;

  /// Where it was.
  final String place;

  /// How he got there.
  final String transport;

  /// What it cost.
  final String cost;

  /// How hard it was, from 1 to [hardestEffort].
  final int effort;

  /// What went well.
  final String wentWell;

  /// What to do better.
  final String toImprove;

  /// How it felt.
  final String feeling;

  /// The phone number of the reservation.
  final String reservationPhone;

  /// What he practiced.
  final String techniques;

  /// The minutes of warming up, as text.
  final String warmUp;

  /// What hurt.
  final String pain;

  /// The matches that he won.
  final int matchesWon;

  /// The matches that he lost.
  final int matchesLost;

  /// The sets that he won.
  final int setsWon;

  /// The sets that he lost.
  final int setsLost;

  /// The racket.
  final String racket;

  /// The balls.
  final String balls;

  /// What sport it was.
  final String otherActivity;

  /// What he did.
  final String details;

  /// With what.
  final String equipment;

  /// How many minutes it took; null when the times say nothing.
  int? get minutes {
    final (from, to) = (_minuteOf(start), _minuteOf(end));
    return from == null || to == null || to <= from ? null : to - from;
  }

  /// Why this is no workout, or null when it is one.
  String? get problem {
    if (!sports.contains(sport)) return 'Please choose a sport';
    final needed = {
      'Start time': start,
      'End time': end,
      'Location name': place,
      'Transport method': transport,
      'Cost': cost,
    };
    for (final MapEntry(key: label, value: text) in needed.entries) {
      if (pythonStrip(text).isEmpty) return '$label is required';
    }
    final long = minutes;
    if (long == null) {
      return 'Start/end time must be valid HH:MM, with end after start';
    }
    // A little less is fine, but the message does not say so.
    if (long < acceptedMinutes) {
      return 'Session must be at least $workoutMinutes minutes (currently '
          '$long)';
    }
    if (effort < 1 || effort > hardestEffort) {
      return 'RPE must be between 1 and $hardestEffort';
    }
    return (sport == tableTennis ? _matchProblem : _activityProblem) ??
        _thoughtProblem;
  }

  String? get _matchProblem {
    final counts = {
      'Matches won': matchesWon,
      'Matches lost': matchesLost,
      'Sets won': setsWon,
      'Sets lost': setsLost,
    };
    for (final MapEntry(key: label, value: count) in counts.entries) {
      if (count < 0) return '$label cannot be negative';
    }
    if (matchesWon + matchesLost == 0) {
      return 'Enter at least one match played (won + lost)';
    }
    if (pythonStrip(racket).isEmpty) return 'Racket is required';
    if (pythonStrip(balls).isEmpty) return 'Balls are required';
    return null;
  }

  String? get _activityProblem {
    if (pythonStrip(otherActivity).isEmpty) return 'Activity type is required';
    final length = _lengthOf(details);
    return length >= detailsLength
        ? null
        : 'What was done must be at least $detailsLength characters '
              '(currently $length)';
  }

  String? get _thoughtProblem {
    final thoughts = {
      'What went well': wentWell,
      'What to improve': toImprove,
      'Overall feeling': feeling,
    };
    for (final MapEntry(key: label, value: text) in thoughts.entries) {
      final length = _lengthOf(text);
      if (length < thoughtLength) {
        return '$label must be at least $thoughtLength characters '
            '(currently $length)';
      }
    }
    return null;
  }

  /// What the log keeps of it.
  Map<String, Object?> toData() {
    final isTennis = sport == tableTennis;
    final activity = isTennis ? 'table tennis' : pythonStrip(otherActivity);
    final long = minutes;
    return {
      'type': manualType,
      'source': '$activity at ${pythonStrip(place)}',
      'sport': sport,
      'activity_type': activity,
      'start_time': pythonStrip(start),
      'end_time': pythonStrip(end),
      'duration_minutes': long == null ? '' : '$long.0',
      'location_name': pythonStrip(place),
      'transport_method': pythonStrip(transport),
      'cost': pythonStrip(cost),
      'reservation_phone': pythonStrip(reservationPhone),
      'rpe': effort,
      'techniques_practiced': pythonStrip(techniques),
      'warm_up_minutes': pythonStrip(warmUp),
      'pain_or_injury': pythonStrip(pain),
      'went_well': pythonStrip(wentWell),
      'to_improve': pythonStrip(toImprove),
      'overall_feeling': pythonStrip(feeling),
      if (isTennis) ...{
        'matches_won': matchesWon,
        'matches_lost': matchesLost,
        'sets_won': setsWon,
        'sets_lost': setsLost,
        'racket': pythonStrip(racket),
        'balls': pythonStrip(balls),
      } else ...{
        'activity_details': pythonStrip(details),
        'equipment': pythonStrip(equipment),
      },
    };
  }

  /// What the other devices get: [toData] with the kind of record and its day.
  Payload toPayload(Day day) => {
    ...toData(),
    'kind': manualType,
    'date': '$day',
  };

  /// The id of this workout on [day]. It may never change for a workout, or
  /// that one counts twice.
  String idOn(Day day) => 'manual:${day}T${pythonStrip(start)}';
}

const _typed = {
  'sport',
  'start_time',
  'end_time',
  'location_name',
  'transport_method',
  'cost',
  'rpe',
  'went_well',
  'to_improve',
  'overall_feeling',
};

/// The draft in the synced record [id], or null with a word in the log.
ManualDraft? draftOf(LockerHome home, String id, Payload payload) {
  // The phone once made records without any workout. Nothing is lost there, so
  // each sync may say it quietly.
  if (!_typed.any(payload.containsKey)) {
    home.tell('The manual record $id is empty; there is nothing to count');
    return null;
  }
  try {
    return ManualDraft.fromPayload(payload);
  } on FormatException catch (error) {
    home.warn(
      'The manual record $id has a workout that cannot be read '
      '(${error.message}), so it does not count; fix it on the device that '
      'made it',
    );
    return null;
  }
}

/// `int(value)` for a whole number or a text.
int _intOf(String key, Object? value) => switch (value) {
  final int count => count,
  final bool flag => flag ? 1 : 0,
  final String text when _whole.hasMatch(pythonStrip(text)) => int.parse(
    pythonStrip(text).replaceAll('_', ''),
  ),
  _ => throw FormatException('$key is not a whole number'),
};

final _whole = RegExp(r'^[+-]?[0-9]+(?:_[0-9]+)*$');

final _time = RegExp(r'^(2[0-3]|[01][0-9]|[0-9]):([0-5][0-9]|[0-9])$');

int? _minuteOf(String time) {
  final found = _time.firstMatch(pythonStrip(time));
  if (found == null) return null;
  return int.parse(found[1]!) * 60 + int.parse(found[2]!);
}

int _lengthOf(String text) => pythonStrip(text).runes.length;
