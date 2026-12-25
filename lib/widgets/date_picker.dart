import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import '../l10n/jalali.dart';
import '../l10n/l10n.dart';

/// The date picker of the app: Material's, with a Jalali calendar in Persian. Takes and returns plain [DateTime]s.
Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DatePickerMode initialDatePickerMode = DatePickerMode.day,
  String? helpText,
}) async {
  final picked = await showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    initialDatePickerMode: initialDatePickerMode,
    helpText: helpText,
    builder: jalaliCalendar ? _jalaliTexts : null,
    calendarDelegate: jalaliCalendar ? const JalaliCalendarDelegate() : const GregorianCalendarDelegate(),
  );
  return picked == null ? null : _plain(picked);
}

Future<DateTimeRange?> pickDateRange(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initialDateRange,
  String? helpText,
}) async {
  final picked = await showDateRangePicker(
    context: context,
    firstDate: firstDate,
    lastDate: lastDate,
    initialDateRange: initialDateRange,
    helpText: helpText,
    builder: jalaliCalendar ? _jalaliTexts : null,
    calendarDelegate: jalaliCalendar ? const JalaliCalendarDelegate() : const GregorianCalendarDelegate(),
  );
  return picked == null ? null : DateTimeRange(start: _plain(picked.start), end: _plain(picked.end));
}

Widget _jalaliTexts(BuildContext context, Widget? child) => Localizations.override(
      context: context,
      delegates: const [_JalaliTextsDelegate()],
      child: child,
    );

DateTime _plain(DateTime d) => d is _JalaliDay ? DateTime.fromMillisecondsSinceEpoch(d.millisecondsSinceEpoch) : d;

/// A day whose year, month and day are the Jalali ones. Material's pickers read those getters to lay the calendar out,
/// so inside the picker every day is one of these. It must never leave the picker: see [_plain].
class _JalaliDay extends DateTime {
  factory _JalaliDay(DateTime d) {
    if (d is _JalaliDay) return d;
    return _JalaliDay._(d.year, d.month, d.day, Jalali.fromDate(d));
  }

  _JalaliDay._(super.year, super.month, super.day, this._j);

  final Jalali _j;

  @override
  int get year => _j.year;

  @override
  int get month => _j.month;

  @override
  int get day => _j.day;
}

class JalaliCalendarDelegate extends CalendarDelegate<DateTime> {
  const JalaliCalendarDelegate();

  @override
  DateTime now() => DateTime.now();

  @override
  DateTime dateOnly(DateTime date) => _JalaliDay(date);

  @override
  int monthDelta(DateTime startDate, DateTime endDate) {
    final a = _JalaliDay(startDate), b = _JalaliDay(endDate);
    return (b.year - a.year) * 12 + b.month - a.month;
  }

  @override
  DateTime addMonthsToMonthDate(DateTime monthDate, int monthsToAdd) {
    final d = _JalaliDay(monthDate);
    return getMonth(d.year, d.month + monthsToAdd);
  }

  @override
  DateTime addDaysToDate(DateTime date, int days) {
    final d = _JalaliDay(date);
    return getDay(d.year, d.month, d.day + days);
  }

  @override
  int firstDayOffset(int year, int month, MaterialLocalizations localizations) =>
      (Jalali.toDate(year, month).weekday - localizations.firstDayOfWeekIndex + 7) % 7;

  @override
  int getDaysInMonth(int year, int month) => Jalali.daysInMonth(year, month);

  @override
  DateTime getMonth(int year, int month) => getDay(year, month, 1);

  @override
  DateTime getDay(int year, int month, int day) => _JalaliDay(Jalali.toDate(year, month, day));

  @override
  String formatYear(int year, MaterialLocalizations localizations) => faDigits(year);

  @override
  String formatMonthYear(DateTime date, MaterialLocalizations localizations) => t.monthYear(_plain(date));

  @override
  String formatMediumDate(DateTime date, MaterialLocalizations localizations) => t.longDate(_plain(date));

  @override
  String formatShortMonthDay(DateTime date, MaterialLocalizations localizations) => t.shortDate(_plain(date));

  @override
  String formatShortDate(DateTime date, MaterialLocalizations localizations) => t.shortDateYear(_plain(date));

  @override
  String formatFullDate(DateTime date, MaterialLocalizations localizations) => t.fullDate(_plain(date));

  @override
  String formatCompactDate(DateTime date, MaterialLocalizations localizations) {
    final d = _JalaliDay(date);
    return faDigits('${d.year}/${'${d.month}'.padLeft(2, '0')}/${'${d.day}'.padLeft(2, '0')}');
  }

  @override
  DateTime? parseCompactDate(String? inputString, MaterialLocalizations localizations) {
    final m = RegExp(r'^\s*(\d{4})\s*[/.-]\s*(\d{1,2})\s*[/.-]\s*(\d{1,2})\s*$').firstMatch(latinDigits(inputString ?? ''));
    if (m == null) return null;
    final year = int.parse(m[1]!), month = int.parse(m[2]!), day = int.parse(m[3]!);
    if (year < 1200 || year > 1500 || month < 1 || month > 12 || day < 1 || day > getDaysInMonth(year, month)) return null;
    return getDay(year, month, day);
  }

  @override
  String dateHelpText(MaterialLocalizations localizations) => 'سال/ماه/روز';
}

/// Material's Persian texts, for the one full date the picker reads out without asking its calendar.
class _JalaliTexts extends MaterialLocalizationFa {
  _JalaliTexts(intl.DateFormat dates, intl.NumberFormat numbers)
      : super(
          fullYearFormat: dates,
          compactDateFormat: dates,
          shortDateFormat: dates,
          mediumDateFormat: dates,
          longDateFormat: dates,
          yearMonthFormat: dates,
          shortMonthDayFormat: dates,
          decimalFormat: numbers,
          twoDigitZeroPaddedFormat: intl.NumberFormat('00', 'fa'),
        );

  @override
  String formatFullDate(DateTime date) => t.fullDate(_plain(date));
}

class _JalaliTextsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _JalaliTextsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'fa';

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(_JalaliTexts(intl.DateFormat.yMMMd('fa'), intl.NumberFormat.decimalPattern('fa')));

  @override
  bool shouldReload(_JalaliTextsDelegate old) => false;
}
