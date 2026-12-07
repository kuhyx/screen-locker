// manualDeloadTo: one sheet session's stepper edits share one event row, are
// clamped to [floor, session start], and stamp the gap-deload guard.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workout_app/services/backup_service.dart';
import 'package:workout_app/services/storage_service.dart';

import '_deload_test_fixtures.dart';

StorageService get _svc => StorageService.instance;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory backupDir;

  setUp(() async {
    backupDir = await Directory.systemTemp.createTemp('target_backup');
    BackupService.baseDir = backupDir.path;
    StorageService.resetForTesting();
    await StorageService.init();
    await _svc.replaceExerciseState(deloadState(weight: 15, reps: 24));
  });

  tearDown(() async {
    BackupService.baseDir = kBackupDir;
    await backupDir.delete(recursive: true);
  });

  Future<ManualDeloadResult> lower(
    TargetEditSession s,
    double w,
    int r, {
    DeloadSource source = DeloadSource.workout,
  }) => _svc.manualDeloadTo(
    'Deload Lift',
    weight: w,
    reps: r,
    source: source,
    session: s,
  );

  test('six taps make one event from the opened target to the last', () async {
    final s = TargetEditSession(fromWeight: 15, fromReps: 24);
    for (var r = 23; r >= 18; r--) {
      expect((await lower(s, 15, r)).applied, isTrue);
    }
    final events = await _svc.getProgressionEvents(exercise: 'Deload Lift');
    expect(events, hasLength(1));
    final e = events.single;
    expect((e.fromWeight, e.fromReps, e.toWeight, e.toReps), (15, 24, 15, 18));
    expect((e.kind, e.source), (kManualDeloadKind, 'workout'));
    final stored = (await _svc.getExerciseState('Deload Lift'))!;
    expect((stored.weight, stored.reps), (15, 18));
    expect((stored.successStreak, stored.failStreak), (0, 0));
    expect(stored.lastDeloadedAt, isNotNull);
  });

  test('a new session logs a new event from the current target', () async {
    await lower(TargetEditSession(fromWeight: 15, fromReps: 24), 15, 20);
    await lower(TargetEditSession(fromWeight: 15, fromReps: 20), 12.5, 20);
    final events = await _svc.getProgressionEvents();
    expect(events, hasLength(2));
    expect((events.first.fromWeight, events.first.toWeight), (15, 12.5));
    expect((events.last.fromReps, events.last.toReps), (24, 20));
  });

  test('values clamp to 1 rep, 0 kg and the session start', () async {
    final s = TargetEditSession(fromWeight: 15, fromReps: 24);
    var r = await lower(s, -5, 0);
    expect((r.state!.weight, r.state!.reps), (0, 1));
    r = await lower(s, 99, 99);
    expect((r.state!.weight, r.state!.reps), (15, 24));
  });

  test('stepping back to the opened target removes the event', () async {
    final s = TargetEditSession(fromWeight: 15, fromReps: 24);
    await lower(s, 15, 23);
    await lower(s, 15, 24);
    expect(await _svc.getProgressionEvents(), isEmpty);
    await lower(s, 15, 22);
    expect(await _svc.getProgressionEvents(), hasLength(1));
  });

  test('the settings source is recorded', () async {
    final s = TargetEditSession(fromWeight: 15, fromReps: 24);
    await lower(s, 15, 20, source: DeloadSource.settings);
    expect((await _svc.getProgressionEvents()).single.source, 'settings');
  });

  test('an exercise with no saved state is refused with a reason', () async {
    final r = await _svc.manualDeloadTo(
      'Nope',
      weight: 1,
      reps: 1,
      source: DeloadSource.workout,
      session: TargetEditSession(fromWeight: 5, fromReps: 5),
    );
    expect(r.applied, isFalse);
    expect(r.reason, contains('Nope'));
  });
}
