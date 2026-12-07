import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/core/database/app_database.dart';
import 'package:prforge/features/progress/domain/overview.dart';
import 'package:prforge/features/progress/domain/progress.dart';
import 'package:prforge/features/progress/domain/progress_chart.dart';

// Monday.
final start = DateTime(2026, 1, 5);
final now = DateTime(2026, 2, 2, 12);

SessionPoint point(int session, int day,
        {double weight = 60, int reps = 10, int sets = 3}) =>
    SessionPoint(
      sessionId: session,
      date: start.add(Duration(days: day)),
      maxWeight: weight,
      bestRepsAtMax: reps,
      totalReps: reps * sets,
      volumeKg: weight * reps * sets,
      sets: sets,
      segments: const [],
      bestE1rm: estimatedOneRepMax(weight, reps),
    );

Exercise exercise(int id, String name, {bool tracked = true}) => Exercise(
    id: id,
    name: name,
    isBodyweight: false,
    isArchived: false,
    isTracked: tracked);

Overview overview(Map<int, List<SessionPoint>> points,
        {ChartRange range = ChartRange.all,
        Set<int> untracked = const {}}) =>
    buildOverview(
      AllProgress(
        byExercise: {
          for (final e in points.entries)
            e.key: ExerciseProgress(points: e.value, records: const []),
        },
        exercises: {
          for (final k in points.keys)
            k: exercise(k, 'Ex $k', tracked: !untracked.contains(k)),
        },
      ),
      range: range,
      now: now,
      firstWeekday: DateTime.monday,
    );

void main() {
  test('a workout counts once, whatever its exercises', () {
    final o = overview({
      1: [point(1, 0), point(2, 7)],
      2: [point(1, 0), point(2, 7)],
    });
    expect(o.workouts, 2);
    expect(o.sets, 12);
  });

  test('a workout counts once even when every exercise is left out', () {
    final o = overview({
      1: [point(1, 0), point(2, 7)],
      2: [point(3, 14)],
    }, untracked: {2});
    // Session 3 only has the left-out exercise, but it is still a workout.
    expect(o.workouts, 3);
    expect(o.sets, 6); // only exercise 1
    expect(o.volumeKg, 60 * 10 * 3 * 2);
  });

  test('left-out exercises are not in trends, records or strength', () {
    final o = overview({
      1: [point(1, 0), point(2, 7, weight: 66)],
      2: [point(1, 0), point(2, 7, weight: 200)],
    }, untracked: {2});
    expect([for (final t in o.trends) t.exercise.id], [1]);
    expect(o.strengthExercises, 1);
    expect(o.records, 1);
  });

  test('weeks are filled in, a missed week is zero', () {
    final o = overview({
      1: [point(1, 0), point(2, 21)],
    });
    expect([for (final w in o.weeks) w.workouts], [1, 0, 0, 1, 0]);
    expect(o.weeks.last.start, DateTime(2026, 2, 2));
    // The week in progress is left out of the chart and the average.
    expect(o.completedWeeks.length, 4);
    expect(o.weeklySeries(LoadMetric.workouts).length, 4);
    expect(o.workoutsPerWeek, closeTo(0.5, 0.0001));
  });

  test('strength: each exercise counts the same, whatever its weight', () {
    final o = overview({
      // 60x10 -> 66x10: +10%
      1: [point(1, 0), point(2, 7, weight: 66)],
      // 100x10 -> 100x10: 0%
      2: [point(1, 0, weight: 100), point(2, 7, weight: 100)],
    });
    expect(o.strengthExercises, 2);
    expect(o.strengthChange, closeTo(5, 0.0001));
  });

  test('one session in the period gives no change and sorts last', () {
    final o = overview({
      1: [point(1, 0)],
      2: [point(1, 0), point(2, 7, weight: 70)],
    });
    expect(o.trends.first.exercise.id, 2);
    expect(o.trends.last.change, isNull);
    expect(o.strengthExercises, 1);
  });

  test('new bests are counted, the first session is not one', () {
    final o = overview({
      1: [point(1, 0), point(2, 7, weight: 62.5), point(3, 14, weight: 60)],
    });
    expect(o.records, 1);
  });

  test('a range leaves out older sessions', () {
    final o = overview({
      1: [point(1, 0), point(2, 27)],
    }, range: ChartRange.month);
    // Jan 5 is 28 days before Feb 2: inside 30 days; use a shorter check.
    expect(o.workouts, 2);
    final far = overview({
      1: [point(1, -60), point(2, 27)],
    }, range: ChartRange.month);
    expect(far.workouts, 1);
  });

  test('no history gives an empty overview', () {
    final o = overview({});
    expect(o.workouts, 0);
    expect(o.weeks, isEmpty);
    expect(o.strengthChange, isNull);
  });
}
