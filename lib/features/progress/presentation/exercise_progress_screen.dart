import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/date_format.dart';
import '../../../app/theme.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/state_views.dart';
import '../../exercises/presentation/exercise_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/progress.dart';
import '../domain/progress_chart.dart';
import 'progress_chart.dart';
import 'progress_providers.dart';

String _kg(double v) => '${formatWeight(v)} kg';

class ExerciseProgressScreen extends ConsumerStatefulWidget {
  const ExerciseProgressScreen({super.key, required this.exercise});

  final Exercise exercise;

  @override
  ConsumerState<ExerciseProgressScreen> createState() =>
      _ExerciseProgressScreenState();
}

class _ExerciseProgressScreenState
    extends ConsumerState<ExerciseProgressScreen> {
  ProgressMetric _metric = ProgressMetric.e1rm;
  ChartRange _range = ChartRange.all;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(exerciseProgressProvider(widget.exercise.id));
    return Scaffold(
      appBar: AppBar(title: Text(widget.exercise.name)),
      body: async.when(
        loading: () => const LoadingState(),
        error: (e, _) => ErrorState(e),
        data: (progress) {
          if (progress.isEmpty) {
            return const EmptyState(
                icon: Icons.show_chart,
                message: 'No finished sets for this exercise yet.');
          }
          return _Content(
            exercise: widget.exercise,
            progress: progress,
            metric: _metric,
            range: _range,
            onMetric: (m) => setState(() => _metric = m),
            onRange: (r) => setState(() => _range = r),
          );
        },
      ),
    );
  }
}

class _Content extends ConsumerWidget {
  const _Content({
    required this.exercise,
    required this.progress,
    required this.metric,
    required this.range,
    required this.onMetric,
    required this.onRange,
  });

  final Exercise exercise;
  final ExerciseProgress progress;
  final ProgressMetric metric;
  final ChartRange range;
  final ValueChanged<ProgressMetric> onMetric;
  final ValueChanged<ChartRange> onRange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calendar = ref.watch(calendarProvider);
    final theme = Theme.of(context);
    final points = progress.points;
    final maxWeight = progress.maxWeight;
    final recent = points.reversed.toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xl),
      children: [
        _TrackedBanner(exercise: exercise),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Stat(
                  label: 'Max weight',
                  value: maxWeight == null ? '—' : _kg(maxWeight)),
              const SizedBox(width: AppSpacing.sm),
              _Stat(label: 'Sessions', value: '${points.length}'),
              const SizedBox(width: AppSpacing.sm),
              _Stat(
                  label: 'Total volume',
                  value: _kg(progress.totalVolumeKg.roundToDouble())),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _ProgressSection(
          points: points,
          metric: metric,
          range: range,
          calendar: calendar,
          onMetric: onMetric,
          onRange: onRange,
        ),
        const SizedBox(height: 24),
        Text('Best reps at each weight', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Table(
          columnWidths: const {
            0: FlexColumnWidth(2),
            1: FlexColumnWidth(2),
            2: FlexColumnWidth(1),
          },
          children: [
            TableRow(children: [
              Text('Weight', style: theme.textTheme.labelMedium),
              Text('Best reps', style: theme.textTheme.labelMedium),
              Text('Sets', style: theme.textTheme.labelMedium),
            ]),
            for (final r in progress.records)
              TableRow(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                      r.weight == null ? 'Bodyweight' : _kg(r.weight!)),
                ),
                Text('${r.bestReps}'),
                Text('${r.sets}'),
              ]),
          ],
        ),
        const SizedBox(height: 24),
        Text('Sessions', style: theme.textTheme.titleMedium),
        for (var i = 0; i < recent.length; i++)
          _SessionRow(
            point: recent[i],
            previous: i + 1 < recent.length ? recent[i + 1] : null,
          ),
      ],
    );
  }
}

/// Shown when the exercise is left out of the overall Progress numbers, with
/// a way to put it back.
class _TrackedBanner extends ConsumerStatefulWidget {
  const _TrackedBanner({required this.exercise});

  final Exercise exercise;

  @override
  ConsumerState<_TrackedBanner> createState() => _TrackedBannerState();
}

class _TrackedBannerState extends ConsumerState<_TrackedBanner> {
  late bool _tracked = widget.exercise.isTracked;

  Future<void> _count() async {
    setState(() => _tracked = true);
    await ref
        .read(exerciseRepositoryProvider)
        .setTracked(widget.exercise.id, true);
  }

  @override
  Widget build(BuildContext context) {
    if (_tracked) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.md, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.visibility_off_outlined,
              size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.sm),
          const Expanded(child: Text('Not counted in the overall progress.')),
          TextButton(onPressed: _count, child: const Text('Count it')),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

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
            const SizedBox(height: 2),
            Text(label,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _SessionRow extends ConsumerWidget {
  const _SessionRow({required this.point, required this.previous});

  final SessionPoint point;
  final SessionPoint? previous;

  String? _delta() {
    final now = point.maxWeight;
    final before = previous?.maxWeight;
    if (now == null || before == null || now == before) return null;
    final d = now - before;
    return '${d > 0 ? '+' : '−'}${formatWeight(d.abs())} kg';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calendar = ref.watch(calendarProvider);
    final delta = _delta();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(patternText(point.segments)),
      subtitle: Text(
          '${formatDate(point.date, calendar: calendar)} · '
          '${point.sets} sets · ${point.totalReps} reps'),
      trailing: delta == null ? null : Text(delta),
    );
  }
}

/// Metric and range pickers, the change over the period, and the chart.
class _ProgressSection extends StatelessWidget {
  const _ProgressSection({
    required this.points,
    required this.metric,
    required this.range,
    required this.calendar,
    required this.onMetric,
    required this.onRange,
  });

  final List<SessionPoint> points;
  final ProgressMetric metric;
  final ChartRange range;
  final AppCalendar calendar;
  final ValueChanged<ProgressMetric> onMetric;
  final ValueChanged<ChartRange> onRange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // Only metrics this exercise has data for (a bodyweight exercise has no
    // weight, so no 1RM).
    final available = [
      for (final m in ProgressMetric.values)
        if (points.any((p) => m.valueOf(p) != null)) m,
    ];
    final shown = available.contains(metric)
        ? metric
        : (available.isEmpty ? ProgressMetric.reps : available.first);
    final series = buildSeries(points, shown,
        range: range, now: DateTime.now());
    final change = changeOver(series);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          children: [
            for (final m in available)
              ChoiceChip(
                label: Text(m.label),
                selected: m == shown,
                onSelected: (_) => onMetric(m),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (series.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Center(
              child: Text('No sessions in the ${range.description}.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant)),
            ),
          )
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                  '${formatChartValue(series.last.value)} ${shown.unit}',
                  style: theme.textTheme.headlineSmall),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: _ChangeLabel(change: change, unit: shown.unit)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ProgressChart(
              series: series, unit: shown.unit, calendar: calendar),
        ],
        const SizedBox(height: AppSpacing.sm),
        SegmentedButton<ChartRange>(
          showSelectedIcon: false,
          segments: [
            for (final r in ChartRange.values)
              ButtonSegment(value: r, label: Text(r.label)),
          ],
          selected: {range},
          onSelectionChanged: (s) => onRange(s.first),
        ),
        if (shown == ProgressMetric.e1rm)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
                'Estimated from your best set of each session (Epley formula, '
                'sets of 1-12 reps).',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant)),
          ),
      ],
    );
  }
}

/// "+5 kg (+6.4%) in this period", with an arrow: the direction never relies
/// on colour alone, and a drop is shown calmly (a deload is normal).
class _ChangeLabel extends StatelessWidget {
  const _ChangeLabel({required this.change, required this.unit});

  final SeriesChange? change;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final c = change;
    if (c == null) {
      return Text('Not enough sessions to compare',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant));
    }
    final up = c.delta > 0.0001, down = c.delta < -0.0001;
    final color = up ? scheme.success : scheme.onSurfaceVariant;
    final sign = up ? '+' : (down ? '−' : '');
    final percent = c.percent == null
        ? ''
        : ' ($sign${c.percent!.abs().toStringAsFixed(1)}%)';
    return Row(
      children: [
        Icon(
            up
                ? Icons.trending_up
                : (down ? Icons.trending_down : Icons.trending_flat),
            size: 20,
            color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
              '$sign${formatChartValue(c.delta.abs())} $unit$percent',
              style: theme.textTheme.bodyMedium?.copyWith(color: color)),
        ),
      ],
    );
  }
}
