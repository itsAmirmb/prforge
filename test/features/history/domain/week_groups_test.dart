import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/features/history/domain/week_groups.dart';

void main() {
  test('groups newest-first dates by week, keeping the order', () {
    final dates = [
      DateTime(2026, 11, 15), // Sunday
      DateTime(2026, 11, 10), // Tuesday, same Monday-week
      DateTime(2026, 11, 9), // Monday
      DateTime(2026, 11, 8), // Sunday of the week before
      DateTime(2026, 10, 1),
    ];
    final weeks =
        groupByWeek(dates, (d) => d, firstWeekday: DateTime.monday);
    expect([for (final w in weeks) w.items.length], [3, 1, 1]);
    expect(weeks.first.start, DateTime(2026, 11, 9));
  });

  test('a Saturday-first week puts Saturday with the days after it', () {
    final dates = [
      DateTime(2026, 11, 15), // Sunday
      DateTime(2026, 11, 14), // Saturday: same week
      DateTime(2026, 11, 13), // Friday: week before
    ];
    final weeks =
        groupByWeek(dates, (d) => d, firstWeekday: DateTime.saturday);
    expect([for (final w in weeks) w.items.length], [2, 1]);
  });
}
