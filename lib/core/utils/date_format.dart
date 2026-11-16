import 'jalali.dart';

/// The calendar dates are shown in (Settings > Appearance).
enum AppCalendar { gregorian, jalali }

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _persianWeekdays = [
  'دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', 'شنبه', 'یکشنبه', //
];
const _persianMonths = [
  'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', 'مهر', 'آبان',
  'آذر', 'دی', 'بهمن', 'اسفند', //
];

String _two(int n) => n.toString().padLeft(2, '0');

bool _jalali(AppCalendar c) => c == AppCalendar.jalali;

/// "Sun, 11 Oct 2026 · 13:06"; in Jalali "یکشنبه ۲۰ مهر ۱۴۰۵ · ۱۳:۰۶"
/// (local time).
String formatDateTime(DateTime t,
        {AppCalendar calendar = AppCalendar.gregorian}) =>
    '${formatDate(t, calendar: calendar)} · ${formatTime(t, calendar: calendar)}';

/// "1h 12m" or "45m". Under a minute shows "<1m".
String formatDuration(Duration d) {
  final minutes = d.inMinutes;
  if (minutes < 1) return '<1m';
  if (minutes < 60) return '${minutes}m';
  return '${minutes ~/ 60}h ${minutes % 60}m';
}

/// "Sun, 11 Oct 2026"; in Jalali "یکشنبه ۲۰ مهر ۱۴۰۵" (local time).
String formatDate(DateTime t, {AppCalendar calendar = AppCalendar.gregorian}) {
  final d = t.toLocal();
  if (_jalali(calendar)) {
    final j = gregorianToJalali(d);
    return toPersianDigits('${_persianWeekdays[d.weekday - 1]} ${j.day} '
        '${_persianMonths[j.month - 1]} ${j.year}');
  }
  return '${_weekdays[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// "15 Nov"; in Jalali "۲۴ آبان" (local time).
String formatShortDate(DateTime t,
    {AppCalendar calendar = AppCalendar.gregorian}) {
  final d = t.toLocal();
  if (_jalali(calendar)) {
    final j = gregorianToJalali(d);
    return toPersianDigits('${j.day} ${_persianMonths[j.month - 1]}');
  }
  return '${d.day} ${_months[d.month - 1]}';
}

/// "Nov 2026"; in Jalali "آبان ۱۴۰۵" (local time).
String formatMonthYear(DateTime t,
    {AppCalendar calendar = AppCalendar.gregorian}) {
  final d = t.toLocal();
  if (_jalali(calendar)) {
    final j = gregorianToJalali(d);
    return toPersianDigits('${_persianMonths[j.month - 1]} ${j.year}');
  }
  return '${_months[d.month - 1]} ${d.year}';
}

/// "09:05" (local time, 24h); in Jalali with Persian digits.
String formatTime(DateTime t, {AppCalendar calendar = AppCalendar.gregorian}) {
  final d = t.toLocal();
  final text = '${_two(d.hour)}:${_two(d.minute)}';
  return _jalali(calendar) ? toPersianDigits(text) : text;
}

/// Stopwatch text: "4:07", or "1:02:09" from one hour on.
String formatStopwatch(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  return h > 0 ? '$h:${_two(m)}:${_two(s)}' : '$m:${_two(s)}';
}

// ───────── Weeks ─────────

/// First day of the week: Saturday in the Jalali calendar (Iran), Monday
/// otherwise.
int firstWeekdayOf(AppCalendar calendar) =>
    _jalali(calendar) ? DateTime.saturday : DateTime.monday;

/// Midnight of the first day of the week that contains [d].
DateTime startOfWeek(DateTime d, int firstWeekday) {
  final local = d.toLocal();
  return DateTime(local.year, local.month,
      local.day - ((local.weekday - firstWeekday + 7) % 7));
}

/// "This week", "Last week", else the range of the week starting [start]:
/// "9 Nov – 15 Nov" (with the year if it is not the current one).
String formatWeekLabel(DateTime start,
    {required AppCalendar calendar, required DateTime now}) {
  final first = firstWeekdayOf(calendar);
  final thisStart = startOfWeek(now, first);
  final jalali = _jalali(calendar);
  if (start == thisStart) return jalali ? 'این هفته' : 'This week';
  if (start == DateTime(thisStart.year, thisStart.month, thisStart.day - 7)) {
    return jalali ? 'هفته قبل' : 'Last week';
  }
  final end = DateTime(start.year, start.month, start.day + 6);
  if (jalali) {
    final a = gregorianToJalali(start), b = gregorianToJalali(end);
    final year = gregorianToJalali(now).year;
    final text = '${a.day} ${_persianMonths[a.month - 1]} – '
        '${b.day} ${_persianMonths[b.month - 1]}'
        '${b.year == year ? '' : ' ${b.year}'}';
    return toPersianDigits(text);
  }
  return '${start.day} ${_months[start.month - 1]} – '
      '${end.day} ${_months[end.month - 1]}'
      '${end.year == now.year ? '' : ' ${end.year}'}';
}
