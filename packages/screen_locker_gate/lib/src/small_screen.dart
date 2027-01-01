/// A relaxed day shows a small window, not a lock.
library;

import 'package:screen_locker_pc/gate_window.dart';

/// How big it is.
const ({int width, int height}) kSmallSize = (width: 700, height: 450);

/// Shows the window in the middle of the main monitor only, and takes nothing.
class SmallScreen implements XScreen {
  /// Over the [real] one.
  const new(this.real);

  /// The X server.
  final XScreen real;

  @override
  List<Monitor>? monitors() {
    final all = real.monitors();
    if (all == null || all.isEmpty) return all;
    // The window is as big as what it shows, so this is at its own corner.
    final area = (
      left: 0,
      top: 0,
      width: kSmallSize.width,
      height: kSmallSize.height,
    );
    return [(name: 'small', area: area, primary: true)];
  }

  @override
  void cover({required bool raise}) {
    final all = real.monitors() ?? const [];
    if (all.isEmpty) return;
    final (name: _, :area, primary: _) = all.firstWhere(
      (one) => one.primary,
      orElse: () => all.first,
    );
    real.corner((
      left: area.left + (area.width - kSmallSize.width) ~/ 2,
      top: area.top + (area.height - kSmallSize.height) ~/ 2,
      width: kSmallSize.width,
      height: kSmallSize.height,
    ));
  }

  @override
  void raise() => real.raise();

  @override
  bool grab() => real.grab();

  @override
  void ungrab() => real.ungrab();

  @override
  void focus() => real.focus();

  @override
  List<String> raisePrompts() => real.raisePrompts();

  @override
  void corner(Area area) => real.corner(area);

  @override
  void hide() => real.hide();
}
