import 'jalali.dart';
import 'l10n.dart';

/// Whether months, years and calendar grids are Jalali. Only Persian uses it; every other language stays Gregorian.
bool get jalaliCalendar => appLanguage == 'fa';

/// The month and year of a day in the calendar people see. Days themselves stay plain Gregorian [DateTime]s, and a
/// month is the [DateTime] of its first day, so stored data and comparisons do not change.
extension ShownCalendar on DateTime {
  Jalali get _j => Jalali.fromDate(this);

  int get calYear => jalaliCalendar ? _j.year : year;
  int get calMonth => jalaliCalendar ? _j.month : month;
  int get calDay => jalaliCalendar ? _j.day : day;

  DateTime get calMonthStart => calAddMonths(0);
  DateTime get calYearStart => calYearFirst(calYear);

  /// The first day of the month [n] months away.
  DateTime calAddMonths(int n) {
    if (!jalaliCalendar) return DateTime(year, month + n);
    final j = _j;
    return Jalali.toDate(j.year, j.month + n);
  }

  int get calMonthLength {
    if (!jalaliCalendar) return DateTime(year, month + 1, 0).day;
    final j = _j;
    return Jalali.daysInMonth(j.year, j.month);
  }

  /// The [n]th day (from 1) of this day's month.
  DateTime calDayOfMonth(int n) {
    final first = calMonthStart;
    return DateTime(first.year, first.month, first.day + n - 1);
  }

  bool sameCalMonth(DateTime o) => calYear == o.calYear && calMonth == o.calMonth;
}

/// The first day of a year of the calendar people see, or of one of its months.
DateTime calYearFirst(int year, [int month = 1]) => jalaliCalendar ? Jalali.toDate(year, month) : DateTime(year, month);
