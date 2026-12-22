import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/services/storage_service.dart';
import 'package:workout_app/site/sample_history.dart';

void main() {
  final now = DateTime(2026, 3, 20, 9);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    StorageService.resetForTesting();
    await StorageService.init();
  });

  test('fills an empty store, ending two days ago', () async {
    await seedSampleHistory(StorageService.instance, now);
    final dates = await StorageService.instance.getAllWorkoutDates();
    expect(dates, hasLength(kSampleSessions));
    expect(
      await StorageService.instance.getLastWorkoutDate(),
      DateTime(2026, 3, 18),
    );
  });

  test('a second visit adds nothing', () async {
    await seedSampleHistory(StorageService.instance, now);
    await seedSampleHistory(
      StorageService.instance,
      now.add(const Duration(days: 9)),
    );
    final dates = await StorageService.instance.getAllWorkoutDates();
    expect(dates, hasLength(kSampleSessions));
  });
}
