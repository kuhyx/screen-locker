import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workout_app/site/demo_rules.dart';
import 'package:workout_app/site/workout_lock_demo.dart';

import '../icon_finders.dart';

void main() {
  test('time or, for a run, distance passes', () {
    bool counts(int minutes, double km, {bool run = false}) =>
        demoWorkoutCounts(run: run, minutes: minutes, km: km);
    expect(counts(29, 0), isFalse);
    expect(counts(30, 0), isTrue);
    expect(counts(10, 3.5), isFalse);
    expect(counts(10, 3.5, run: true), isTrue);
    expect(counts(10, 3.4, run: true), isFalse);
  });

  testWidgets('a short workout stays locked, a long one unlocks', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(floatingActionButton: LockDemoButton())),
    );
    await tester.tap(tipped('Lock'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Check'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.block), findsOneWidget);

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pump();
    await tester.tap(find.byTooltip('Check'));
    await tester.pump();
    expect(find.byIcon(Icons.lock_open), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(DemoWorkoutTask), findsNothing);
  });

  testWidgets('a run also passes on distance', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(floatingActionButton: LockDemoButton())),
    );
    await tester.tap(tipped('Lock'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.directions_run));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNWidgets(2));

    await tester.drag(find.byType(Slider).last, const Offset(400, 0));
    await tester.pump();
    await tester.tap(find.byTooltip('Check'));
    await tester.pump();
    expect(find.byIcon(Icons.lock_open), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });
}
