/// Whether the locker could lock.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/answers.dart';
import 'package:screen_locker_web/src/fact_row.dart';
import 'package:screen_locker_web/src/words.dart';

/// Each row here once went wrong with no sign: a timer that systemd deleted, a
/// marker that nobody removed, a log that was written no more. So a missing
/// thing has a word of its own.
class HealthCard extends StatelessWidget {
  /// Shows [answer].
  const new(this.answer, {super.key});

  /// What the server told.
  final HealthAnswer answer;

  @override
  Widget build(BuildContext context) {
    final colors = context.statusColors;
    return NamedCard(
      name: 'Health',
      children: [
        if (!answer.isChecked)
          Mark(Icons.warning_amber, 'Unchecked', color: colors.warning),
        Mark(
          answer.isArmed ? Icons.shield : Icons.gpp_bad,
          answer.isArmed ? 'Armed' : 'Disarmed',
          color: answer.isArmed ? colors.success : colors.danger,
          isLarge: true,
        ),
        if (answer.isDisarmed)
          FactRow(
            'Marker',
            icon: Icons.block,
            Text(answer.marker, style: TextStyle(color: colors.danger)),
          ),
        for (final timer in answer.timers)
          FactRow(
            timer.name,
            icon: Icons.timer_outlined,
            _state(timer, colors),
          ),
        FactRow('Log', icon: Icons.edit_note, Muted(wordOfAge(answer.logAge))),
        FactRow(
          'Decision',
          icon: Icons.balance,
          Muted(wordOfAge(answer.decisionAge)),
        ),
      ],
    );
  }

  static Widget _state(TimerHealth timer, AppStatusColors colors) =>
      timer.isArmed
      ? Icon(Icons.check, color: colors.success, semanticLabel: 'Armed')
      : Text(
          timer.isEnabled ? 'Unscheduled' : 'Disabled',
          style: TextStyle(color: colors.danger),
        );
}
