/// Gregorian ↔ Jalali (Persian solar hijri) conversion, for showing dates the way Iranians read them.
class Jalali {
  const Jalali(this.year, this.month, this.day);

  final int year;
  final int month;
  final int day;

  static const months = [
    'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', //
    'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
  ];

  String get monthName => months[month - 1];

  /// Algorithm by Kazimierz M. Borkowski, as used by most Jalali libraries.
  factory Jalali.fromDate(DateTime d) {
    final gy = d.year, gm = d.month, gd = d.day;
    const gdm = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    final gy2 = gm > 2 ? gy + 1 : gy;
    var days = 355666 + 365 * gy + (gy2 + 3) ~/ 4 - (gy2 + 99) ~/ 100 + (gy2 + 399) ~/ 400 + gd + gdm[gm - 1];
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
    return Jalali(jy, jm, jd);
  }

  /// The Gregorian day at local midnight. [month] may run past the year (13 is Farvardin of the next one).
  static DateTime toDate(int year, [int month = 1, int day = 1]) {
    final y = year + ((month - 1) / 12).floor();
    final m = (month - 1) % 12 + 1;
    final jy = y + 1595;
    final days = -355668 +
        365 * jy +
        jy ~/ 33 * 8 +
        (jy % 33 + 3) ~/ 4 +
        day +
        (m < 7 ? (m - 1) * 31 : (m - 7) * 30 + 186);
    // 719528 is 1970-01-01 in the same count. Going through the date parts keeps the result at local midnight.
    return DateTime(1970, 1, 1 + days - 719528);
  }

  static int daysInMonth(int year, int month) =>
      month <= 6 ? 31 : (month <= 11 ? 30 : (isLeap(year) ? 30 : 29));

  static bool isLeap(int year) => Jalali.fromDate(toDate(year, 12, 30)).month == 12;
}

const _faDigits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];

/// Latin and Arabic digits as Persian ones.
String faDigits(Object v) => '$v'.replaceAllMapped(RegExp('[0-9٠-٩]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return _faDigits[c < 0x660 ? c - 0x30 : c - 0x660];
    });

/// Persian and Arabic digits as Latin ones, for reading what people type.
String latinDigits(String s) => s.replaceAllMapped(RegExp('[۰-۹٠-٩]'), (m) {
      final c = m[0]!.codeUnitAt(0);
      return '${c >= 0x6F0 ? c - 0x6F0 : c - 0x660}';
    });

/// Text whose numbers a program is about to read: Latin digits, '.' for a Persian decimal sign, no Persian thousands
/// sign and no direction marks.
String latinNumbers(String s) => latinDigits(s)
    .replaceAll(RegExp('[\u2066-\u2069]'), '')
    .replaceAll(RegExp(r'(?<=\d)٬(?=\d)'), '')
    .replaceAll(RegExp(r'(?<=\d)٫(?=\d)'), '.');

/// Reads a number typed with any digits (Latin, Persian, Arabic) and any decimal sign ('.', ',' or '٫').
/// A thousands sign ('٬') is ignored.
double? parseNumber(String s) =>
    double.tryParse(latinDigits(s).trim().replaceAll('٬', '').replaceAll(RegExp('[,٫]'), '.'));
