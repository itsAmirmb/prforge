import '../../../core/utils/date_format.dart';

/// The items of one calendar week, newest first like the list they came from.
class WeekGroup<T> {
  const WeekGroup(this.start, this.items);

  /// Midnight of the first day of the week.
  final DateTime start;
  final List<T> items;
}

/// Splits [items] (sorted newest first) into weeks. A week starts on
/// [firstWeekday] (DateTime.monday ... DateTime.sunday).
List<WeekGroup<T>> groupByWeek<T>(
  List<T> items,
  DateTime Function(T) dateOf, {
  required int firstWeekday,
}) {
  final groups = <WeekGroup<T>>[];
  for (final item in items) {
    final start = startOfWeek(dateOf(item), firstWeekday);
    if (groups.isNotEmpty && groups.last.start == start) {
      groups.last.items.add(item);
    } else {
      groups.add(WeekGroup(start, [item]));
    }
  }
  return groups;
}
