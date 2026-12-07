import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/core/database/app_database.dart';
import 'package:prforge/features/exercises/data/exercise_repository.dart';

void main() {
  late AppDatabase db;
  late ExerciseRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ExerciseRepository(db);
  });
  tearDown(() => db.close());

  Future<Exercise> read(int id) =>
      (db.select(db.exercises)..where((e) => e.id.equals(id))).getSingle();

  test('exercises count in progress by default', () async {
    final id = await repo.add(name: 'Bench');
    expect((await read(id)).isTracked, isTrue);
  });

  test('setTracked turns counting off without touching the exercise', () async {
    final id = await repo.add(name: 'Bench', category: 'Chest');
    await repo.setTracked(id, false);

    final exercise = await read(id);
    expect(exercise.isTracked, isFalse);
    expect(exercise.name, 'Bench');
    expect(exercise.category, 'Chest');
  });

  test('turning counting back on restores it', () async {
    final id = await repo.add(name: 'Bench', isTracked: false);
    expect((await read(id)).isTracked, isFalse);

    await repo.setTracked(id, true);
    expect((await read(id)).isTracked, isTrue);
  });

  test('editing an exercise keeps the chosen tracking', () async {
    final id = await repo.add(name: 'Bench');
    await repo.update(
      id,
      name: 'Bench Press',
      category: null,
      equipment: null,
      notes: null,
      isBodyweight: false,
      isTracked: false,
    );

    final exercise = await read(id);
    expect(exercise.name, 'Bench Press');
    expect(exercise.isTracked, isFalse);
  });
}
