/// A closable full-page stand-in for a lock screen, for public browser builds.
///
/// It locks nothing: the close button and Esc always leave. No imports from
/// this app, so other apps can copy the file as it is.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Builds the lock's content; call `unlock` once its task is done.
typedef LockDemoBuilder =
    Widget Function(BuildContext context, VoidCallback unlock);

/// Pushes the demo lock. It closes [unlockDelay] after `unlock`, so the open
/// padlock is seen.
Future<void> showLockDemo(
  BuildContext context, {
  required LockDemoBuilder builder,
  Duration unlockDelay = const Duration(milliseconds: 1200),
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _LockDemoPage(builder, unlockDelay),
  ),
);

class _LockDemoPage extends StatefulWidget {
  const _LockDemoPage(this.builder, this.unlockDelay);

  final LockDemoBuilder builder;
  final Duration unlockDelay;

  @override
  State<_LockDemoPage> createState() => _LockDemoPageState();
}

class _LockDemoPageState extends State<_LockDemoPage> {
  Timer? _timer;

  /// Pops only while this page is on top: after a close, the timer must not
  /// pop the screen underneath.
  void _close() {
    _timer?.cancel();
    if (ModalRoute.of(context)?.isCurrent ?? false) {
      Navigator.of(context).pop();
    }
  }

  void _unlock() {
    if (_timer != null) return;
    setState(() => _timer = Timer(widget.unlockDelay, _close));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final open = _timer != null;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    const SizedBox(width: 48, height: 48),
                    Expanded(
                      child: Icon(
                        open ? Icons.lock_open : Icons.lock,
                        size: 32,
                        semanticLabel: open ? 'Unlocked' : 'Locked',
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      icon: const Icon(Icons.close, semanticLabel: 'Close'),
                      onPressed: _close,
                    ),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: widget.builder(context, _unlock),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
