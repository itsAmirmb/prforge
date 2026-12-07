import '../../../core/database/app_database.dart';
import '../../../core/utils/date_format.dart';
import 'progress.dart';
import 'progress_chart.dart';

/// Every exercise's finished history, for the overview.
class AllProgress {
  const AllProgress({required this.byExercise, required this.exercises});

  static const empty = AllProgress(byExercise: {}, exercises: {});

  final Map<int, ExerciseProgress> byExercise;
  final Map<int, Exercise> exercises;
}

/// What the weekly chart counts.
enum LoadMetric {
  volume('Volume', 'kg'),
  sets('Sets', 'sets'),
  workouts('Workouts', '');

  const LoadMetric(this.label, this.unit);

  final String label;
  final String unit;
}

/// Training done in one calendar week.
class WeekLoad {
  const WeekLoad(this.start, this.volume, this.sets, this.workouts);

  final DateTime start;
  final double volume;
  final int sets;
  final int workouts;

  double valueOf(LoadMetric m) => switch (m) {
        LoadMetric.volume => volume,
        LoadMetric.sets => sets.toDouble(),
        LoadMetric.workouts => workouts.toDouble(),
      };
}

/// How one exercise moved over the period.
class ExerciseTrend {
  const ExerciseTrend({
    required this.exercise,
    required this.metric,
    required this.sessions,
    required this.records,
    required this.change,
  });

  final Exercise exercise;

  /// Estimated 1RM, or total reps for exercises without a weight.
  final ProgressMetric metric;
  final int sessions;

  /// Sessions in the period that beat everything before them.
  final int records;

  /// Null with fewer than two sessions in the period.
  final SeriesChange? change;
}

class Overview {
  const Overview({
    required this.workouts,
    required this.sets,
    required this.volumeKg,
    required this.records,
    required this.weeks,
    required this.currentWeek,
    required this.trends,
    required this.strengthChange,
    required this.strengthExercises,
  });

  final int workouts;
  final int sets;
  final double volumeKg;

  /// New bests in the period, over the exercises that count in progress.
  final int records;

  /// Oldest first, every week from the first workout to this one (a missed
  /// week shows as zero).
  final List<WeekLoad> weeks;

  /// First day of the week that is still going on.
  final DateTime currentWeek;

  /// [weeks] without the week in progress: it is only partly done, so on a
  /// chart or in an average it would look like a drop.
  List<WeekLoad> get completedWeeks => [
        for (final w in weeks)
          if (w.start != currentWeek) w,
      ];

  /// Biggest gain first; exercises with only one session last.
  final List<ExerciseTrend> trends;

  /// Average % change of the estimated 1RM over the exercises that count in
  /// progress and have one (each exercise counts the same, whatever its
  /// weights). Null without any such exercise that has two sessions in the
  /// period.
  final double? strengthChange;
  final int strengthExercises;

  /// Average over the finished weeks (all of them if none has finished).
  double get workoutsPerWeek {
    final done = completedWeeks;
    final used = done.isEmpty ? weeks : done;
    if (used.isEmpty) return 0;
    return used.fold<int>(0, (n, w) => n + w.workouts) / used.length;
  }

  /// Finished weeks only; empty while the first week is still going on.
  List<ChartPoint> weeklySeries(LoadMetric m) => [
        for (final w in completedWeeks)
          ChartPoint(date: w.start, value: w.valueOf(m), isBest: false),
      ];
}

/// Overall progress over [range] across all exercises.
Overview buildOverview(
  AllProgress all, {
  required ChartRange range,
  required DateTime now,
  required int firstWeekday,
}) {
  final days = range.days;
  final from = days == null ? null : now.subtract(Duration(days: days));
  bool inRange(DateTime d) => from == null || !d.isBefore(from);

  // One date per finished workout, taken from every exercise: a workout counts
  // even when all of its exercises are left out of progress.
  final sessionDates = <int, DateTime>{};
  // Sets and volume, only from the exercises that count in progress.
  final sessions = <int, ({int sets, double volume})>{};
  for (final entry in all.byExercise.entries) {
    final tracked = all.exercises[entry.key]?.isTracked ?? true;
    for (final p in entry.value.points) {
      if (!inRange(p.date)) continue;
      final date = sessionDates[p.sessionId];
      if (date == null || p.date.isBefore(date)) {
        sessionDates[p.sessionId] = p.date;
      }
      if (!tracked) continue;
      final s = sessions[p.sessionId];
      sessions[p.sessionId] = (
        sets: (s?.sets ?? 0) + p.sets,
        volume: (s?.volume ?? 0) + p.volumeKg,
      );
    }
  }

  final byWeek = <DateTime, (double, int, int)>{};
  var sets = 0;
  var volume = 0.0;
  for (final entry in sessionDates.entries) {
    final s = sessions[entry.key];
    final weekVolume = s?.volume ?? 0;
    final weekSets = s?.sets ?? 0;
    sets += weekSets;
    volume += weekVolume;
    final w = startOfWeek(entry.value, firstWeekday);
    final c = byWeek[w] ?? (0.0, 0, 0);
    byWeek[w] = (c.$1 + weekVolume, c.$2 + weekSets, c.$3 + 1);
  }
  final weeks = <WeekLoad>[];
  if (byWeek.isNotEmpty) {
    final first = byWeek.keys.reduce((a, b) => a.isBefore(b) ? a : b);
    final last = startOfWeek(now, firstWeekday);
    for (var w = first; !w.isAfter(last); w = DateTime(w.year, w.month, w.day + 7)) {
      final c = byWeek[w] ?? (0.0, 0, 0);
      weeks.add(WeekLoad(w, c.$1, c.$2, c.$3));
    }
  }

  final trends = <ExerciseTrend>[];
  var records = 0;
  final percents = <double>[];
  for (final entry in all.byExercise.entries) {
    final exercise = all.exercises[entry.key];
    final points = entry.value.points;
    if (exercise == null || !exercise.isTracked || points.isEmpty) continue;
    final metric = points.any((p) => p.bestE1rm != null)
        ? ProgressMetric.e1rm
        : ProgressMetric.reps;
    final series =
        buildSeries(points, metric, range: range, now: now);
    if (series.isEmpty) continue;
    final change = changeOver(series);
    final prs = series.where((p) => p.isBest).length;
    records += prs;
    final percent = change?.percent;
    if (metric == ProgressMetric.e1rm && percent != null) percents.add(percent);
    trends.add(ExerciseTrend(
        exercise: exercise,
        metric: metric,
        sessions: series.length,
        records: prs,
        change: change));
  }
  trends.sort((a, b) {
    final pa = a.change?.percent, pb = b.change?.percent;
    if (pa == null || pb == null) {
      if (pa != null) return -1;
      if (pb != null) return 1;
    } else if (pa != pb) {
      return pb.compareTo(pa);
    }
    return a.exercise.name.compareTo(b.exercise.name);
  });

  return Overview(
    workouts: sessionDates.length,
    sets: sets,
    volumeKg: volume,
    records: records,
    weeks: weeks,
    currentWeek: startOfWeek(now, firstWeekday),
    trends: trends,
    strengthChange: percents.isEmpty
        ? null
        : percents.reduce((a, b) => a + b) / percents.length,
    strengthExercises: percents.length,
  );
}
