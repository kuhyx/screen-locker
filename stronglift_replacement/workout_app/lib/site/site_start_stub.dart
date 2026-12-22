/// Non-web stand-in for `site_start.dart`, so the normal build stays as it was.
library;

import 'package:material_ui/material_ui.dart';

/// Never called off the web: the browser build is the only one with `siteApp`.
Future<void> startSite(Widget app) async => runApp(app);
