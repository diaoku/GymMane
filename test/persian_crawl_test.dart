import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/app_shell.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/catalog/exercise_catalog.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/screens/about_screen.dart';
import 'package:gymmane/screens/circuit_screen.dart';
import 'package:gymmane/screens/exercises_screen.dart';
import 'package:gymmane/screens/gym_pass_screen.dart';
import 'package:gymmane/screens/home_screen.dart';
import 'package:gymmane/screens/ladder_sheet.dart';
import 'package:gymmane/screens/measures_screen.dart';
import 'package:gymmane/screens/nutrition_screen.dart';
import 'package:gymmane/screens/plan_import_sheet.dart';
import 'package:gymmane/screens/pressure_screen.dart';
import 'package:gymmane/screens/progress_screen.dart';
import 'package:gymmane/screens/recap_screen.dart';
import 'package:gymmane/screens/recovery_screen.dart';
import 'package:gymmane/screens/routines_screen.dart';
import 'package:gymmane/screens/session_screen.dart';
import 'package:gymmane/screens/settings_screen.dart';
import 'package:gymmane/screens/share_sheet.dart';
import 'package:gymmane/screens/start_sheet.dart';
import 'package:gymmane/screens/sticker_screen.dart';
import 'package:gymmane/screens/strava_sheet.dart';
import 'package:gymmane/screens/tool_detail_screen.dart';
import 'package:gymmane/screens/trend_screen.dart';
import 'package:gymmane/services/food_library.dart';
import 'package:gymmane/services/health_metrics.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/widgets/auto_backup_sheet.dart';
import 'package:gymmane/widgets/body_rulers.dart';
import 'package:gymmane/widgets/date_picker.dart';
import 'package:gymmane/widgets/day_off_sheet.dart';
import 'package:gymmane/widgets/exercise_history_sheet.dart';
import 'package:gymmane/widgets/exercise_preview.dart';
import 'package:gymmane/widgets/health_cards.dart';
import 'package:gymmane/widgets/hevy_paste_sheet.dart';
import 'package:gymmane/widgets/medal_shelf.dart';
import 'package:gymmane/widgets/muscle_goals_sheet.dart';
import 'package:gymmane/widgets/note_kit.dart';
import 'package:gymmane/widgets/progression_sheet.dart';
import 'package:gymmane/widgets/race_sheet.dart';
import 'package:gymmane/widgets/report_sheet.dart';
import 'package:gymmane/widgets/share_cards.dart';
import 'package:gymmane/widgets/share_looks.dart';
import 'package:gymmane/widgets/steps_card.dart';
import 'package:gymmane/widgets/voice_sheet.dart';
import 'package:gymmane/widgets/watch_sheet.dart';
import 'package:gymmane/widgets/weight_stack_sheet.dart';
import 'package:gymmane/widgets/workout_notes.dart';

import 'support/persian_app.dart';

/// Technical texts that keep Latin digits on purpose. Add one only when a machine or a person has to read it as it is.
final _technical = <(String, bool Function(ShownText t))>[
  ('the version number', (t) => t.text.contains(kAppVersion)),
  ('web addresses', (t) => t.text.contains('://')),
  ('the number under a bar code', (t) => RegExp(r'^\d{8,}$').hasMatch(t.text)),
  ('prompts and templates to copy into a chatbot', (t) => t.family == 'monospace'),
];

final _latinDigit = RegExp('[0-9]');

/// A Latin decimal point or thousands comma inside a number.
final _latinSign = RegExp(r'[0-9۰-۹][.,][0-9۰-۹]');

String? _problem(ShownText t) {
  if (_technical.any((a) => a.$2(t))) {
    return _latinDigit.hasMatch(t.text) && drawsPersianDigits(t.family) ? 'technical text in Persian digits' : null;
  }
  if (gregorianIn(t.text) case final g?) return 'Gregorian "$g"';
  if (_latinDigit.hasMatch(t.text) && !drawsPersianDigits(t.family)) return 'Latin digits (${t.family})';
  if (_latinSign.hasMatch(t.text)) return 'Latin number sign';
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(seedPersianApp);
  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
    fit.resetAllData();
    fit.setLanguage('en');
  });

  /// Opens the app, runs each entry and reads everything that shows up; those in [paged] page by page.
  Future<void> crawl(WidgetTester tester, Map<String, void Function(BuildContext context)> pages,
      {Set<String> paged = const {}}) async {
    // A phone's width and a very tall page, so that lazy lists build all of their parts.
    tester.view.physicalSize = const Size(412, 9000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(FoodLibrary.load);
    final semantics = tester.ensureSemantics();
    final onError = FlutterError.onError;
    // Missing pictures and overflows are other tests' business.
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = onError);

    final bad = <String>[];
    var read = 0;
    final home = <String>{};
    try {
      for (final page in pages.entries) {
        fit.resetRoute('home');
        await tester.pumpWidget(GymManeApp(key: UniqueKey()));
        await tester.pump(const Duration(milliseconds: 400));
        page.value(tester.element(find.byType(AppShell)));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        if (page.key == 'session') await skipCountdown(tester);
        void look(String name) {
          final shown = shownTexts();
          final texts = {for (final s in shown) s.text};
          if (name == 'home') {
            home.addAll(texts);
          } else {
            // Collected, so that one run names every page.
            if (texts.difference(home).isEmpty) bad.add('$name: did not open');
          }
          read += shown.length;
          for (final t in shown) {
            final p = _problem(t);
            if (p != null) bad.add('$name: $p in "${t.text}"');
          }
          bad.addAll(misorderedNumbers().map((s) => '$name: $s'));
          for (final s in spokenTexts()) {
            if (s.contains('://') || s.contains(kAppVersion)) continue;
            if (gregorianIn(s) case final g?) bad.add('$name: Gregorian "$g" read out in "$s"');
          }
          if (shown.length < 4) bad.add('$name: is empty');
        }

        look(page.key);
        if (paged.contains(page.key)) {
          final view = tester.widget<PageView>(find.byType(PageView).first);
          final count = view.childrenDelegate.estimatedChildCount!;
          expect(count, greaterThan(3), reason: page.key);
          for (var i = 1; i < count; i++) {
            view.controller!.jumpToPage(i);
            for (var k = 0; k < 6; k++) {
              await tester.pump(const Duration(milliseconds: 500));
            }
            look('${page.key} $i');
          }
        }
        if (fit.session != null) fit.saveAndExit();
      }
    } catch (_) {
      // Left silenced, the test would hang instead of failing.
      FlutterError.onError = onError;
      rethrow;
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    FlutterError.onError = onError;
    tester.takeException();
    semantics.dispose();
    debugPrint('read $read texts on ${pages.length} pages');
    expect(bad.toSet().toList(), isEmpty, reason: '\n${bad.toSet().join('\n')}');
  }

  testWidgets('every page speaks Persian numbers and Jalali dates', (tester) async {
    await crawl(tester, {
      for (final r in [
        'home', 'progress', 'train', 'exercises', 'tools', 'settings', 'preferences', 'moments', 'awards', 'passes',
        'about', 'routines', 'ai-plan', 'measures', 'places', 'timeline', 'notes', 'nutrition', 'recovery', 'routes',
        'health', 'coach', //
      ])
        r: (_) => fit.pushRoute(r),
      for (final id in ['general', ...const SettingsScreen().searchRows.map((r) => r.$1).toSet()])
        'preferences/$id': (_) => fit.pushRoute('preferences/$id'),
      for (final tool in kToolMeta) 'tool ${tool.id}': (_) => fit.openTool(tool.id),
      'history': (_) => fit.goHistory(),
      'history, a year ago': (_) => fit.goHistory(month: todayDate().calAddMonths(-12)),
      'exercise': (_) => fit.openExercise('EIeI8Vf'),
      'workout': (_) => fit.openWorkout(fit.sessions.last),
      'compare': (_) => fit.goCompare(),
      'note editor': (_) => fit.openNoteEditor(),
      'routine editor': (_) => fit.openRoutine(fit.routines.first.id),
      'session': (_) => fit.startRoutine(fit.routines.first),
      'session at rest': (_) {
        fit
          ..startRoutine(fit.routines.first)
          ..toggleSet(0, 0);
      },
      'session holding': (_) {
        fit
          ..startRoutine(fit.routines.first)
          ..startHold(0, 0);
      },
      'session done': (_) {
        fit.startRoutine(fit.routines.first);
        for (final (i, e) in fit.session!.exercises.indexed) {
          for (var j = 0; j < e.sets.length; j++) {
            fit.toggleSet(i, j);
          }
        }
        fit.finishSession();
      },
      'recovery live': (_) {
        fit.startRecoveryLive('sauna', const [('heat', 900)], tempC: 82);
        fit.pushRoute('recovery');
      },
      'session overview': (c) {
        fit.startRoutine(fit.routines.first);
        showSessionOverview(c);
      },
      // Last, because it leaves the app without the page the others open from.
      'welcome': (_) {
        fit.onboarded = false;
        fit.setLanguage('fa'); // rebuilds the app
      },
    }, paged: {'welcome'});
  });

  testWidgets('so do the sheets', (tester) async {
    final today = todayDate();
    await crawl(tester, {
      'home': (_) {},
      'day': (c) => showDaySheet(c, fit.sessions.last.dayKey),
      'bodyweight': showBodyweightSheet,
      'all bodyweights': showAllBodyweights,
      'log bodyweight': showLogBodyweightSheet,
      'measure': (c) => showMeasureSheet(c, 'waist'),
      'pressure': (c) => showMeasureSheet(c, 'bp'),
      'start': showStartSheet,
      'weekly goal': showWeeklyGoalSheet,
      'move day': (c) => showMoveDaySheet(c, fit.routines.first),
      'routine menu': (c) => showRoutineMenu(c, fit.routines.first),
      'profile': showProfileSheet,
      'share streak': (c) => showShareSheet(c),
      'share summary': (c) => showShareSheet(c, initial: ShareKind.values.last),
      'sticker': (c) => showStickerEditor(c, fit.sessions.last, prs: 1),
      'sticker with a route': (c) => showStickerEditor(c, fit.sessions.lastWhere((s) => s.route != null)),
      'strava': showStravaSheet,
      'month recap': openRecap,
      'year recap': (c) => openRecap(c, year: today.calYear),
      'pass': (c) => showGymPass(c, fit.gymPasses.first),
      'recovery': (c) => showRecoverySheet(c, 'sauna'),
      'plates': (c) => showPlateSheet(c, 102.5),
      'zones': showBodyZones,
      'water': showWaterSheet,
      'fasting': showFastingSheet,
      'add food': (c) => showAddFoodSheet(c, Meal.lunch),
      'food': (c) => showLogFoodSheet(c, fit.foods.first, Meal.lunch),
      'food info': (c) => showFoodInfoSheet(c, fit.foods.first, Meal.lunch),
      'food editor': (c) => showFoodEditor(c, food: fit.foods.first),
      'food entry': (c) => showEntrySheet(c, fit.foodLog.first),
      'quick food': (c) => showQuickAddSheet(c, Meal.lunch),
      'food goals': showGoalsSheet,
      'food week': showWeekSheet,
      'supplement': (c) => showSupplementInfo(c, fit.supplements.first),
      'supplement editor': (c) => showSupplementEditor(c, supp: fit.supplements.last),
      'supplement progress': (c) => showSuppProgress(c, id: fit.supplements.first.id),
      'day off': (c) => showDayOffSheet(c, today),
      'exercise history': (c) => showExerciseHistorySheet(c, 'EIeI8Vf'),
      'exercise preview': (c) => showExercisePreview(c, fit.exerciseById('EIeI8Vf')!),
      'health': (c) => showHealthDetail(c, HealthMetric.sleep),
      'steps': showStepsSheet,
      'paste a workout': (c) => showHevyPasteSheet(c, onImport: (_) {}),
      'medal': (c) => showMedalSheet(c, AwardId.workouts50),
      'muscle goals': showMuscleGoalsSheet,
      'muscle recovery': showMuscleRecoverySheet,
      'notes of a day': (c) => showNoteDaySheet(c, fit.notes.first.date),
      'note': (c) => showNoteSheet(c, fit.notes.last),
      'exercise notes': (c) => showWorkoutNotesSheet(c, 'EIeI8Vf'),
      'race': showRaceSheet,
      'report': showReportSheet,
      'trend': (c) => openTrendScreen(c, title: 'روند', series: exerciseTrendSeries('EIeI8Vf')),
      'bodyweight trend': openBodyweightTrend,
      'pressure page': openPressureScreen,
      'health trend': (c) => openHealthTrend(c, HealthMetric.sleep),
      'edit a logged exercise': (c) => showEditLoggedSheet(c, fit.sessions.last, fit.sessions.last.exercises.first),
      'today menu': (c) => showTodayPlanMenu(c, fit.routines.first),
      'circuit': showCircuitEditor,
      'ladder': (c) => showLadderSheet(c, fit.routines.first.id, fit.exerciseById('EIeI8Vf')!),
      'progression': (c) => showProgressionSheet(c, 'EIeI8Vf'),
      'breathing': showBreathSheet,
      'fast': (c) => showFastEditor(c),
      'food values': (c) => showEntryValuesSheet(c, fit.foodLog.first),
      'dish': (c) => showDishEditor(c),
      'meal plan': showNewPlanSheet,
      'batch': (c) => showBatchEditor(c),
      'trackers': showTrackersSheet,
      'watch': showWatchSheet,
      'automatic copy': showAutoBackupSheet,
      'voice': showVoiceSheet,
      'plan to import': (c) => showPlanImportSheet(c, text: fit.exportPlanJson(fit.routines)),
      'weight stack': (c) => showWeightStackSheet(c, 'EIeI8Vf'),
      'age': editAge,
      'height': editHeight,
      'date': (c) => pickDate(c, initialDate: today, firstDate: shiftDays(today, -900), lastDate: today),
      'years': (c) => pickDate(c,
          initialDate: today, firstDate: shiftDays(today, -9000), lastDate: today, initialDatePickerMode: DatePickerMode.year),
      'range': (c) => pickDateRange(c,
          initialDateRange: DateTimeRange(start: shiftDays(today, -40), end: today),
          firstDate: shiftDays(today, -900),
          lastDate: today),
      'time': (c) => showTimePicker(context: c, initialTime: const TimeOfDay(hour: 17, minute: 25)),
    }, paged: {'month recap', 'year recap'});
  });

  testWidgets('so do the pictures people share', (tester) async {
    final lift = fit.sessions.lastWhere((s) => s.route == null);
    final route = fit.sessions.lastWhere((s) => s.route != null);
    void show(BuildContext context, List<Widget> cards) => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => Material(child: SingleChildScrollView(child: Column(children: cards))),
        ));
    await crawl(tester, {
      'home': (_) {},
      for (final (name, s) in [('workout', lift), ('route', route)])
        '$name looks': (c) => show(c, [
              for (var i = 0; i < 20; i++)
                SizedBox(
                  width: ShareLook.widthOf(s, i),
                  child: ShareLook(
                      facts: ShareFacts.of(s, 2), look: i, color: Colors.white, line: Colors.orange, showDate: true),
                ),
            ]),
      for (final (name, recap) in [('month', fit.recapFor(todayDate().calAddMonths(-1))), ('year', fit.recapForYear(todayDate().calYear))])
        '$name recap cards': (c) => show(c, [
              for (var i = 0; i < 5; i++)
                FittedBox(child: SizedBox(width: 360, height: 640, child: RecapCard(recap: recap, variant: i))),
            ]),
    });
  });
}
