import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/date_format.dart';
import '../../../app/theme.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/state_views.dart';
import '../../settings/presentation/settings_providers.dart';
import '../data/history_repository.dart';
import '../domain/week_groups.dart';
import 'history_providers.dart';
import 'session_detail_screen.dart';

String summaryTitle(SessionSummary s) => s.dayName ?? 'Workout';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(completedSessionsProvider);
    final calendar = ref.watch(calendarProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: async.when(
        loading: () => const LoadingState(),
        error: (e, _) => ErrorState(e),
        data: (list) {
          if (list.isEmpty) {
            return const EmptyState(
                icon: Icons.history, message: 'No finished workouts yet.');
          }
          final rows = _rows(list, calendar);
          return ListView.builder(
            padding: const EdgeInsets.only(
                top: AppSpacing.sm, bottom: AppSpacing.xl),
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final row = rows[i];
              return row is _SessionRow
                  ? _SessionTile(summary: row.summary, calendar: calendar)
                  : row as _WeekHeader;
            },
          );
        },
      ),
    );
  }
}

/// Sessions in one list, with a header above each week.
List<Object> _rows(List<SessionSummary> list, AppCalendar calendar) {
  final now = DateTime.now();
  final rows = <Object>[];
  for (final week in groupByWeek(list, (s) => s.session.startedAt,
      firstWeekday: firstWeekdayOf(calendar))) {
    var total = Duration.zero;
    for (final s in week.items) {
      total += s.duration ?? Duration.zero;
    }
    final count = week.items.length;
    rows.add(_WeekHeader(
      label: formatWeekLabel(week.start, calendar: calendar, now: now),
      summary: '$count ${count == 1 ? 'workout' : 'workouts'}'
          '${total == Duration.zero ? '' : ' · ${formatDuration(total)}'}',
    ));
    rows.addAll(week.items.map(_SessionRow.new));
  }
  return rows;
}

class _SessionRow {
  const _SessionRow(this.summary);

  final SessionSummary summary;
}

class _WeekHeader extends StatelessWidget {
  const _WeekHeader({required this.label, required this.summary});

  final String label;
  final String summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg + 4, AppSpacing.lg, AppSpacing.lg, AppSpacing.xs),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: theme.colorScheme.primary)),
            ),
            Text(summary,
                style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.summary, required this.calendar});

  final SessionSummary summary;
  final AppCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final stats = summary.stats;
    final duration = summary.duration;
    final title = summary.programName == null
        ? summaryTitle(summary)
        : '${summaryTitle(summary)} · ${summary.programName}';
    final volume = formatWeight(stats.volumeKg.roundToDouble());
    final theme = Theme.of(context);
    final when = '${formatDateTime(summary.session.startedAt, calendar: calendar)}'
        '${duration == null ? '' : ' · ${formatDuration(duration)}'}';
    return Card(
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => SessionDetailScreen(summary: summary),
        )),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleMedium),
                  ),
                  Icon(Icons.chevron_right,
                      color: theme.colorScheme.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 2),
              Text(when,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  StatPill(
                      icon: Icons.fitness_center,
                      text: '${stats.exerciseCount} exercises'),
                  StatPill(
                      icon: Icons.layers_outlined,
                      text: '${stats.setCount} sets'),
                  StatPill(
                      icon: Icons.repeat, text: '${stats.totalReps} reps'),
                  StatPill(
                      icon: Icons.scale_outlined, text: '$volume kg'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
