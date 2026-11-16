import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/core/database/app_database.dart';
import 'package:prforge/features/programs/data/prescription_repository.dart';
import 'package:prforge/features/workout/data/session_repository.dart';
import 'package:prforge/features/workout/domain/duration_estimate.dart';

void main() {
  late AppDatabase db;
  late int dayId;
  late int benchPrescription;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    final programId = await db
        .into(db.programs)
        .insert(ProgramsCompanion.insert(name: 'PPL'));
    dayId = await db.into(db.workoutDays).insert(WorkoutDaysCompanion.insert(
        programId: programId, name: 'Push', orderIndex: 0));
    Future<int> add(String name, int order) async {
      final exercise = await db
          .into(db.exercises)
          .insert(ExercisesCompanion.insert(name: name));
      return db.into(db.exercisePrescriptions).insert(
          ExercisePrescriptionsCompanion.insert(
              workoutDayId: dayId,
              exerciseId: exercise,
              orderIndex: order,
              targetSets: const Value(3),
              targetReps: const Value(10)));
    }

    benchPrescription = await add('Bench', 0);
    await add('Fly', 1);
  });

  tearDown(() => db.close());

  Future<List<SetLog>> startedSets() async {
    final id = await SessionRepository(db).startSession(dayId);
    return (db.select(db.setLogs)..where((l) => l.sessionId.equals(id))).get();
  }

  test('exercises are enabled by default and all start', () async {
    expect((await startedSets()).length, 6);
  });

  test('a disabled exercise is skipped but keeps its settings', () async {
    final repo = PrescriptionRepository(db);
    await repo.setEnabled(benchPrescription, false);

    final sets = await startedSets();
    expect(sets.length, 3);
    expect(sets.every((s) => s.prescriptionId != benchPrescription), isTrue);

    final row = await (db.select(db.exercisePrescriptions)
          ..where((p) => p.id.equals(benchPrescription)))
        .getSingle();
    expect(row.isEnabled, isFalse);
    expect(row.targetSets, 3);
    expect(row.targetReps, 10);
  });

  test('enabling it again brings it back', () async {
    final repo = PrescriptionRepository(db);
    await repo.setEnabled(benchPrescription, false);
    await repo.setEnabled(benchPrescription, true);
    expect((await startedSets()).length, 6);
  });

  test('the estimate leaves disabled exercises out', () async {
    final repo = PrescriptionRepository(db);
    final all = await db.select(db.exercisePrescriptions).get();
    expect(estimateSetsForPlan(all, const {}).length, 6);

    await repo.setEnabled(benchPrescription, false);
    final after = await db.select(db.exercisePrescriptions).get();
    expect(estimateSetsForPlan(after, const {}).length, 3);
  });
}
