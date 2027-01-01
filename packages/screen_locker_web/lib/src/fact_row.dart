/// The parts that all cards are made of.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// A card under its one word.
class NamedCard extends StatelessWidget {
  /// Shows [children] under [name].
  const new({required this.name, required this.children, super.key});

  /// The word over the card.
  final String name;

  /// What it shows, from top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.sm,
        children: [
          Semantics(header: true, child: SectionHeader(name)),
          ...children,
        ],
      ),
    ),
  );
}

/// An icon and a word in one colour, as the headline of a card or a warning.
class Mark extends StatelessWidget {
  /// Shows [word] after [icon].
  const new(
    this.icon,
    this.word, {
    required this.color,
    this.isLarge = false,
    super.key,
  });

  /// The picture.
  final IconData icon;

  /// The word.
  final String word;

  /// The colour of both.
  final Color color;

  /// Whether it is what the card is about.
  final bool isLarge;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final style = isLarge ? text.headlineMedium : text.bodyLarge;
    return Row(
      spacing: AppSpacing.sm,
      children: [
        Icon(icon, color: color, size: isLarge ? AppSpacing.xl : null),
        Expanded(
          child: Text(word, style: style?.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// A fact: what it is on the left, how it is on the right.
class FactRow extends StatelessWidget {
  /// Shows [value] for [name].
  const new(this.name, this.value, {this.icon, super.key});

  /// What it is.
  final String name;

  /// How it is.
  final Widget value;

  /// The picture before the [name].
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Row(
    spacing: AppSpacing.sm,
    children: [
      if (icon != null) Icon(icon, size: 20, color: _muted(context)),
      Expanded(flex: 3, child: Text(name)),
      Expanded(
        flex: 2,
        child: Align(alignment: Alignment.centerRight, child: value),
      ),
    ],
  );

  static Color _muted(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;
}

/// A text that stays in the background.
class Muted extends StatelessWidget {
  /// Shows [words].
  const new(this.words, {super.key});

  /// What it shows.
  final String words;

  @override
  Widget build(BuildContext context) => Text(
    words,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}
