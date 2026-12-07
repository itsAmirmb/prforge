import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/state_views.dart';
import '../../exercises/presentation/exercise_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/overview.dart';
import '../domain/plateau.dart';
import '../domain/progress_chart.dart';
import 'exercise_progress_screen.dart';
import 'progress_chart.dart';
import 'progress_providers.dart';

/// Overall progress over all exercises: strength, training load per week and
/// how every exercise moved.
class OverviewScreen extends ConsumerStatefulWidget {
  const OverviewScreen({super.key});

  @override
  ConsumerState<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends ConsumerState<OverviewScreen> {
  ChartRange _range = ChartRange.threeMonths;
  LoadMetric _load = LoadMetric.volume;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(allProgressProvider);
    final calendar = ref.watch(calendarProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Progress')),
      body: async.when(
        loading: () => const LoadingState(),
        error: (e, _) => ErrorState(e),
        data: (all) {
          if (all.byExercise.isEmpty) {
            return const EmptyState(
                icon: Icons.insights,
                message: 'Finish a workout to see your progress here.');
          }
          final now = DateTime.now();
          final o = buildOverview(all,
              range: _range, now: now, firstWeekday: firstWeekdayOf(calendar));
          return ListView(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
            children: [
              SegmentedButton<ChartRange>(
                showSelectedIcon: false,
                segments: [
                  for (final r in ChartRange.values)
                    ButtonSegment(value: r, label: Text(r.label)),
                ],
                selected: {_range},
                onSelectionChanged: (s) => setState(() => _range = s.first),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (o.workouts == 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Center(
                      child: Text('No workouts in the ${_range.description}.')),
                )
              else ...[
                _StrengthCard(overview: o),
                const SizedBox(height: AppSpacing.sm),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Tile(
                          label: 'Workouts',
                          value: '${o.workouts}',
                          note: '${o.workoutsPerWeek.toStringAsFixed(1)} / week'),
                      const SizedBox(width: AppSpacing.sm),
                      _Tile(
                          label: 'Volume',
                          value: '${formatChartValue(o.volumeKg)} kg',
                          note: '${o.sets} sets'),
                      const SizedBox(width: AppSpacing.sm),
                      _Tile(
                          label: 'New bests',
                          value: '${o.records}',
                          note: 'counted exercises'),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text('Per week', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  children: [
                    for (final m in LoadMetric.values)
                      ChoiceChip(
                        label: Text(m.label),
                        selected: m == _load,
                        onSelected: (_) => setState(() => _load = m),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (o.weeklySeries(_load).isEmpty)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(
                        child: Text('The chart starts once a week is over.',
                            style: Theme.of(context).textTheme.bodyMedium)),
                  )
                else
                  ProgressChart(
                      series: o.weeklySeries(_load),
                      unit: _load.unit,
                      calendar: calendar),
                const SizedBox(height: AppSpacing.xs),
                Text('Each point is a finished calendar week (this week is '
                    'left out until it is over); a week without training '
                    'shows as zero.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: AppSpacing.lg),
                Text('Exercises', style: Theme.of(context).textTheme.titleMedium),
                if (o.trends.isEmpty)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Text(
                        all.exercises.values.any((e) => e.isTracked)
                            ? 'No exercises in the ${_range.description}.'
                            : 'No exercises are counted in progress. Turn '
                                'counting on in an exercise\'s settings.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant)),
                  )
                else
                  for (final t in o.trends)
                    _TrendRow(
                      trend: t,
                      stalled: detectPlateau(
                              all.byExercise[t.exercise.id]!.points,
                              now: now) !=
                          null,
                    ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The one number for overall strength: the average change of the estimated
/// 1RM. The direction is shown by an arrow too, not only by colour.
class _StrengthCard extends StatelessWidget {
  const _StrengthCard({required this.overview});

  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = overview.strengthChange;
    final up = c != null && c > 0.05, down = c != null && c < -0.05;
    final color = up ? scheme.success : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(
              up
                  ? Icons.trending_up
                  : (down ? Icons.trending_down : Icons.trending_flat),
              size: 32,
              color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    c == null
                        ? '—'
                        : '${up ? '+' : (down ? '−' : '')}${c.abs().toStringAsFixed(1)}%',
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(color: c == null ? null : color)),
                Text(
                    c == null
                        ? 'Strength: needs two sessions of an exercise in this period'
                        : 'Strength: average estimated 1RM change over '
                            '${overview.strengthExercises} exercise'
                            '${overview.strengthExercises == 1 ? '' : 's'}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value, required this.note});

  final String label, value, note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: theme.textTheme.titleLarge),
            Text(label, style: theme.textTheme.bodyMedium),
            Text(note,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _TrendRow extends ConsumerWidget {
  const _TrendRow({required this.trend, required this.stalled});

  final ExerciseTrend trend;
  final bool stalled;

  Future<void> _untrack(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(exerciseRepositoryProvider);
    // Captured before the write: the row disappears as soon as the progress
    // stream refreshes, but the SnackBar (with Undo) must still show.
    final messenger = ScaffoldMessenger.of(context);
    await repo.setTracked(trend.exercise.id, false);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text('"${trend.exercise.name}" is not counted in progress'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => repo.setTracked(trend.exercise.id, true),
        ),
      ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = trend.change;
    final up = c != null && c.delta > 0.0001, down = c != null && c.delta < -0.0001;
    final percent = c?.percent;
    final sign = up ? '+' : (down ? '−' : '');
    final what = trend.metric == ProgressMetric.e1rm ? 'Est. 1RM' : 'Reps';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(trend.exercise.name),
      subtitle: Text([
        '${trend.sessions} session${trend.sessions == 1 ? '' : 's'}',
        if (trend.records > 0)
          '${trend.records} new best${trend.records == 1 ? '' : 's'}',
        if (stalled) 'stalled',
      ].join(' · ')),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c == null)
            Text('—',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: scheme.onSurfaceVariant))
          else
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                        up
                            ? Icons.trending_up
                            : (down ? Icons.trending_down : Icons.trending_flat),
                        size: 18,
                        color: up ? scheme.success : scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(
                        percent == null
                            ? '$sign${formatChartValue(c.delta.abs())}'
                            : '$sign${percent.abs().toStringAsFixed(1)}%',
                        style: theme.textTheme.titleSmall?.copyWith(
                            color: up ? scheme.success : null)),
                  ],
                ),
                Text(what,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          PopupMenuButton<String>(
            tooltip: 'Progress options',
            onSelected: (_) => _untrack(context, ref),
            itemBuilder: (_) => const [
              PopupMenuItem(
                  value: 'untrack',
                  child: Text("Don't count in progress")),
            ],
          ),
        ],
      ),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ExerciseProgressScreen(exercise: trend.exercise))),
    );
  }
}
