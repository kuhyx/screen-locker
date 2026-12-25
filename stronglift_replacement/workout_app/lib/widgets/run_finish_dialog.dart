/// The confirm step before a run ends: a red check ends it, a cross goes back.
/// No words (textgate): colour and two icons carry the whole question.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// Asks whether to end the run. True only for the red check; the cross, the
/// back button and a tap outside all answer false, so nothing but a deliberate
/// check ends a run.
Future<bool> showRunFinishDialog(BuildContext context) async {
  final end = await showDialog<bool>(
    context: context,
    builder: (context) {
      void answer(bool value) => Navigator.of(context).pop(value);
      return AlertDialog(
        key: const Key('run_finish_dialog'),
        actionsAlignment: MainAxisAlignment.spaceEvenly,
        actions: [
          OutlinedButton(
            key: const Key('run_finish_cancel'),
            onPressed: () => answer(false),
            child: const Icon(Icons.close, semanticLabel: 'cancel'),
          ),
          FilledButton(
            key: const Key('run_finish_confirm'),
            style: AppButton.filled(AppButtonTone.danger),
            onPressed: () => answer(true),
            child: const Icon(Icons.check, semanticLabel: 'confirm'),
          ),
        ],
      );
    },
  );
  return end ?? false;
}
