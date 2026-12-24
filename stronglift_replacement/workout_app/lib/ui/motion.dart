/// Motion helper the shared design system does not have.
library;

import 'package:material_ui/material_ui.dart';

/// [wanted], or [Duration.zero] when the OS asks for no animation.
///
/// Haptics and sound are not motion and ignore this on purpose: someone who
/// removed animations has not asked to stop hearing that a tap landed.
Duration motionDuration(BuildContext context, Duration wanted) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : wanted;
