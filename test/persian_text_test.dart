import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/services/font_digits.dart';
import 'package:gymmane/services/voice_coach.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/date_picker.dart';

import 'support/persian_app.dart';

/// Lines of the app's code that match, as 'file: line'. The coach screens have their own number helpers.
List<String> _lines(RegExp pattern, {Set<String> except = const {}}) => [
      for (final dir in ['lib/screens', 'lib/widgets', 'lib/app'])
        for (final f in Directory(dir).listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.dart') && !f.path.replaceAll(r'\', '/').contains('screens/coach/') && !except.contains(f.uri.pathSegments.last))
            for (final line in f.readAsLinesSync())
              if (pattern.hasMatch(line)) '${f.uri.pathSegments.last}: ${line.trim()}',
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppTheme.persianNumerals = AppTheme.digits;
    AppTheme.persian = 'Vazirmatn';
    AppTheme.useLanguage('en');
    setAppLanguage('en');
  });

  group('the code', () {
    test('never writes a part of a Gregorian date on the screen', () {
      final found = _lines(RegExp(r'\$\{[^}]*\.(day|month|year)\}'))
        // The key for "opened today" and a file name, never shown, and the picker's own calendar.
        ..removeWhere((l) =>
            l.startsWith('entrance.dart: final today =') ||
            l.startsWith('strava_sheet.dart: final stamp =') ||
            l.startsWith('date_picker.dart:'));
      expect(found, isEmpty, reason: 'use calDay, calMonth and calYear, or the helpers of t');
      expect(_lines(RegExp(r'month(Initial|NameAt|InlineAt)\([^)]*\.month\b')), isEmpty);
    });

    test('formats dates only through t, and picks them only with pickDate', () {
      expect(_lines(RegExp(r'\bDateFormat\b'), except: {'date_picker.dart'}), isEmpty);
      expect(_lines(RegExp(r'\bshowDate(Range)?Picker\('), except: {'date_picker.dart'}), isEmpty);
    });

    test('names a font only where Persian is taken care of', () {
      final found = _lines(RegExp(r"fontFamily: '(?!monospace)"))
        ..removeWhere((l) => l.startsWith('share_looks.dart:') && l.contains('copyWith')); // inside AppTheme.local
      expect(found.where((l) => !l.contains('jalaliCalendar')), isEmpty);
    });
  });

  group('the font', () {
    test('Persian draws Latin digits as Persian ones, other languages keep their fonts', () {
      for (final (code, family) in [('en', 'Nunito'), ('es', 'Nunito'), ('ar', 'Vazirmatn'), ('ur', 'Vazirmatn')]) {
        AppTheme.useLanguage(code);
        for (final s in [AppTheme.d(12), AppTheme.f(12), AppTheme.s(12)]) {
          expect(s.fontFamily, family, reason: code);
        }
        const anton = TextStyle(fontFamily: 'Anton');
        expect(AppTheme.local(anton, weight: FontWeight.w900), anton);
        expect(AppTheme.latin(anton), anton);
      }
      AppTheme.useLanguage('fa');
      for (final s in [
        AppTheme.d(12), AppTheme.f(12), AppTheme.s(12), //
        AppTheme.dark.textTheme.bodyMedium!, AppTheme.light.textTheme.titleLarge!,
        AppTheme.local(const TextStyle(fontFamily: 'Anton')),
      ]) {
        expect(drawsPersianDigits(s.fontFamily), isTrue);
        expect(s.fontFamilyFallback, contains('Vazirmatn'));
      }
      expect(drawsPersianDigits(AppTheme.latin(AppTheme.s(12)).fontFamily), isFalse);
    });

    /// How wide a text is in a font of the given bytes: equal texts have equal widths, digit by digit.
    Future<double Function(String)> widths(String family, List<int> bytes) async {
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(Uint8List.fromList(bytes))))).load();
      return (text) {
        final p = TextPainter(
          text: TextSpan(text: text, style: TextStyle(fontFamily: family, fontSize: 100)),
          textDirection: TextDirection.ltr,
        )..layout();
        final w = p.width;
        p.dispose();
        return w;
      };
    }

    testWidgets('the bundled font and a remapped server font show the same digits for 5 and ۵', (tester) async {
      await tester.runAsync(() async {
        final plain = await File('assets/fonts/Vazirmatn-Bold.ttf').readAsBytes();
        final before = await widths('Before', plain);
        expect(before('1'), isNot(before('۱')), reason: 'otherwise this test proves nothing');
        for (final (name, bytes) in [
          ('Bundled', await File('assets/fonts/VazirmatnFa-Bold.ttf').readAsBytes()),
          ('Remapped', withPersianDigits(plain)!),
        ]) {
          final after = await widths(name, bytes);
          for (var i = 0; i < 10; i++) {
            expect(after('$i'), before(faDigits(i)), reason: '$name $i');
            expect(after(faDigits(i)), before(faDigits(i)), reason: '$name ${faDigits(i)}');
          }
          expect(after('%'), before('٪'), reason: name);
          expect(after('\u2066\u206682٫5 KG\u2069 × 8\u2069'), after('82٫5 KG × 8'), reason: '$name: marks take no room');
          expect(after('سه‌شنبه و روتین‌ها'), before('سه‌شنبه و روتین‌ها'), reason: '$name keeps the letters');
        }
      });
    });

    test('a file that is not a font, or has no Persian digits, is left alone', () {
      expect(withPersianDigits(Uint8List(0)), isNull);
      expect(withPersianDigits(Uint8List.fromList(List.filled(400, 7))), isNull);
      expect(withPersianDigits(File('assets/fonts/Nunito-Bold.ttf').readAsBytesSync()), isNull);
      expect(withPersianDigits(File('assets/fonts/Vazirmatn-Bold.ttf').readAsBytesSync().sublist(0, 900)), isNull);
    });
  });

  test('amounts run left to right, words right to left, and a decimal sign is not a word', () {
    setAppLanguage('fa');
    for (final s in ['82٫5', '−2٫5 kg', '12٬500', '۳۰/۹', '1:30']) {
      expect(chartTextDirection(s), TextDirection.ltr, reason: s);
      expect(lineDirection(s), isNull, reason: s);
    }
    expect((chartTextDirection('4 دی'), lineDirection('24 ست')), (TextDirection.rtl, TextDirection.rtl));
    expect((amountDirection('kg'), amountDirection('روز')), (TextDirection.ltr, null));
    for (final code in ['en', 'ar', 'ur']) {
      setAppLanguage(code);
      expect((lineDirection('24 ست'), amountDirection('kg'), amountText('82.5 kg')), (null, null, '82.5 kg'), reason: code);
    }
  });

  test('files, prompts and saved data keep Latin numbers and Gregorian dates', () async {
    await seedPersianApp();
    addTearDown(fit.resetAllData);
    final report = fit.rangeReport(shiftDays(todayDate(), -60), todayDate());
    final sections = fit.reportCsvSections(report);
    expect(sections.length, greaterThan(3));
    final foreign = RegExp('[۰-۹٠-٩٫٬\u2066-\u2069]');
    final year = RegExp(r'\b20\d\d-\d\d-\d\d');
    for (final (name, text) in [
      ('all workouts', fit.exportCsv()),
      for (final s in sections) (s.name, fit.reportSectionCsv(report, s)),
    ]) {
      expect(foreign.firstMatch(text)?[0], isNull, reason: name);
      expect(year.hasMatch(text), isTrue, reason: name);
    }
    expect(RegExp('[٫٬\u2066-\u2069]').hasMatch(jsonEncode(fit.toJson())), isFalse);
  });

  test('the crawler notices what it is there for', () {
    for (final s in ['21 دسامبر', '۲۱ دسامبر ۲۰۲۶', 'Dec 21', '2026', 'از اوت تا مهر', '۳ مه']) {
      expect(gregorianIn(s), isNotNull, reason: s);
    }
    for (final s in ['همه برنامه‌ها', 'ادامه', '۱ دی ۱۴۰۵', '12٬026 kg', 'Barbell Decline Press', 'Maya', '20260']) {
      expect(gregorianIn(s), isNull, reason: s);
    }
  });

  testWidgets('the date picker is Jalali in Persian and gives back a plain day', (tester) async {
    DateTime? picked;
    Future<void> open(String code) async {
      fit.setLanguage(code);
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(code),
        locale: Locale(code),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => picked = await pickDate(context,
                initialDate: DateTime(2026, 12, 21), firstDate: DateTime(2026), lastDate: DateTime(2027, 6)),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    await open('fa');
    expect(find.text('آذر ۱۴۰۵'), findsOneWidget);
    expect(find.text('۳۱'), findsNothing, reason: 'آذر has 30 days');
    await tester.tap(find.text('۵'));
    await tester.tap(find.text('تأیید'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2026, 11, 26));
    expect((picked!.year, picked!.month, picked!.day), (2026, 11, 26));
    expect(picked!.toIso8601String(), startsWith('2026-11-26'));

    await open('en');
    expect(find.text('December 2026'), findsOneWidget);
    await tester.tap(find.text('5'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2026, 12, 5));
    await tester.pump(const Duration(seconds: 1));
  });

  test('typing a Jalali date with any digits', () {
    const jalali = JalaliCalendarDelegate();
    setAppLanguage('fa');
    final l = const DefaultMaterialLocalizations();
    for (final s in ['۱۴۰۵/۱۰/۰۱', '1405/10/1', ' 1405-10-01 ']) {
      final d = jalali.parseCompactDate(s, l)!;
      expect(DateTime.fromMillisecondsSinceEpoch(d.millisecondsSinceEpoch), DateTime(2026, 12, 22), reason: s);
      expect(jalali.formatCompactDate(d, l), '۱۴۰۵/۱۰/۰۱');
    }
    for (final s in ['', '2026/12/22', '1405/13/01', '1405/12/30', 'سلام']) {
      expect(jalali.parseCompactDate(s, l), isNull, reason: s);
    }
  });

  testWidgets('a range over a leap day is picked in the Jalali calendar and comes back as plain days', (tester) async {
    DateTimeRange? picked;
    fit.setLanguage('fa');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('fa'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => picked = await pickDateRange(context,
              initialDateRange: DateTimeRange(start: DateTime(2025, 3, 10), end: DateTime(2025, 3, 12)),
              firstDate: DateTime(2025, 2, 19), // 1 Esfand 1403
              lastDate: DateTime(2025, 3, 20)), // 30 Esfand 1403, a leap year
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('اسفند ۱۴۰۳'), findsOneWidget);
    await tester.tap(find.text('۲۸'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('۳۰'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ذخیره'));
    await tester.pumpAndSettle();
    expect(picked, DateTimeRange(start: DateTime(2025, 3, 18), end: DateTime(2025, 3, 20)));
    expect((picked!.end.year, picked!.end.month, picked!.end.day), (2025, 3, 20));
    await tester.pump(const Duration(seconds: 1));
  });

  test('a voice hears plain numbers, also one that speaks another language than the app', () {
    setAppLanguage('fa');
    final heard = VoiceCoach.heard = [];
    addTearDown(() => VoiceCoach.heard = null);
    VoiceCoach.say('8 reps, ${amountText('82٫5 kg')}', 'en');
    expect(heard, ['8 reps, 82.5 kg']);
  });
}
