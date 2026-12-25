import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/app_shell.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/screens/nutrition_screen.dart';
import 'package:gymmane/screens/progress_screen.dart';
import 'package:gymmane/screens/recap_screen.dart';
import 'package:gymmane/screens/share_sheet.dart';
import 'package:gymmane/screens/sticker_screen.dart';
import 'package:gymmane/screens/trend_screen.dart';
import 'package:gymmane/services/custom_font.dart';
import 'package:gymmane/services/font_digits.dart';
import 'package:gymmane/services/food_library.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/date_picker.dart';
import 'package:gymmane/widgets/note_kit.dart';
import 'package:gymmane/widgets/report_sheet.dart';
import 'package:gymmane/widgets/share_looks.dart';

import 'support/persian_app.dart';

/// Pictures of the Persian app on a phone, to look at by eye. Off unless GYMMANE_PICTURES names a folder:
///
///     GYMMANE_PICTURES=C:/pictures flutter test test/persian_pictures_test.dart
///
/// GYMMANE_FONT may name one font file to use as the server's own font would be.
void main() {
  final folder = Platform.environment['GYMMANE_PICTURES'] ?? '';
  final own = Platform.environment['GYMMANE_FONT'] ?? '';

  setUp(seedPersianApp);

  testWidgets('pictures', (tester) async {
    final frame = GlobalKey();
    await tester.runAsync(() async {
      debugPrint('fonts');
      await loadRealFonts();
      debugPrint('food');
      await FoodLibrary.load();
      Directory(folder).createSync(recursive: true);
      if (own.isNotEmpty) {
        final bytes = await File(own).readAsBytes();
        for (final (family, data) in [(CustomFont.family, bytes), (CustomFont.persianFamily, withPersianDigits(bytes)!)]) {
          await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(data)))).load();
        }
        AppTheme.persian = CustomFont.family;
        AppTheme.persianNumerals = CustomFont.persianFamily;
        fit.setLanguage('fa');
      }
    });
    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final onError = FlutterError.onError;
    FlutterError.onError = (d) => debugPrint(d.exceptionAsString().split('\n').first);

    Future<void> shoot(String name, void Function(BuildContext) open, {double height = 915}) async {
      debugPrint(name);
      tester.view.physicalSize = Size(412 * 2, height * 2);
      fit.resetRoute('home');
      await tester.pumpWidget(RepaintBoundary(key: frame, child: GymManeApp(key: UniqueKey())));
      await tester.pump(const Duration(milliseconds: 500));
      open(tester.element(find.byType(AppShell)));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 400));
      }
      if (name == 'session') await skipCountdown(tester);
      await tester.runAsync(() async {
        final box = frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$folder/$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    final today = todayDate();
    await shoot('home', (_) {}, height: 1700);
    if (own.isEmpty) {
      await shoot('progress', (_) => fit.pushRoute('progress'), height: 2600);
      await shoot('history', (_) => fit.goHistory(month: today.calAddMonths(-1)), height: 1200);
      await shoot('nutrition', (_) => fit.pushRoute('nutrition'), height: 2400);
      await shoot('profile', (_) => fit.pushRoute('settings'), height: 1500);
      await shoot('routines', (_) => fit.pushRoute('routines'));
      await shoot('trend', (c) => openTrendScreen(c, title: 'روند', series: exerciseTrendSeries('EIeI8Vf')));
      await shoot('report', (c) => showReportSheet(c), height: 1300);
      await shoot('session', (_) => fit.startRoutine(fit.routines.first));
      fit.saveAndExit();
      await shoot('recap', openRecap);
      for (final (name, look) in [('sets', 7), ('week', 9), ('day', 12), ('body', 15)]) {
        await shoot('look-$name', (c) => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) {
              final s = fit.sessions.lastWhere((s) => s.route == null);
              return Material(
                color: Colors.black,
                child: Center(
                  child: SizedBox(
                    width: ShareLook.widthOf(s, look),
                    child: ShareLook(
                        facts: ShareFacts.of(s, 2), look: look, color: Colors.white, line: Colors.orange, showDate: true),
                  ),
                ),
              );
            })));
      }
      await shoot('awards', (_) => fit.pushRoute('awards'));
      await shoot('day', (c) => showDaySheet(c, fit.sessions.last.dayKey));
      await shoot('share', (c) => showShareSheet(c));
      await shoot('sticker', (c) => showStickerEditor(c, fit.sessions.lastWhere((s) => s.route != null)));
      await shoot('supplement', (c) => showSuppProgress(c, id: fit.supplements.first.id));
      await shoot('notes', (_) => fit.goNotes());
      await shoot('note-day', (c) => showNoteDaySheet(c, fit.notes.last.date));
      await shoot('date', (c) => pickDate(c, initialDate: today, firstDate: shiftDays(today, -900), lastDate: today));
      await shoot('time', (c) => showTimePicker(context: c, initialTime: const TimeOfDay(hour: 17, minute: 25)));
    }
    fit.resetAllData();
    fit.setLanguage('en');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    FlutterError.onError = onError;
    tester.takeException();
  }, skip: folder.isEmpty);
}
