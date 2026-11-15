import 'package:flutter_test/flutter_test.dart';
import 'package:prforge/core/utils/date_format.dart';
import 'package:prforge/core/utils/jalali.dart';

void main() {
  test('converts Gregorian dates to Jalali', () {
    expect(gregorianToJalali(DateTime(2026, 11, 15)),
        (year: 1405, month: 8, day: 24));
    expect(gregorianToJalali(DateTime(2024, 3, 20)),
        (year: 1403, month: 1, day: 1));
    expect(gregorianToJalali(DateTime(2026, 3, 20)),
        (year: 1404, month: 12, day: 29));
    expect(gregorianToJalali(DateTime(2026, 3, 21)),
        (year: 1405, month: 1, day: 1));
    expect(gregorianToJalali(DateTime(2026, 9, 22)),
        (year: 1405, month: 6, day: 31));
    expect(gregorianToJalali(DateTime(2026, 9, 23)),
        (year: 1405, month: 7, day: 1));
  });

  test('Persian digits', () {
    expect(toPersianDigits('12:05 · 1405'), '۱۲:۰۵ · ۱۴۰۵');
  });

  test('dates in both calendars', () {
    final t = DateTime(2026, 11, 15, 13, 6);
    expect(formatDate(t), 'Sun, 15 Nov 2026');
    expect(formatDate(t, calendar: AppCalendar.jalali), 'یکشنبه ۲۴ آبان ۱۴۰۵');
    expect(formatDateTime(t, calendar: AppCalendar.jalali),
        'یکشنبه ۲۴ آبان ۱۴۰۵ · ۱۳:۰۶');
    expect(formatTime(t), '13:06');
  });

  test('weeks start on Monday, or on Saturday in the Jalali calendar', () {
    final sunday = DateTime(2026, 11, 15);
    expect(startOfWeek(sunday, firstWeekdayOf(AppCalendar.gregorian)),
        DateTime(2026, 11, 9));
    expect(startOfWeek(sunday, firstWeekdayOf(AppCalendar.jalali)),
        DateTime(2026, 11, 14));
    expect(startOfWeek(DateTime(2026, 11, 14), DateTime.saturday),
        DateTime(2026, 11, 14));
  });

  test('week labels', () {
    final now = DateTime(2026, 11, 15);
    const g = AppCalendar.gregorian;
    expect(formatWeekLabel(DateTime(2026, 11, 9), calendar: g, now: now),
        'This week');
    expect(formatWeekLabel(DateTime(2026, 11, 2), calendar: g, now: now),
        'Last week');
    expect(formatWeekLabel(DateTime(2026, 10, 26), calendar: g, now: now),
        '26 Oct – 1 Nov');
    expect(formatWeekLabel(DateTime(2025, 12, 29), calendar: g, now: now),
        '29 Dec – 4 Jan');
    expect(formatWeekLabel(DateTime(2025, 11, 3), calendar: g, now: now),
        '3 Nov – 9 Nov 2025');
    expect(
        formatWeekLabel(DateTime(2026, 11, 14),
            calendar: AppCalendar.jalali, now: now),
        'این هفته');
  });
}
