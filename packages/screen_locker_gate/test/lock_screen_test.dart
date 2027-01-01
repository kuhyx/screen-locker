/// What each screen shows, and that it fits on every monitor.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:screen_locker_gate/src/bits.dart';
import 'package:screen_locker_gate/src/glyphs.dart';
import 'package:screen_locker_gate/src/heat_screen.dart';
import 'package:screen_locker_gate/src/lock_flow.dart';
import 'package:screen_locker_gate/src/lock_screen.dart';
import 'package:screen_locker_gate/src/lock_view.dart';
import 'package:screen_locker_gate/src/manual_form.dart';
import 'package:screen_locker_pc/gate_window.dart';
import 'package:sickdays_picker/sickdays_picker.dart';

import 'support.dart';

/// A flow that shows what the test says.
class _Posed extends LockFlow {
  new(LockBench bench, this.posed, {required super.isRelaxed})
    : super(
        bench.parts.inputs.today,
        bench.flow,
        recorder: bench.parts.recorder,
        close: () {},
      );

  LockView posed;
  final asked = <String>[];

  @override
  LockView get view => posed;

  @override
  Future<void> check() async => asked.add('check');

  @override
  Future<void> markSick() async => asked.add('sick');
}

class _Still implements Timer {
  @override
  bool get isActive => false;

  @override
  int get tick => 0;

  @override
  void cancel() {}
}

const _retry = RetryView(
  status: CheckStatus.clockTampered,
  budget: '1/2 · 3/10',
  canWrite: true,
  doubts: 3,
);

void main() {
  setUpAll(loadFonts);

  late _Posed flow;
  late GateWindow window;
  late LockBench bench;

  Future<void> open(
    WidgetTester tester,
    LockView Function(LockBench bench) view, {
    List<Monitor>? on,
    bool isRelaxed = false,
    bool canClose = false,
  }) async {
    final monitors = on ?? [monitorOf(1366, 768)];
    final last = monitors.last.area;
    tester.view
      ..physicalSize = Size(
        (last.left + last.width).toDouble(),
        last.height.toDouble(),
      )
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bench = LockBench();
    flow = _Posed(bench, view(bench), isRelaxed: isRelaxed);
    window = GateWindow(
      screen: FakeScreen()..on = monitors,
      arbiter: Arbiter(
        'screen_locker',
        kRankScreenLocker,
        grab: 'global',
        disableVt: false,
        runtimeDir: bench.runtime,
      ),
      vt: quietVt([]),
      // No beat: the test ends with no timer left.
      repeat: (pause, body) => _Still(),
    );
    await window.open(wait: false);
    final writer = SickDayWriter(bench.parts.inputs.pools.sick);
    await tester.pumpWidget(
      GateApp(
        key: UniqueKey(),
        window: window,
        surface: (context, at) => LockScreen(
          flow: flow,
          window: window,
          at: at,
          writer: writer,
          canClose: canClose,
        ),
      ),
    );
    await tester.pump();
  }

  Finder button(String sign) => find.widgetWithText(GateButton, sign);

  void expectFits(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    final scroll = find.descendant(
      of: find.byType(GateScroll),
      matching: find.byType(Scrollable),
    );
    final state = tester.state<ScrollableState>(scroll.first);
    expect(state.position.maxScrollExtent, 0);
  }

  FormView form(LockBench bench, String sport) => FormView(
    ManualForm(bench.home.today(), warn: bench.warnings.add)..sport = sport,
    '1/2 · 3/10',
  );

  const result = CreditResult(
    weeklyCount: 5,
    isPaid: true,
    extraMinutes: 60,
    movedTo: '2027-01-09',
  );
  final views = <String, LockView Function(LockBench)>{
    'wait': (_) => const WaitView('${Sign.phone} ${Sign.lift}'),
    'retry': (_) => _retry,
    'penalty': (_) => const PenaltyView(580),
    'tennis': (bench) => form(bench, tableTennis),
    'other': (bench) => form(bench, otherSport),
    'planned': (_) => const PlannedView('2027-01-09'),
    'open': (_) => const OpenView(result, 12),
    'offer': (_) => const OfferView(3),
    'refused': (_) => const SickRefusedView(),
  };
  for (final (width, height) in [(1366, 768), (1920, 1080), (3840, 2160)]) {
    for (final MapEntry(key: name, value: view) in views.entries) {
      testWidgets('$name fits $width x $height', (tester) async {
        await open(tester, view, on: [monitorOf(width, height)]);
        expectFits(tester);
      });
    }
  }
  for (final name in ['wait', 'retry', 'open', 'offer', 'refused']) {
    testWidgets('$name fits the small window', (tester) async {
      await open(
        tester,
        views[name]!,
        on: [monitorOf(700, 450)],
        isRelaxed: true,
        canClose: true,
      );
      expectFits(tester);
    });
  }

  testWidgets('a blind Enter checks again, but makes no sick day', (
    tester,
  ) async {
    await open(tester, (_) => _retry);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(flow.asked, ['check']);
    await open(tester, (_) => const PenaltyView(5));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(flow.asked, isEmpty);
    await tester.tap(button(Sign.sick));
    expect(flow.asked, ['sick']);
  });

  testWidgets('the form only while there is room for one', (tester) async {
    await open(tester, (_) => _retry);
    expect(button(Sign.form), findsOneWidget);
    await open(
      tester,
      (_) => const RetryView(status: null, budget: '2/2', canWrite: false),
    );
    expect(button(Sign.form), findsNothing);
    expect(find.text('${Sign.form} ${Sign.close}'), findsOneWidget);
  });

  testWidgets('only a demo and a relaxed day have a way out', (tester) async {
    await open(tester, (_) => _retry);
    expect(button(Sign.close), findsNothing);
    expect(button(Sign.skip), findsNothing);
    await open(tester, (_) => _retry, canClose: true);
    await tester.tap(button(Sign.close));
    await tester.pump();
    expect(window.closing, isTrue);
  });

  testWidgets('a failure shows, and the lock stays', (tester) async {
    await open(tester, (_) => _retry);
    window.fail();
    await tester.pump();
    expect(find.text(Sign.warn), findsOneWidget);
    expect(window.closing, isFalse);
  });

  testWidgets('both monitors show what is typed on one', (tester) async {
    await open(
      tester,
      (bench) => form(bench, tableTennis),
      on: [monitorOf(1366, 768), monitorOf(1920, 1080, left: 1366)],
    );
    await tester.enterText(find.byType(TextField).first, '13:37');
    await tester.pump();
    expect(find.text('13:37'), findsNWidgets(2));
  });

  testWidgets('the kept note covers the keys, and goes back', (tester) async {
    await open(tester, (_) => _retry);
    flow.layOver(SickLayer.kept);
    await tester.pump();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(flow.asked, isEmpty);
    expect(flow.layer, SickLayer.none);
  });

  testWidgets('the choice of a sick day fits and can be left', (tester) async {
    await open(tester, (_) => _retry);
    await tester.tap(button('${Sign.sick}▾'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(find.byType(KeepPanel), findsOneWidget);
    expect(tester.takeException(), isNull);
    flow.layOver(SickLayer.none);
    await tester.pump();
    expect(find.byType(KeepPanel), findsNothing);
  });

  for (final MapEntry(key: name, value: view) in views.entries) {
    testWidgets('$name holds WCAG AAA', (tester) async {
      await open(tester, view, canClose: true);
      // The lock covers its monitors: it has no narrow window to flow into.
      await expectWcagAaa(tester, reflow: false);
    });
  }

  testWidgets('the sick layers hold WCAG AAA', (tester) async {
    await open(tester, (_) => _retry);
    flow.layOver(SickLayer.kept);
    await tester.pump();
    await expectWcagAaa(tester, reflow: false);
    flow.layOver(SickLayer.choice);
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await expectWcagAaa(tester, reflow: false);
  });

  testWidgets('the heat question holds WCAG AAA', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        home: Scaffold(
          body: HeatScreen(
            celsius: 34,
            at: (
              monitor: monitorOf(1366, 768),
              theme: const GateTheme(1),
              first: true,
            ),
            onAnswer: ({required skip}) {},
          ),
        ),
      ),
    );
    await expectWcagAaa(tester, reflow: false);
  });
}
