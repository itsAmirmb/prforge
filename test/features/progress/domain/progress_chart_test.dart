import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/features/progress/domain/progress.dart';
import 'package:prforge/features/progress/domain/progress_chart.dart';

final start = DateTime(2026, 1, 1);

SessionPoint point(int day,
        {double? weight = 60,
        int totalReps = 24,
        double volume = 1440,
        double? e1rm}) =>
    SessionPoint(
      sessionId: day,
      date: start.add(Duration(days: day)),
      maxWeight: weight,
      bestRepsAtMax: 8,
      totalReps: totalReps,
      volumeKg: volume,
      sets: 3,
      segments: const [],
      bestE1rm: e1rm,
    );

void main() {
  group('estimated one-rep max', () {
    test('Epley formula, a single is the weight itself', () {
      expect(estimatedOneRepMax(100, 1), 100);
      expect(estimatedOneRepMax(60, 10), closeTo(80, 0.0001));
      expect(estimatedOneRepMax(100, 5), closeTo(116.6667, 0.001));
    });

    test('no weight, no reps or too many reps gives none', () {
      expect(estimatedOneRepMax(null, 8), isNull);
      expect(estimatedOneRepMax(0, 8), isNull);
      expect(estimatedOneRepMax(60, 0), isNull);
      expect(estimatedOneRepMax(60, 13), isNull);
    });
  });

  group('series', () {
    final now = start.add(const Duration(days: 100));

    test('skips sessions without a value', () {
      final series = buildSeries(
          [point(0, e1rm: 80), point(10), point(20, e1rm: 85)],
          ProgressMetric.e1rm,
          range: ChartRange.all,
          now: now);
      expect([for (final p in series) p.value], [80, 85]);
    });

    test('marks new bests, not the first session or a repeat', () {
      final series = buildSeries([
        point(0, weight: 60),
        point(7, weight: 62.5),
        point(14, weight: 62.5),
        point(21, weight: 60),
        point(28, weight: 65),
      ], ProgressMetric.maxWeight, range: ChartRange.all, now: now);
      expect([for (final p in series) p.isBest],
          [false, true, false, false, true]);
    });

    test('a range cuts the series but keeps judging bests over all history',
        () {
      final points = [
        point(0, weight: 100),
        point(60, weight: 90),
        point(90, weight: 95),
      ];
      final series = buildSeries(points, ProgressMetric.maxWeight,
          range: ChartRange.month, now: now);
      // Only day 90 is within 30 days of day 100; 95 is not above the old 100.
      expect(series.length, 1);
      expect(series.single.value, 95);
      expect(series.single.isBest, isFalse);
    });

    test('volume and reps need a positive value', () {
      final series = buildSeries(
          [point(0, volume: 0, totalReps: 0), point(7, volume: 1000)],
          ProgressMetric.volume,
          range: ChartRange.all,
          now: now);
      expect(series.length, 1);
    });
  });

  group('change', () {
    List<ChartPoint> pts(List<double> v) => [
          for (var i = 0; i < v.length; i++)
            ChartPoint(
                date: start.add(Duration(days: i * 7)),
                value: v[i],
                isBest: false),
        ];

    test('difference and percent between first and last', () {
      final c = changeOver(pts([80, 82, 84]))!;
      expect(c.delta, 4);
      expect(c.percent, closeTo(5, 0.0001));
    });

    test('needs two points', () {
      expect(changeOver(pts([80])), isNull);
      expect(changeOver(const []), isNull);
    });

    test('a drop is negative', () {
      expect(changeOver(pts([100, 90]))!.delta, -10);
    });
  });

  test('chart values are formatted compactly', () {
    expect(formatChartValue(83.333), '83.3');
    expect(formatChartValue(80), '80');
    expect(formatChartValue(1249.6), '1250');
    expect(formatChartValue(62.5), '62.5');
  });
}
