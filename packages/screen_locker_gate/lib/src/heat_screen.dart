/// Asks whether to skip the workout for the heat.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_pc/gate_window.dart';

/// The question on one monitor.
class HeatScreen extends StatelessWidget {
  /// It has [celsius] outside.
  const new({
    required this.celsius,
    required this.at,
    required this.onAnswer,
    super.key,
  });

  /// How hot it is.
  final double celsius;

  /// The monitor.
  final GateSurface at;

  /// Gets the answer.
  final void Function({required bool skip}) onAnswer;

  @override
  Widget build(BuildContext context) {
    final theme = at.theme;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            onAnswer(skip: false),
      },
      child: Stack(
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: theme.md,
              children: [
                Text(
                  Sign.heat,
                  style: theme.display(
                    context.statusColors.warning,
                    bold: true,
                  ),
                ),
                Text(
                  '${pythonFixed(celsius, 0)}°C ≥ $heatLimit°C',
                  style: theme.body(context.statusColors.warning),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: theme.md,
                  children: [
                    OutlinedButton(
                      onPressed: () => onAnswer(skip: true),
                      child: const Text(Sign.skip),
                    ),
                    // The keys start here, so a blind Enter skips nothing.
                    FilledButton(
                      autofocus: at.first,
                      onPressed: () => onAnswer(skip: false),
                      child: const Text(Sign.go),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Positioned(right: 0, bottom: 0, child: KuhyCredit()),
        ],
      ),
    );
  }
}
