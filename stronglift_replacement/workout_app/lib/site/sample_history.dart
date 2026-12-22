/// Invented history for the browser version, so history and chart are not
/// empty on a first visit. Nothing here comes from a real log.
library;

import 'dart:math';

import 'package:workout_app/models/exercise_result.dart';
import 'package:workout_app/models/set_result.dart';
import 'package:workout_app/models/workout_session.dart';
import 'package:workout_app/services/storage_service.dart';

/// How many sessions are made up, alternating between plans A and B.
const int kSampleSessions = 16;

/// Fills an empty [storage] with sessions every few days up to two days before
/// [now], climbing towards the plan's starting weights. Does nothing when any
/// session is already there.
Future<void> seedSampleHistory(StorageService storage, DateTime now) async {
  if (await storage.getLastWorkoutDate() != null) return;
  var type = 'A';
  for (var i = 0; i < kSampleSessions; i++) {
    final back = kSampleSessions - 1 - i;
    final start = DateTime(now.year, now.month, now.day - 2 - back * 3, 18);
    type = i.isEven ? 'A' : 'B';
    final plan = await storage.getCurrentExercises(type);
    final session = WorkoutSession(
      workoutType: type,
      startTime: start,
      endTime: start.add(Duration(minutes: 41 + i * 7 % 13)),
      exercises: [
        for (final exercise in plan)
          ExerciseResult(
            exercise: exercise,
            warmupDone: exercise.hasWarmup,
            sets: [
              for (var set = 0; set < exercise.sets; set++)
                SetResult(
                  targetReps: exercise.reps,
                  // One missed rep now and then, on the last set.
                  doneReps: i % 7 == 4 && set == exercise.sets - 1
                      ? max(exercise.reps - 1, 0)
                      : exercise.reps,
                  weight: max(exercise.weight - 2.5 * (back ~/ 4), 0),
                ),
            ],
          ),
      ],
    );
    await storage.saveSession(
      date: start.toIso8601String().substring(0, 10),
      workoutType: type,
      durationSeconds: session.duration.inSeconds,
      succeeded: session.fullySucceeded,
      json: session.toJsonString(),
    );
  }
  await storage.setLastWorkoutType(type);
}
