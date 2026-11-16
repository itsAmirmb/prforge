import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/features/progress/domain/plateau.dart';
import 'package:prforge/features/progress/domain/progress.dart';

final start = DateTime(2026, 1, 1);

SessionPoint point(int session, int dayOffset, double? weight,
        {double volume = 1800, List<Segment> segments = const []}) =>
    SessionPoint(
      sessionId: session,
      date: start.add(Duration(days: dayOffset)),
      maxWeight: weight,
      bestRepsAtMax: 8,
      totalReps: 24,
      volumeKg: volume,
      sets: 3,
      segments: segments,
    );

DateTime day(int offset) => start.add(Duration(days: offset));

void main() {
  test('same top weight for 3 sessions over 3 weeks is a plateau', () {
    final p = detectPlateau(
      [point(1, 0, 60), point(2, 7, 62.5), point(3, 14, 62.5), point(4, 21, 62.5)],
      now: day(22),
    )!;
    expect(p.weight, 62.5);
    expect(p.sessions, 3);
    expect(p.weeks, 2); // day 7 to day 22 = 15 days
  });

  test('a recent increase resets it', () {
    expect(
        detectPlateau(
            [point(1, 0, 60), point(2, 7, 60), point(3, 14, 62.5)],
            now: day(21)),
        isNull);
  });

  test('too few sessions or too short a time is not a plateau', () {
    expect(detectPlateau([point(1, 0, 60), point(2, 7, 60)], now: day(30)),
        isNull);
    expect(
        detectPlateau(
            [point(1, 0, 60), point(2, 2, 60), point(3, 4, 60)], now: day(6)),
        isNull);
  });

  test('already planning a heavier weight today hides it', () {
    final points = [point(1, 0, 60), point(2, 7, 60), point(3, 14, 60)];
    expect(detectPlateau(points, now: day(21)), isNotNull);
    expect(detectPlateau(points, now: day(21), currentWeight: 62.5), isNull);
    expect(detectPlateau(points, now: day(21), currentWeight: 60), isNotNull);
  });

  test('bodyweight and empty history never plateau', () {
    expect(detectPlateau(const [], now: day(30)), isNull);
    expect(
        detectPlateau(
            [point(1, 0, null), point(2, 7, null), point(3, 14, null)],
            now: day(30)),
        isNull);
  });

  test('more reps at the same weight is progress, not a plateau', () {
    final points = [
      point(1, 0, 60, volume: 1500),
      point(2, 7, 60, volume: 1650),
      point(3, 14, 60, volume: 1800),
      point(4, 21, 60, volume: 1800),
    ];
    // The plateau starts at session 3, the last one that improved.
    expect(detectPlateau(points, now: day(22)), isNull);
    final p = detectPlateau(points, now: day(35))!;
    expect(p.sessions, 2);
    expect(p.weeks, 3);
  });

  test('a weaker day does not reset a plateau', () {
    final p = detectPlateau([
      point(1, 0, 60, volume: 1800),
      point(2, 7, 60, volume: 1700),
      point(3, 14, 60, volume: 1800),
      point(4, 21, 60, volume: 1750),
    ], now: day(22), minWeeks: 3)!;
    expect(p.sessions, 4);
    expect(p.weeks, 3);
  });

  test('a lower top weight (deload) starts over', () {
    expect(
        detectPlateau([
          point(1, 0, 60),
          point(2, 7, 60),
          point(3, 14, 50),
        ], now: day(30)),
        isNull);
  });

  test('identical sessions are reported as the same numbers', () {
    const same = [(weight: 60.0, reps: 10), (weight: 60.0, reps: 10)];
    const other = [(weight: 60.0, reps: 10), (weight: 60.0, reps: 9)];
    final identical = detectPlateau([
      point(1, 0, 60, segments: same),
      point(2, 7, 60, segments: same),
      point(3, 14, 60, segments: same),
    ], now: day(22))!;
    expect(identical.identical, isTrue);

    final varied = detectPlateau([
      point(1, 0, 60, segments: same),
      point(2, 7, 60, segments: other, volume: 1700),
      point(3, 14, 60, segments: same),
    ], now: day(22))!;
    expect(varied.identical, isFalse);
  });
}
