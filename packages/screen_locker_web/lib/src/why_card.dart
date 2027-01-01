/// The past decisions.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/answers.dart';
import 'package:screen_locker_web/src/fact_row.dart';
import 'package:screen_locker_web/src/words.dart';

/// A table with the newest decision first. A count that stays wrong is easy to
/// see here: on 2026-08-29 each run wrote 5/5, and the truth was three.
class WhyCard extends StatelessWidget {
  /// Shows [answer].
  const new(this.answer, {super.key});

  /// What the server told.
  final DecisionsAnswer answer;

  @override
  Widget build(BuildContext context) => NamedCard(
    name: 'Why',
    children: [
      Muted('${answer.decisions.length}/${answer.total}'),
      Table(
        border: TableBorder(
          horizontalInside: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        // The short columns keep their words whole on a phone.
        columnWidths: const {
          0: FlexColumnWidth(),
          1: IntrinsicColumnWidth(),
          2: FlexColumnWidth(),
          3: IntrinsicColumnWidth(),
        },
        children: [
          TableRow(
            children: [
              for (final name in ['When', 'Outcome', 'Reason', 'Week'])
                _cell(
                  Text(name, style: Theme.of(context).textTheme.labelLarge),
                ),
            ],
          ),
          for (final decision in answer.decisions) _row(context, decision),
        ],
      ),
    ],
  );

  static Widget _cell(Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(0, AppSpacing.xs, AppSpacing.sm, 4),
    child: child,
  );

  static TableRow _row(BuildContext context, Decision decision) {
    final count = decision.count;
    return TableRow(
      children: [
        _stack(
          decision.time,
          decision.repeats > 1
              ? '×${decision.repeats} · ${decision.lastTime ?? decision.time}'
              : null,
        ),
        _cell(switch (decision.isLocked) {
          true => Text(
            'Locked',
            style: TextStyle(color: context.statusColors.danger),
          ),
          false => const Muted('Open'),
          null => const Muted('—'),
        }),
        _stack(
          wordOfReason(decision.reason),
          decision.also.isEmpty
              ? null
              : '+ ${decision.also.map(wordOfReason).join(', ')}',
        ),
        _cell(Muted(count == null ? '' : '$count/${decision.minimum ?? 0}')),
      ],
    );
  }

  static Widget _stack(String first, String? second) => _cell(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(first), if (second != null) Muted(second)],
    ),
  );
}
