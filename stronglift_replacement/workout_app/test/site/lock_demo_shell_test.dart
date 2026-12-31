import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/site/lock_demo_shell.dart';

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showLockDemo(
            context,
            builder: (_, unlock) =>
                TextButton(onPressed: unlock, child: const Text('task')),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the back button always leaves', (tester) async {
    await _open(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('task'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Esc leaves', (tester) async {
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('task'), findsNothing);
  });

  testWidgets('unlocking closes after the delay', (tester) async {
    await _open(tester);
    await tester.tap(find.text('task'));
    await tester.pump();
    expect(find.byIcon(Icons.lock_open), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(find.text('task'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a back during the delay pops one page only', (tester) async {
    await _open(tester);
    await tester.tap(find.text('task'));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
}
