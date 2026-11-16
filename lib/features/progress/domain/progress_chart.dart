import 'progress.dart';

/// What the progress chart shows per session.
enum ProgressMetric {
  /// Estimated one-rep max of the best set: the usual single number for
  /// strength progress, because it counts weight and reps together.
  e1rm('Est. 1RM', 'kg'),
  maxWeight('Max weight', 'kg'),
  volume('Volume', 'kg'),
  reps('Reps', 'reps');

  const ProgressMetric(this.label, this.unit);

  final String label;
  final String unit;

  /// The value of [p], null when the session has none for this metric (for
  /// example a bodyweight exercise has no weight).
  double? valueOf(SessionPoint p) => switch (this) {
        ProgressMetric.e1rm => p.bestE1rm,
        ProgressMetric.maxWeight => p.maxWeight,
        ProgressMetric.volume => p.volumeKg > 0 ? p.volumeKg : null,
        ProgressMetric.reps => p.totalReps > 0 ? p.totalReps.toDouble() : null,
      };
}

/// How far back the chart looks.
enum ChartRange {
  month('1M', 'last month', 30),
  threeMonths('3M', 'last 3 months', 91),
  sixMonths('6M', 'last 6 months', 182),
  year('1Y', 'last year', 365),
  all('All', 'all time', null);

  const ChartRange(this.label, this.description, this.days);

  final String label;
  final String description;

  /// null = no limit.
  final int? days;
}

/// One point of the chart.
class ChartPoint {
  const ChartPoint(
      {required this.date, required this.value, required this.isBest});

  final DateTime date;
  final double value;

  /// A new best for the metric: higher than every earlier session (the very
  /// first session only sets the starting point).
  final bool isBest;
}

/// The chart series for [metric], oldest first. [points] must be oldest
/// first. New bests are judged over the whole history, then the series is cut
/// to [range].
List<ChartPoint> buildSeries(
  List<SessionPoint> points,
  ProgressMetric metric, {
  required ChartRange range,
  required DateTime now,
}) {
  final all = <ChartPoint>[];
  double? best;
  for (final p in points) {
    final v = metric.valueOf(p);
    if (v == null) continue;
    all.add(ChartPoint(
        date: p.date, value: v, isBest: best != null && v > best + 0.0001));
    if (best == null || v > best) best = v;
  }
  final days = range.days;
  if (days == null) return all;
  final from = now.subtract(Duration(days: days));
  return [
    for (final p in all)
      if (!p.date.isBefore(from)) p,
  ];
}

/// How much the metric changed between the first and last point of a series.
class SeriesChange {
  const SeriesChange({required this.delta, required this.percent});

  final double delta;

  /// Null when the starting value is 0.
  final double? percent;
}

SeriesChange? changeOver(List<ChartPoint> series) {
  if (series.length < 2) return null;
  final first = series.first.value;
  final delta = series.last.value - first;
  return SeriesChange(
      delta: delta, percent: first > 0 ? delta / first * 100 : null);
}

/// "83.3", "83", "1250": three significant-looking digits, no clutter.
String formatChartValue(double v) {
  if (v >= 100) return v.round().toString();
  final rounded = (v * 10).round() / 10;
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toStringAsFixed(1);
}
