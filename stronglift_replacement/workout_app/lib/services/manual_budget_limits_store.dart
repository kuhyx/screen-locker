// phone-slot: not-shared-storage
/// Where the last manual-workout caps heard from the PC are kept, so the form
/// still uses them with no network (shared_preferences).
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_app/models/manual_workout.dart';

/// The preferences key of the last weekly cap the PC published.
const String kManualWeekCapKey = 'manual_budget_week_cap_v1';

/// The preferences key of the last 30-day cap the PC published.
const String kManualMonthCapKey = 'manual_budget_month_cap_v1';

/// Reads and writes the last caps; an interface so screen tests need no
/// platform channel.
abstract class ManualBudgetLimitsStore {
  /// The last caps the PC published, or null when none was ever heard.
  Future<ManualBudgetLimits?> load();

  /// Remembers [limits] for the next time the PC cannot be reached.
  Future<void> save(ManualBudgetLimits limits);
}

/// The real store, over `SharedPreferencesAsync` (resolved on first use).
class PrefsManualBudgetLimitsStore implements ManualBudgetLimitsStore {
  /// Creates a store over [prefs], defaulting to a fresh async instance.
  PrefsManualBudgetLimitsStore([SharedPreferencesAsync? prefs])
    : _prefs = prefs;

  SharedPreferencesAsync? _prefs;

  SharedPreferencesAsync get _resolved => _prefs ??= SharedPreferencesAsync();

  @override
  Future<ManualBudgetLimits?> load() async {
    final week = await _resolved.getInt(kManualWeekCapKey);
    final month = await _resolved.getInt(kManualMonthCapKey);
    if (week == null || month == null) return null;
    if (week < 1 || month < 1) {
      debugPrint(
        'ManualBudgetLimitsStore: stored caps $week/$month are not usable — '
        'using the built-in defaults until the PC is reached.',
      );
      return null;
    }
    return ManualBudgetLimits(weekCap: week, monthCap: month);
  }

  @override
  Future<void> save(ManualBudgetLimits limits) async {
    await _resolved.setInt(kManualWeekCapKey, limits.weekCap);
    await _resolved.setInt(kManualMonthCapKey, limits.monthCap);
  }
}

/// A store that keeps its caps in memory only; the default under test.
class MemoryManualBudgetLimitsStore implements ManualBudgetLimitsStore {
  /// Creates a store, optionally already holding [saved].
  MemoryManualBudgetLimitsStore([this.saved]);

  /// What was last saved.
  ManualBudgetLimits? saved;

  @override
  Future<ManualBudgetLimits?> load() async => saved;

  @override
  Future<void> save(ManualBudgetLimits limits) async => saved = limits;
}
