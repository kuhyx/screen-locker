// The PC's last manual-workout caps survive a restart (shared_preferences).
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:workout_app/models/manual_workout.dart';
import 'package:workout_app/services/manual_budget_limits_store.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('nothing stored yet reads as null', () async {
    expect(await PrefsManualBudgetLimitsStore().load(), isNull);
  });

  test('saves and reloads the caps', () async {
    const limits = ManualBudgetLimits(weekCap: 3, monthCap: 12);
    await PrefsManualBudgetLimitsStore().save(limits);
    expect(await PrefsManualBudgetLimitsStore().load(), limits);
  });

  test('half-stored or unusable caps read as null', () async {
    final prefs = SharedPreferencesAsync();
    await prefs.setInt(kManualWeekCapKey, 3);
    expect(await PrefsManualBudgetLimitsStore(prefs).load(), isNull);
    await prefs.setInt(kManualMonthCapKey, 0);
    expect(await PrefsManualBudgetLimitsStore(prefs).load(), isNull);
  });

  test('the memory store round-trips', () async {
    final store = MemoryManualBudgetLimitsStore();
    expect(await store.load(), isNull);
    await store.save(ManualBudgetLimits.defaults);
    expect(await store.load(), ManualBudgetLimits.defaults);
  });
}
