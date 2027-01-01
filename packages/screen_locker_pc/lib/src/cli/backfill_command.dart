/// `--backfill-workout-ledger`: signs the credits of the log that the ledger
/// does not have. A second run adds nothing.
library;

import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:screen_locker_pc/src/ledger/settle.dart';
import 'package:screen_locker_pc/src/ledger/workout_ledger.dart';
import 'package:screen_locker_pc/src/locker_home.dart';
import 'package:screen_locker_pc/src/log/log_file.dart';
import 'package:screen_locker_pc/src/log/walk_rule.dart';
import 'package:screen_locker_pc/src/signed/rest_days.dart';
import 'package:screen_locker_pc/src/signed/signed_rows.dart';

/// What it takes.
const backfillArguments = Arguments(
  options: {'--from': Option(), '--to': Option(), '--dry-run': Option.flag()},
);

/// Fills the ledger.
class BackfillCommand {
  /// Writes its answer with [emit].
  const new(this.home, {required this.emit});

  /// The log and the ledger.
  final LockerHome home;

  /// Writes one line.
  final void Function(String line) emit;

  /// Runs it with the [values] of [backfillArguments]. Throws a [UsageError]
  /// for a day that is none.
  Future<int> run(Map<String, Object> values) async {
    Day? dayOf(String name) => switch (values[name]) {
      final String text when text.isNotEmpty =>
        Day.tryParse(text) ??
            (throw UsageError(
              'argument $name: Invalid isoformat string: '
              '${pythonReprOf(text)}',
            )),
      _ => null,
    };
    final first = dayOf('--from') ?? home.today();
    final last = dayOf('--to') ?? first;
    final ledger = WorkoutLedger(home);
    final log = LogFile(home.log, warn: home.warn).load();
    final rows = _rowsOf(ledger, log, first, last);
    if (values.containsKey('--dry-run')) {
      _show(ledger, rows, '$first..$last');
      return 0;
    }
    final added = await ledger.append(rows);
    await Settle(home).movedExtras(log);
    emit('$added new row(s) appended to ${home.workoutLedger.path}');
    return 0;
  }

  /// The row of each credit and each rest day from [first] to [last].
  List<SignedRow> _rowsOf(
    WorkoutLedger ledger,
    WorkoutLog log,
    Day first,
    Day last,
  ) {
    final declared = RestDays(home).declarations();
    final rows = <Object?, SignedRow>{};
    for (var day = first; day <= last; day += 1) {
      final entries = log['$day'] ?? const [];
      for (var place = 0; place < entries.length; place++) {
        final row = ledger.creditRow('$day', entries, place);
        if (row != null) rows.putIfAbsent(row['entry_id'], () => row);
      }
      if (declared[day] case final at?) {
        final row = ledger.restRow(day, at);
        rows[row['entry_id']] = row;
      }
    }
    return [...rows.values];
  }

  void _show(WorkoutLedger ledger, List<SignedRow> rows, String span) {
    final fresh = ledger.missing(rows);
    fresh.map(pythonJsonEncode).forEach(emit);
    final counts = <String, int>{};
    for (final row in fresh) {
      final detail = row['detail']! as Map<String, Object?>;
      counts.update('${detail['source']}', (n) => n + 1, ifAbsent: () => 1);
    }
    final bySource = {
      for (final name in counts.keys.toList()..sort(compareByCodePoint))
        name: counts[name],
    };
    final file = home.workoutLedger;
    emit(
      'ledger ${file.path} (${file.existsSync() ? 'present' : 'missing'}), '
      '$span: ${rows.length} candidate row(s), ${fresh.length} new; '
      'per source: ${pythonStrOf(bySource)}',
    );
  }
}
