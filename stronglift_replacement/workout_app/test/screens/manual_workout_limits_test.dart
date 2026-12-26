import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_app/models/manual_workout.dart';
import 'package:workout_app/screens/manual_workout_screen.dart';
import 'package:workout_app/services/manual_budget_limits_store.dart';

import '_manual_screen_fixtures.dart';

const _three = ManualBudgetLimits(weekCap: 3, monthCap: 12);
const _one = ManualBudgetLimits(weekCap: 1, monthCap: 5);

/// A store whose disk is broken in both directions.
class _BrokenStore implements ManualBudgetLimitsStore {
  int saves = 0;

  @override
  Future<ManualBudgetLimits?> load() async => throw StateError('no disk');

  @override
  Future<void> save(ManualBudgetLimits limits) async {
    saves++;
    throw StateError('no disk');
  }
}

void main() {
  testWidgets('uses the compiled defaults with no cache and no PC', (
    tester,
  ) async {
    final store = MemoryManualBudgetLimitsStore();
    await pumpManual(
      tester,
      ManualWorkoutScreen(
        syncService: FakeManualSync(),
        clock: fixedManualNow,
        limitsStore: store,
      ),
    );
    expect(find.text('0/2 ⋅ W    0/10 ⋅ 30d'), findsOneWidget);
    expect(store.saved, isNull);
  });

  testWidgets('offline, the cached caps from the last PC contact apply', (
    tester,
  ) async {
    await pumpManual(
      tester,
      ManualWorkoutScreen(
        syncService: FakeManualSync(),
        clock: fixedManualNow,
        limitsStore: MemoryManualBudgetLimitsStore(_three),
      ),
    );
    expect(find.text('0/3 ⋅ W    0/12 ⋅ 30d'), findsOneWidget);
  });

  testWidgets('caps fetched from the PC override the cache and are saved', (
    tester,
  ) async {
    final store = MemoryManualBudgetLimitsStore(_three);
    await pumpManual(
      tester,
      ManualWorkoutScreen(
        syncService: FakeManualSync(limits: _one),
        clock: fixedManualNow,
        limitsStore: store,
      ),
    );
    expect(find.text('0/1 ⋅ W    0/5 ⋅ 30d'), findsOneWidget);
    expect(store.saved, _one);
  });

  testWidgets('a broken cache neither blocks the form nor the PC caps', (
    tester,
  ) async {
    final store = _BrokenStore();
    await pumpManual(
      tester,
      ManualWorkoutScreen(
        syncService: FakeManualSync(limits: _one),
        clock: fixedManualNow,
        limitsStore: store,
      ),
    );
    expect(find.text('0/1 ⋅ W    0/5 ⋅ 30d'), findsOneWidget);
    expect(store.saves, 1);
  });

  testWidgets('a fetched higher cap re-opens an exhausted week', (
    tester,
  ) async {
    final payloads = [manualEntry('2026-07-13'), manualEntry('2026-07-14')];
    await pumpManual(
      tester,
      ManualWorkoutScreen(
        syncService: FakeManualSync(payloads: payloads, limits: _three),
        clock: fixedManualNow,
        limitsStore: MemoryManualBudgetLimitsStore(),
      ),
    );
    expect(find.text('2/3 ⋅ W    2/12 ⋅ 30d'), findsOneWidget);
    expect(find.byKey(const Key('mw_exhausted')), findsNothing);
  });

  group('ManualBudgetLimits.fromPayload', () {
    test('reads valid caps', () {
      expect(
        ManualBudgetLimits.fromPayload({
          'kind': kManualBudgetConfigKind,
          'week_cap': 3,
          'month_cap': 12,
        }),
        _three,
      );
    });

    test('rejects missing, non-integer and non-positive caps', () {
      for (final bad in <Map<String, dynamic>>[
        {'week_cap': 3},
        {'week_cap': '3', 'month_cap': 12},
        {'week_cap': 0, 'month_cap': 12},
        {'week_cap': 3, 'month_cap': -1},
        {'week_cap': 2.5, 'month_cap': 12},
      ]) {
        expect(ManualBudgetLimits.fromPayload(bad), isNull, reason: '$bad');
      }
    });

    test('fromPayloads skips other kinds and unusable configs', () {
      expect(
        ManualBudgetLimits.fromPayloads([
          {'kind': 'manual_workout', 'week_cap': 9, 'month_cap': 9},
          {'kind': kManualBudgetConfigKind, 'week_cap': 0, 'month_cap': 9},
          {'kind': kManualBudgetConfigKind, 'week_cap': 3, 'month_cap': 12},
        ]),
        _three,
      );
      expect(ManualBudgetLimits.fromPayloads(const []), isNull);
    });

    test('equal caps compare equal', () {
      expect(
        _three == const ManualBudgetLimits(weekCap: 3, monthCap: 12),
        isTrue,
      );
      expect(_three == _one, isFalse);
      expect(
        _three.hashCode,
        const ManualBudgetLimits(weekCap: 3, monthCap: 12).hashCode,
      );
    });
  });

  test('countManualBudget judges exhaustion against the given caps', () {
    final entries = [manualEntry('2026-07-13'), manualEntry('2026-07-14')];
    final date = DateTime(2026, 7, 13);
    expect(countManualBudget(entries, date).exhausted, isTrue);
    expect(countManualBudget(entries, date, limits: _three).exhausted, isFalse);
  });
}
