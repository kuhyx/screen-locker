import 'package:design_system/design_system.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_web/src/status_api.dart';
import 'package:screen_locker_web/src/status_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  drawSmoothly();
  runApp(
    MaterialApp(
      builder: ClearFocus.builder,
      title: 'Screen Locker',
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      debugShowCheckedModeBanner: false,
      home: StatusPage(api: StatusApi(http.Client(), Uri.base)),
    ),
  );
}
