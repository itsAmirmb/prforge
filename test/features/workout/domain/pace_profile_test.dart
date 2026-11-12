import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/features/workout/domain/duration_estimate.dart';
import 'package:prforge/features/workout/domain/pace_profile.dart';

void main() {
  final start = DateTime(2026, 1, 1, 10);

  /// A session where each exercise's sets finish [gaps] seconds apart.
  PaceSession session(Map<int, List<int>> gapsByExercise) {
    var t = start;
    final sets = <PaceSample>[];
    for (final e in gapsByExercise.entries) {
      for (final gap in e.value) {
        t = t.add(Duration(seconds: gap));
        sets.add(PaceSample(exerciseId: e.key, completedAt: t));
      }
    }
    return PaceSession(startedAt: start, sets: sets);
  }

  test('learns the average seconds per set for each exercise', () {
    final pace = buildPaceProfile([
      session({1: [100, 200, 300], 2: [60, 60, 60]}),
    ]);
    expect(pace.secondsFor(1), 200);
    expect(pace.secondsFor(2), 60);
  });

  test('an exercise without enough history uses the overall average', () {
    final pace = buildPaceProfile([
      session({1: [100, 100, 100], 2: [200]}),
    ]);
    expect(pace.secondsFor(2), 125);
  });

  test('no history, or too little, means use the formula', () {
    expect(PaceProfile.empty.isEmpty, isTrue);
    expect(buildPaceProfile([session({1: [100, 100]})]).isEmpty, isTrue);
  });

  test('sets ticked together are ignored, long breaks are capped', () {
    final pace = buildPaceProfile([
      session({1: [3, 3, 100, 100, 100, 5000]}),
    ]);
    // 100, 100, 100 and the capped 1200: the quick ticks do not count.
    expect(pace.secondsFor(1), 400);
  });

  test('the estimate follows the exercises of the day, not the old plan', () {
    final pace = buildPaceProfile([
      session({1: [300, 300, 300], 2: [60, 60, 60]}),
    ]);
    EstimateSet set(int e) => EstimateSet(exerciseId: e, reps: 10);
    expect(
        estimateDuration([set(1), set(1)], defaultRest: 90, pace: pace),
        const Duration(seconds: 600));
    expect(
        estimateDuration([set(2), set(2)], defaultRest: 90, pace: pace),
        const Duration(seconds: 120));
  });

  test('remaining time subtracts what the next set already took', () {
    final pace = buildPaceProfile([
      session({1: [300, 300, 300]}),
    ]);
    final todo = [EstimateSet(exerciseId: 1), EstimateSet(exerciseId: 1)];
    expect(
        estimateRemaining(todo,
            defaultRest: 90,
            pace: pace,
            sinceLastSet: const Duration(seconds: 100)),
        const Duration(seconds: 500));
  });
}
