/// The small parts that the tabs are made of.
library;

import 'package:flutter/services.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';

/// The colour of plain text.
Color textOf(BuildContext context) => Theme.of(context).colorScheme.onSurface;

/// The colour of text that matters less.
Color mutedOf(BuildContext context) =>
    Theme.of(context).colorScheme.onSurfaceVariant;

/// One line of a form, its parts side by side.
Widget line(GateTheme theme, List<Widget> children) => Padding(
  padding: EdgeInsets.symmetric(vertical: theme.xs / 2),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    spacing: theme.sm,
    children: children,
  ),
);

/// A button; only the [isMain] one of a tab is gold.
class GateButton extends StatelessWidget {
  /// Shows [sign].
  const new(
    this.sign,
    this.onPressed, {
    required this.theme,
    this.isMain = false,
    this.autofocus = false,
    super.key,
  });

  /// What stands on it.
  final String sign;

  /// What it does; null: off.
  final VoidCallback? onPressed;

  /// The sizes.
  final GateTheme theme;

  /// Whether it is the main one.
  final bool isMain;

  /// Whether the keys start here.
  final bool autofocus;

  @override
  Widget build(BuildContext context) => isMain
      ? FilledButton(
          onPressed: onPressed,
          autofocus: autofocus,
          child: Text(sign),
        )
      : OutlinedButton(
          onPressed: onPressed,
          autofocus: autofocus,
          child: Text(sign),
        );
}

/// A text field of a fixed width.
class GateField extends StatelessWidget {
  /// Shows [controller], the same on all monitors.
  const new({
    required this.controller,
    required this.onChanged,
    required this.width,
    required this.theme,
    this.onSubmitted,
    this.focusNode,
    this.formatters = const [],
    this.isReadOnly = false,
    this.maxLines = 1,
    this.autofocus = false,
    super.key,
  });

  /// The text.
  final TextEditingController controller;

  /// Gets what the user typed.
  final ValueChanged<String> onChanged;

  /// How wide it is.
  final double width;

  /// The sizes.
  final GateTheme theme;

  /// Runs on Enter.
  final VoidCallback? onSubmitted;

  /// The cursor.
  final FocusNode? focusNode;

  /// What may be typed.
  final List<TextInputFormatter> formatters;

  /// Whether nothing can be typed now.
  final bool isReadOnly;

  /// How many lines it shows.
  final int maxLines;

  /// Whether the window starts here.
  final bool autofocus;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width * theme.density,
    child: TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      onChanged: onChanged,
      // Else Enter takes the keys from the field.
      onEditingComplete: () {},
      onSubmitted: (_) => onSubmitted?.call(),
      inputFormatters: formatters,
      readOnly: isReadOnly,
      maxLines: maxLines,
      // A plain keyboard type: Enter logs, also in a field of two lines.
      keyboardType: TextInputType.text,
      textAlign: maxLines == 1 ? TextAlign.center : TextAlign.start,
      style: theme.body(isReadOnly ? mutedOf(context) : textOf(context)),
      decoration: InputDecoration(contentPadding: EdgeInsets.all(theme.xs + 2)),
    ),
  );
}

/// One choice of two or more, as a row of signs.
class GateChoice<T> extends StatelessWidget {
  /// Shows [options]; [picked] is on.
  const new({
    required this.options,
    required this.picked,
    required this.onPicked,
    required this.theme,
    super.key,
  });

  /// The choices and their signs.
  final Map<T, String> options;

  /// The one that is on.
  final T? picked;

  /// Gets the new one.
  final ValueChanged<T> onPicked;

  /// The sizes.
  final GateTheme theme;

  @override
  Widget build(BuildContext context) => SegmentedButton<T>(
    segments: [
      for (final MapEntry(:key, :value) in options.entries)
        ButtonSegment(value: key, label: Text(value)),
    ],
    selected: {?picked},
    emptySelectionAllowed: true,
    showSelectedIcon: false,
    onSelectionChanged: (now) {
      if (now.isNotEmpty) onPicked(now.first);
    },
  );
}

/// A button with the choice that is on; a click shows all of them.
class GateMenu<T> extends StatelessWidget {
  /// Shows [options] under a button that says [sign].
  const new({
    required this.sign,
    required this.options,
    required this.onPicked,
    required this.theme,
    this.disabled = const {},
    super.key,
  });

  /// What stands on the button.
  final String sign;

  /// The choices and their signs.
  final Map<T, String> options;

  /// The choices that cannot be picked now.
  final Set<T> disabled;

  /// Gets the new one.
  final ValueChanged<T> onPicked;

  /// The sizes.
  final GateTheme theme;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(:key, :value) in options.entries)
        MenuItemButton(
          onPressed: disabled.contains(key) ? null : () => onPicked(key),
          child: Text(value),
        ),
    ],
    builder: (context, menu, _) => GateButton(
      '$sign ▾',
      () => menu.isOpen ? menu.close() : menu.open(),
      theme: theme,
    ),
  );
}
