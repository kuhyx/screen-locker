/// The form for a workout by hand, on one monitor.
library;

import 'package:flutter/services.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_gate/src/bits.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_gate/src/manual_form.dart';
import 'package:screen_locker_pc/gate_window.dart';

const Set<FormCell> _tennisOnly = {
  FormCell.matchesWon,
  FormCell.matchesLost,
  FormCell.setsWon,
  FormCell.setsLost,
  FormCell.racket,
  FormCell.balls,
};
const Set<FormCell> _otherOnly = {
  FormCell.otherActivity,
  FormCell.details,
  FormCell.equipment,
};

/// The fields of [sport].
List<FormCell> cellsOf(String sport) => [
  for (final cell in FormCell.values)
    if (!(sport == tableTennis ? _otherOnly : _tennisOnly).contains(cell)) cell,
];

/// All fields, so that they fit without moving.
class ManualFormView extends StatelessWidget {
  /// Shows [form].
  const new({
    required this.form,
    required this.budget,
    required this.at,
    required this.onSubmit,
    required this.onBack,
    super.key,
  });

  /// What is typed, the same on all monitors.
  final ManualForm form;

  /// How many there are already.
  final String budget;

  /// The monitor.
  final GateSurface at;

  /// Takes it in.
  final VoidCallback onSubmit;

  /// Goes back to the check.
  final VoidCallback onBack;

  Widget _cell(BuildContext context, FormCell cell, GateTheme theme) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(cell.sign, style: theme.label(mutedOf(context))),
      GateField(
        controller: form[cell],
        onChanged: (_) {},
        width: cell.isLong ? 360 : 170,
        maxLines: cell.isLong ? 2 : 1,
        theme: theme,
        isReadOnly: form.isBusy,
        autofocus: at.first && cell == FormCell.start,
        formatters: [if (cell.isCount) FilteringTextInputFormatter.digitsOnly],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: form,
    builder: (context, _) {
      final theme = at.theme;
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: theme.sm,
        children: [
          Text('${Sign.form} $budget', style: theme.label(mutedOf(context))),
          GateChoice<String>(
            options: const {tableTennis: '◍', otherSport: '✱'},
            picked: form.sport,
            onPicked: (sport) => form.sport = sport,
            theme: theme,
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: theme.sm,
            runSpacing: theme.sm,
            children: [
              for (final cell in cellsOf(form.sport))
                _cell(context, cell, theme),
            ],
          ),
          line(theme, [
            GateButton(Sign.back, form.isBusy ? null : onBack, theme: theme),
            GateButton(
              Sign.ok,
              form.isBusy ? null : onSubmit,
              theme: theme,
              isMain: true,
            ),
            if (form.isBusy)
              Text(Sign.wait, style: theme.title(mutedOf(context))),
            if (form.isRefused)
              Text(
                Sign.fail,
                style: theme.title(Theme.of(context).colorScheme.error),
              ),
          ]),
        ],
      );
    },
  );
}
