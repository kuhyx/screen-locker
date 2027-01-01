/// `--log-manual-workout`: writes a workout by hand down without the phone.
///
/// It asks for all that the form on the phone asks for, and the same checks and
/// the same budget decide. Nothing that is missing gets made up.
library;

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/manual/manual_budget.dart';
import 'package:screen_locker_pc/src/manual/manual_draft.dart';
import 'package:screen_locker_pc/src/manual/manual_ingest.dart';
import 'package:screen_locker_pc/src/manual/manual_schedule.dart';

const _needed = Option(required: true);
const _text = Option();
const _count = Option(kind: Kind.integer);

/// What it takes.
const manualArguments = Arguments(
  options: {
    '--sport': _needed,
    '--activity': _text,
    '--date': _text,
    '--start': _needed,
    '--end': _needed,
    '--location': _needed,
    '--transport': _needed,
    '--cost': _needed,
    '--rpe': Option(kind: Kind.integer, required: true),
    '--details': _needed,
    '--went-well': _needed,
    '--to-improve': _needed,
    '--feeling': _needed,
    '--reservation-phone': _text,
    '--techniques': _text,
    '--warm-up': _text,
    '--pain-or-injury': _text,
    '--racket': _text,
    '--balls': _text,
    '--equipment': _text,
    '--matches-won': _count,
    '--matches-lost': _count,
    '--sets-won': _count,
    '--sets-lost': _count,
  },
);

/// Writes one workout down.
class ManualCommand {
  /// Plans through [schedule] what is for a later day.
  const new(this.home, this.schedule);

  /// The log and the clock.
  final LockerHome home;

  /// Plans workouts, and knows the budget.
  final ManualSchedule schedule;

  /// Runs it with the [values] of [manualArguments]; 1 when it wrote nothing.
  Future<int> run(Map<String, Object> values) async {
    final draft = _draftOf(values);
    final typed = values['--date'] as String? ?? '';
    final today = home.today();
    final date = typed.isEmpty ? '$today' : typed;
    final problem = draft.problem ?? dayProblem(date, today: today);
    if (problem != null) {
      home.warn('Manual workout REFUSED — $problem. Nothing was written.');
      return 1;
    }
    final day = typedDay(date)!;
    return day > today ? await _plan(draft, date) : await _write(draft, day);
  }

  Future<int> _plan(ManualDraft draft, String date) async {
    final (:isPlanned, :id, :reason) = await schedule.plan(draft, date);
    if (isPlanned) {
      home.tell('Manual workout $id: $reason');
      return 0;
    }
    home.warn('Manual workout $id was NOT scheduled — $reason');
    return 1;
  }

  Future<int> _write(ManualDraft draft, Day day) async {
    final id = draft.idOn(day);
    // The planned ones count too: a week with today in it also has tomorrow.
    final over = await schedule.problemOn(day);
    if (over != null) {
      home.warn('Manual workout $id was NOT logged — $over');
      return 1;
    }
    final taken = await ManualIngest(home).ingest([(id, draft.toPayload(day))]);
    if (taken.isEmpty) {
      home.warn(
        'Manual workout $id was NOT logged — see the reason above (invalid '
        'field, exhausted budget, or already logged)',
      );
      return 1;
    }
    home.tell(
      'Logged manual workout $id. It publishes to the other devices on the '
      'next sync pass (workout-sync.timer, every 15 minutes); run --sync-only '
      'to push it now.',
    );
    return 0;
  }

  static ManualDraft _draftOf(Map<String, Object> values) {
    String text(String name, [String without = '']) =>
        values[name] as String? ?? without;
    int count(String name) => values[name] as int? ?? 0;
    final sport = text('--sport');
    return ManualDraft(
      sport: sport,
      start: text('--start'),
      end: text('--end'),
      place: text('--location'),
      transport: text('--transport'),
      cost: text('--cost'),
      effort: count('--rpe'),
      wentWell: text('--went-well'),
      toImprove: text('--to-improve'),
      feeling: text('--feeling'),
      reservationPhone: text('--reservation-phone'),
      techniques: text('--techniques'),
      warmUp: text('--warm-up'),
      pain: text('--pain-or-injury', 'none'),
      matchesWon: count('--matches-won'),
      matchesLost: count('--matches-lost'),
      setsWon: count('--sets-won'),
      setsLost: count('--sets-lost'),
      racket: text('--racket'),
      balls: text('--balls'),
      otherActivity: sport == otherSport ? text('--activity') : '',
      details: text('--details'),
      equipment: text('--equipment'),
    );
  }
}
