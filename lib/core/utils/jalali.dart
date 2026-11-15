/// A date in the Jalali (Solar Hijri, "shamsi") calendar.
typedef JalaliDate = ({int year, int month, int day});

const _daysBeforeMonth = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];

/// The Jalali date of the Gregorian day [d] (only its year/month/day count).
///
/// Arithmetic conversion, exact for the whole 1200-1500 range of the
/// calendar: years follow the 33-year leap cycle used by the Iranian
/// calendar.
JalaliDate gregorianToJalali(DateTime d) {
  final gy = d.year, gm = d.month, gd = d.day;
  final gy2 = gm > 2 ? gy + 1 : gy;
  var days = 355666 +
      365 * gy +
      (gy2 + 3) ~/ 4 -
      (gy2 + 99) ~/ 100 +
      (gy2 + 399) ~/ 400 +
      gd +
      _daysBeforeMonth[gm - 1];
  var jy = -1595 + 33 * (days ~/ 12053);
  days %= 12053;
  jy += 4 * (days ~/ 1461);
  days %= 1461;
  if (days > 365) {
    jy += (days - 1) ~/ 365;
    days = (days - 1) % 365;
  }
  final jm = days < 186 ? 1 + days ~/ 31 : 7 + (days - 186) ~/ 30;
  final jd = 1 + (days < 186 ? days % 31 : (days - 186) % 30);
  return (year: jy, month: jm, day: jd);
}

const _persianDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

/// Replaces the digits 0-9 in [text] with Persian digits.
String toPersianDigits(String text) => text.replaceAllMapped(
    RegExp(r'[0-9]'), (m) => _persianDigits[int.parse(m[0]!)]);
