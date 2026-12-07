import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/core/database/app_database.dart';
import 'package:prforge/features/exercises/data/exercise_repository.dart';
import 'package:prforge/features/progress/data/progress_repository.dart';

void main() {
  late AppDatabase db;
  late ProgressRepository progress;
  late ExerciseRepository exercises;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    progress = ProgressRepository(db);
    exercises = ExerciseRepository(db);
  });
  tearDown(() => db.close());

  Future<({int exercise, int session})> seed() async {
    final exerciseId = await db
        .into(db.exercises)
        .insert(ExercisesCompanion.insert(name: 'Bench'));
    final sessionId = await db.into(db.workoutSessions).insert(
          WorkoutSessionsCompanion.insert(
            startedAt: DateTime(2026, 1, 5, 9),
            completedAt: Value(DateTime(2026, 1, 5, 10)),
            status: const Value(SessionStatus.completed),
          ),
        );
    await db.into(db.setLogs).insert(
          SetLogsCompanion.insert(
            sessionId: sessionId,
            exerciseId: exerciseId,
            setIndex: 0,
            weightKg: const Value(60),
            reps: const Value(8),
            isCompleted: const Value(true),
          ),
        );
    return (exercise: exerciseId, session: sessionId);
  }

  test('turning counting off refreshes the overall progress stream', () async {
    final ids = await seed();
    final events = StreamIterator(progress.watchAll());

    expect(await events.moveNext(), isTrue);
    expect(events.current.exercises[ids.exercise]!.isTracked, isTrue);
    expect(events.current.byExercise, contains(ids.exercise));

    await exercises.setTracked(ids.exercise, false);

    // The query joins the exercise, so its settings changes reach the tab
    // without reopening it.
    expect(await events.moveNext(), isTrue);
    expect(events.current.exercises[ids.exercise]!.isTracked, isFalse);
    // The history is still there; only the overview leaves it out.
    expect(events.current.byExercise, contains(ids.exercise));

    await events.cancel();
  });
}
