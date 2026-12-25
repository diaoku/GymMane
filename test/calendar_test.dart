import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/jalali.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/charts.dart';
import 'package:shared_preferences/shared_preferences.dart';

LoggedSession _on(DateTime d) => LoggedSession(DateTime(d.year, d.month, d.day, 18), 3600, [
      LoggedExercise('EIeI8Vf', 'Bench', 'chest', [LoggedSet(8, 80)]),
    ]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.sessions.clear();
  });

  tearDown(() => fit.setLanguage('en'));

  group('Jalali', () {
    test('known days', () {
      for (final (g, y, m, d) in [
        (DateTime(1979, 2, 11), 1357, 11, 22),
        (DateTime(2000, 3, 20), 1379, 1, 1),
        (DateTime(2021, 3, 20), 1399, 12, 30),
        (DateTime(2021, 3, 21), 1400, 1, 1),
        (DateTime(2025, 3, 20), 1403, 12, 30),
        (DateTime(2026, 3, 21), 1405, 1, 1),
        (DateTime(2026, 12, 22), 1405, 10, 1),
      ]) {
        final j = Jalali.fromDate(g);
        expect((j.year, j.month, j.day), (y, m, d), reason: '$g');
        expect(Jalali.toDate(y, m, d), g);
      }
    });

    test('there and back for 120 years, day after day', () {
      Jalali? last;
      for (var g = DateTime(1950); g.year < 2070; g = DateTime(g.year, g.month, g.day + 1)) {
        final j = Jalali.fromDate(g);
        final back = Jalali.toDate(j.year, j.month, j.day);
        expect(DateUtils.isSameDay(back, g), isTrue, reason: '$g');
        expect(j.day, lessThanOrEqualTo(Jalali.daysInMonth(j.year, j.month)));
        if (last != null && j.day != 1) expect((j.month, j.day), (last.month, last.day + 1));
        if (last != null && j.day == 1) expect(last.day, Jalali.daysInMonth(last.year, last.month));
        last = j;
      }
    });

    test('leap years', () {
      expect([1395, 1399, 1403, 1408, 1412].every(Jalali.isLeap), isTrue);
      expect([1400, 1401, 1402, 1404, 1405].any(Jalali.isLeap), isFalse);
    });

    test('months past the edge of the year', () {
      expect(Jalali.toDate(1405, 13), Jalali.toDate(1406, 1));
      expect(Jalali.toDate(1405, 0), Jalali.toDate(1404, 12));
      expect(Jalali.toDate(1405, -11), Jalali.toDate(1404, 1));
      expect(Jalali.toDate(1405, -12), Jalali.toDate(1403, 12));
    });
  });

  test('numbers typed with any digits', () {
    expect(parseNumber('۸۲٫۵'), 82.5);
    expect(parseNumber(' ٨٢٫٥ '), 82.5);
    expect(parseNumber('82,5'), 82.5);
    expect(parseNumber('۱٬۲۵۰'), 1250);
    expect(parseNumber(''), isNull);
    expect(parseNumber('سلام'), isNull);
    expect(latinNumbers('۱٬۲۰۰ kcal، \u2066٨٢٫٥ kg\u2069'), '1200 kcal، 82.5 kg');
  });

  test('text for places without the digits font', () {
    setAppLanguage('fa');
    expect(shownDigits('82.5 kg, 1,250 · 50% at 07:30.'), '۸۲٫۵ kg, ۱٬۲۵۰ · ۵۰٪ at ۰۷:۳۰.');
    expect(decimalText('1.5'), '1٫5');
    expect(groupedInt(12500), '12٬500');
    setAppLanguage('en');
    expect(shownDigits('82.5 kg, 1,250 · 50%'), '82.5 kg, 1,250 · 50%');
    expect(decimalText('1.5'), '1.5');
    expect(groupedInt(12500), '12,500');
  });

  test('Persian months are Jalali, the others stay Gregorian', () {
    final d = DateTime(2026, 12, 21);
    setAppLanguage('fa');
    expect(t.monthName(d), 'آذر');
    expect(t.monthShort(d), 'آذر');
    expect(t.monthYear(d), 'آذر ۱۴۰۵');
    expect([for (var m = 1; m <= 12; m++) t.monthInitial(m)].join(), 'فاختمشمآآدبا');
    expect((d.calMonthStart, d.calMonthLength), (DateTime(2026, 11, 22), 30));
    expect(d.calAddMonths(1), DateTime(2026, 12, 22));
    setAppLanguage('ar');
    expect(d.calMonthStart, DateTime(2026, 12));
    setAppLanguage('en');
    expect(t.monthName(d), 'December');
    expect((d.calMonthStart, d.calMonthLength), (DateTime(2026, 12), 31));
    expect(d.calAddMonths(1), DateTime(2027));
    expect(d.calAddMonths(-12), DateTime(2025, 12));
  });

  test('history, statistics and recaps group by Jalali month in Persian', () {
    // 30 Azar and 1 Dey 1405: one Gregorian month, two Jalali ones. 29 Esfand 1404 and 1 Farvardin 1405: two years.
    final days = [DateTime(2026, 3, 20), DateTime(2026, 3, 21), DateTime(2026, 12, 21), DateTime(2026, 12, 22)];
    fit.sessions.addAll(days.map(_on));

    fit.setLanguage('en');
    expect(fit.sessionsInMonth(DateTime(2026, 12, 21)).length, 2);
    expect(fit.recapFor(DateTime(2026, 12)).days, {21, 22});
    expect(fit.recapForYear(2026).workouts, 4);

    fit.setLanguage('fa');
    expect(fit.sessionsInMonth(DateTime(2026, 12, 21)).length, 1);
    expect(fit.monthSummary(DateTime(2026, 12, 22)).workouts, 1);
    final azar = fit.recapFor(DateTime(2026, 12, 21));
    expect(azar.month, DateTime(2026, 11, 22));
    expect(azar.end, DateTime(2026, 12, 22));
    expect(azar.days, {30});
    final year = fit.recapForYear(1405);
    expect(year.workouts, 3);
    expect(year.months, [1, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0]);
    expect(fit.yearRecap(1404).workouts, 1);
  });

  test('the history month moves by Jalali months and never past today', () {
    fit.setLanguage('fa');
    fit.goHistory(month: DateTime(2025, 12, 21));
    expect(fit.historyMonth, DateTime(2025, 11, 22));
    fit.shiftHistoryMonth(-1);
    expect(fit.historyMonth, DateTime(2025, 10, 23));
    fit.setLanguage('en');
    expect(fit.historyMonth, DateTime(2025, 10));
    fit.goHistory();
    fit.setLanguage('fa');
    expect(fit.historyMonth, todayDate().calMonthStart);
    expect(fit.historyAtLatest, isTrue);
  });

  group('first day of the week', () {
    test('Saturday in Persian and Monday elsewhere, until the person picks one', () {
      fit.setLanguage('en');
      expect(fit.weekStartDay, DateTime.monday);
      fit.setLanguage('fa');
      expect(fit.weekStartDay, DateTime.saturday);
      expect(fit.weekStartOf(DateTime(2026, 12, 22)), DateTime(2026, 12, 19));
      fit.setWeekStart(DateTime.monday);
      expect(fit.weekStartDay, DateTime.monday);
    });

    test('what old files say', () {
      int? from(Object? saved, [bool? picked]) => SettingsState.weekStartChoiceFrom(saved, picked: picked);
      expect(from(DateTime.monday), isNull, reason: 'the old default, saved for everyone');
      expect(from(DateTime.sunday), DateTime.sunday);
      expect(from(DateTime.saturday), DateTime.saturday);
      expect(from(DateTime.monday, true), DateTime.monday);
      expect(from(DateTime.saturday, false), isNull, reason: 'only the default of the language');
      expect(from(DateTime.friday, true), isNull);
      expect(from(null), isNull);
    });

    test('a picked Monday survives saving in Persian', () {
      fit.setLanguage('fa');
      fit.setWeekStart(DateTime.monday);
      fit.persistNow();
      fit.loadFromStore();
      expect(fit.weekStartDay, DateTime.monday);
      fit.weekStartChoice = null;
      expect(fit.toJson()['weekStart'], DateTime.saturday, reason: 'the MCP server counts weeks with it');
      fit.persistNow();
      fit.loadFromStore();
      expect(fit.weekStartDay, DateTime.saturday);
      expect(fit.weekStartChoice, isNull);
    });
  });

  test('days of a week are listed from Saturday on in Persian, or from the day the person picked', () {
    fit.setLanguage('en');
    expect(fit.weekOrder([1, 3, 6]), [1, 3, 6]);
    fit.setLanguage('fa');
    expect(fit.weekOrder([1, 3, 6, 7]), [6, 7, 1, 3]);
    final id = fit.createRoutine('پا');
    fit.weeklyPlan
      ..[DateTime.monday] = id
      ..[DateTime.saturday] = id;
    expect(fit.planSummaryText([fit.routines.last]), contains('شنبه, دوشنبه'));
    fit.setWeekStart(DateTime.monday);
    expect(fit.weekOrder([1, 3, 6, 7]), [1, 3, 6, 7]);
  });

  testWidgets('the activity map names the Jalali months, and the new year at Nowruz', (tester) async {
    Future<List<String>> labels(String code) async {
      fit.setLanguage(code);
      // 22 weeks from a Saturday: 27 Dey 1403 to 1 Tir 1404, over the leap day 30 Esfand 1403.
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        home: Material(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Heatmap(
                levels: List.filled(22 * 7, 1), firstDay: DateTime(2025, 1, 18), labels: true, weekdays: false, cellSize: 13),
          ),
        ),
      ));
      return [for (final w in tester.widgetList<Text>(find.byType(Text))) w.data!];
    }

    expect(await labels('fa'), ['بهمن', 'اسفند', '1404', 'اردیبهشت', 'خرداد']);
    expect(await labels('en'), ['Feb', 'Mar', 'Apr', 'May', 'Jun']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  test('after midnight the old day still counts, also on the last night of a month and a year', () {
    fit.setLanguage('fa');
    fit.setDayCutoff(4);
    addTearDown(() => fit.setDayCutoff(0));
    // 02:00 on 1 Farvardin 1405 belongs to 29 Esfand 1404, and 05:00 to the new year.
    LoggedSession at(int hour) => LoggedSession(DateTime(2026, 3, 21, hour), 3600, [
          LoggedExercise('EIeI8Vf', 'Bench', 'chest', [LoggedSet(8, 80)]),
        ]);
    fit.sessions.addAll([at(2), at(5)]);
    expect(fit.sessionsInMonth(DateTime(2026, 3, 20)).length, 1);
    expect(fit.sessionsInMonth(DateTime(2026, 3, 21)).length, 1);
    expect(fit.recapForYear(1404).workouts, 1);
    expect(fit.recapForYear(1405).months.first, 1);
    expect(fit.recapFor(DateTime(2026, 3, 20)).days, {29});
  });
}
