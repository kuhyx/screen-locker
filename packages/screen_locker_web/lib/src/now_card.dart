/// The decision as it stands now.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/answers.dart';
import 'package:screen_locker_web/src/fact_row.dart';
import 'package:screen_locker_web/src/words.dart';

/// One word for each fact of now.
class NowCard extends StatelessWidget {
  /// Shows [answer].
  const new(this.answer, {super.key});

  /// What the server told.
  final StatusAnswer answer;

  @override
  Widget build(BuildContext context) {
    final colors = context.statusColors;
    final queue = answer.queue;
    final unread = answer.unread;
    return NamedCard(
      name: 'Now',
      children: [
        Mark(
          answer.fired ? Icons.lock : Icons.lock_open,
          answer.fired ? 'Locking' : 'Open',
          color: switch (answer.compliance) {
            'ok' => colors.success,
            'warn' => colors.warning,
            _ => colors.danger,
          },
          isLarge: true,
        ),
        Muted(wordOfStage(answer.stage)),
        if (answer.fired && queue != null)
          Mark(
            Icons.hourglass_bottom,
            '${queue.holders.join(', ')} · ${queue.minutes}m',
            color: colors.danger,
          ),
        if (answer.fired && queue == null && answer.isRunning == false)
          Mark(Icons.warning_amber, 'Unenforced', color: colors.danger),
        FactRow(
          'Week',
          icon: Icons.fitness_center,
          Text('${answer.counted}/${answer.minimum}'),
        ),
        FactRow(
          'Gaming',
          icon: Icons.sports_esports,
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.xs,
            children: [
              AppDot(
                tone: answer.hasWorkout ? AppTone.success : AppTone.danger,
              ),
              Flexible(
                child: Text('${hoursOfPlay(hasWorkout: answer.hasWorkout)}h'),
              ),
            ],
          ),
        ),
        if (answer.isDegraded) ...[
          Mark(Icons.warning_amber, 'Unread', color: colors.warning),
          if (unread != null) Muted(unread),
        ],
      ],
    );
  }
}
