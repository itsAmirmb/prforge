import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/date_format.dart';
import '../domain/progress_chart.dart';

/// Progress over time: sessions are placed by their real date (a gap of a
/// month looks like a month), new bests are marked, and a tap or drag shows
/// the date and value of the nearest session.
class ProgressChart extends StatefulWidget {
  const ProgressChart({
    super.key,
    required this.series,
    required this.unit,
    required this.calendar,
    this.height = 200,
  });

  /// Oldest first, not empty.
  final List<ChartPoint> series;
  final String unit;
  final AppCalendar calendar;
  final double height;

  @override
  State<ProgressChart> createState() => _ProgressChartState();
}

class _ProgressChartState extends State<ProgressChart> {
  int? _selected;

  int get _index {
    final s = _selected;
    return s != null && s < widget.series.length ? s : widget.series.length - 1;
  }

  @override
  void didUpdateWidget(ProgressChart old) {
    super.didUpdateWidget(old);
    if (old.series != widget.series) _selected = null;
  }

  void _pick(double dx, Size size) {
    final plot = _Plot(widget.series, size);
    var nearest = 0;
    var distance = double.infinity;
    for (var i = 0; i < widget.series.length; i++) {
      final d = (plot.x(widget.series[i].date) - dx).abs();
      if (d < distance) {
        distance = d;
        nearest = i;
      }
    }
    if (nearest != _selected) setState(() => _selected = nearest);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final series = widget.series;
    final selected = series[_index];
    final first = series.first, last = series.last;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: 'Progress chart: ${series.length} sessions from '
              '${formatDate(first.date, calendar: widget.calendar)} to '
              '${formatDate(last.date, calendar: widget.calendar)}, '
              'latest ${formatChartValue(last.value)} ${widget.unit}',
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, widget.height);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _pick(d.localPosition.dx, size),
                  onHorizontalDragUpdate: (d) =>
                      _pick(d.localPosition.dx, size),
                  child: CustomPaint(
                    size: size,
                    painter: _ChartPainter(
                      series: series,
                      selected: _index,
                      calendar: widget.calendar,
                      line: scheme.primary,
                      best: scheme.tertiary,
                      grid: scheme.outlineVariant,
                      surface: scheme.surface,
                      label: theme.textTheme.labelSmall!
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '${formatDate(selected.date, calendar: widget.calendar)} · '
                '${formatChartValue(selected.value)} ${widget.unit}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (selected.isBest)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.emoji_events_outlined,
                      size: 16, color: scheme.tertiary),
                  const SizedBox(width: 4),
                  Text('New best',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: scheme.tertiary)),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// Where things go: the plot area and the value/date to pixel mapping.
class _Plot {
  _Plot(this.series, Size size) {
    rect = Rect.fromLTRB(46, 10, size.width - 12, size.height - 24);
    var lo = series.map((p) => p.value).reduce(math.min);
    var hi = series.map((p) => p.value).reduce(math.max);
    final startedAtOrAboveZero = lo >= 0;
    if (lo == hi) {
      final pad = hi.abs() * 0.05 == 0 ? 1.0 : hi.abs() * 0.05;
      lo -= pad;
      hi += pad;
    } else {
      final pad = (hi - lo) * 0.12;
      lo -= pad;
      hi += pad;
    }
    if (startedAtOrAboveZero && lo < 0) lo = 0;
    minValue = lo;
    maxValue = hi;
    start = series.first.date;
    end = series.last.date;
  }

  final List<ChartPoint> series;
  late final Rect rect;
  late final double minValue, maxValue;
  late final DateTime start, end;

  double x(DateTime d) {
    final span = end.difference(start).inMinutes;
    if (span == 0) return rect.center.dx;
    return rect.left + rect.width * d.difference(start).inMinutes / span;
  }

  double y(double v) =>
      rect.bottom - rect.height * (v - minValue) / (maxValue - minValue);
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.series,
    required this.selected,
    required this.calendar,
    required this.line,
    required this.best,
    required this.grid,
    required this.surface,
    required this.label,
  });

  final List<ChartPoint> series;
  final int selected;
  final AppCalendar calendar;
  final Color line, best, grid, surface;
  final TextStyle label;

  void _text(Canvas canvas, String s, Offset at,
      {bool alignRight = false, bool center = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: label),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = alignRight
        ? at.dx - tp.width
        : center
            ? at.dx - tp.width / 2
            : at.dx;
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = _Plot(series, size);
    final rect = plot.rect;

    // Value grid: top, middle and bottom.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final v = plot.minValue + (plot.maxValue - plot.minValue) * f;
      final yy = plot.y(v);
      canvas.drawLine(Offset(rect.left, yy), Offset(rect.right, yy), gridPaint);
      _text(canvas, formatChartValue(v), Offset(rect.left - 6, yy),
          alignRight: true);
    }

    // Dates under the plot: first, last and, for a long period, the middle.
    final spanDays = plot.end.difference(plot.start).inDays;
    String dateLabel(DateTime d) => spanDays > 300
        ? formatMonthYear(d, calendar: calendar)
        : formatShortDate(d, calendar: calendar);
    final labelY = rect.bottom + 14;
    if (series.length == 1) {
      _text(canvas, dateLabel(plot.start), Offset(rect.center.dx, labelY),
          center: true);
    } else {
      _text(canvas, dateLabel(plot.start), Offset(rect.left, labelY));
      _text(canvas, dateLabel(plot.end), Offset(rect.right, labelY),
          alignRight: true);
      if (spanDays > 60) {
        final mid = plot.start.add(Duration(days: spanDays ~/ 2));
        _text(canvas, dateLabel(mid), Offset(plot.x(mid), labelY),
            center: true);
      }
    }

    final points = [
      for (final p in series) Offset(plot.x(p.date), plot.y(p.value)),
    ];

    if (points.length > 1) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      final area = Path.from(path)
        ..lineTo(points.last.dx, rect.bottom)
        ..lineTo(points.first.dx, rect.bottom)
        ..close();
      canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [line.withValues(alpha: 0.22), line.withValues(alpha: 0)],
            ).createShader(rect));
      canvas.drawPath(
          path,
          Paint()
            ..color = line
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke);
    }

    // Guide line at the selected session.
    final sel = points[selected];
    canvas.drawLine(Offset(sel.dx, rect.top), Offset(sel.dx, rect.bottom),
        Paint()..color = line.withValues(alpha: 0.35));

    // With many sessions the dots would merge into the line: only mark new
    // bests then.
    final dense = series.length > 40;
    for (var i = 0; i < series.length; i++) {
      final isBest = series[i].isBest;
      if (dense && !isBest && i != selected) continue;
      final color = isBest ? best : line;
      canvas.drawCircle(points[i], isBest ? 5 : 3.5, Paint()..color = color);
      if (isBest) {
        canvas.drawCircle(
            points[i],
            5,
            Paint()
              ..color = surface
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5);
      }
    }
    // The selected point on top, with a ring.
    canvas.drawCircle(sel, 6.5, Paint()..color = surface);
    canvas.drawCircle(
        sel, 5, Paint()..color = series[selected].isBest ? best : line);
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.series != series ||
      old.selected != selected ||
      old.line != line ||
      old.best != best ||
      old.grid != grid ||
      old.calendar != calendar;
}
