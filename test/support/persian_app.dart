import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/jalali.dart';
import 'package:gymmane/models/gym_pass.dart';
import 'package:gymmane/models/note.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/progress_shot.dart';
import 'package:gymmane/models/route_track.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/health_metrics.dart';
import 'package:gymmane/services/health_steps.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fills the app with fourteen months of training, food, weights, measures, notes and more, in Persian.
///
/// Everything hangs from today, so the dates cross a Jalali and a Gregorian new year whenever the tests run. No amount
/// is between 1990 and 2039, so a number that looks like a Gregorian year is one.
Future<void> seedPersianApp() async {
  SharedPreferences.setMockInitialValues({});
  await Store.instance.init();
  fit.resetAllData();
  fit.sessions.clear();
  fit.setLanguage('fa');
  fit.setUnits('kg');
  fit.onboarded = true;
  fit.weekStartChoice = null;
  fit.updateProfile(name: 'آرش', birthday: DateTime(1994, 5, 14));

  final now = DateTime.now();
  DateTime ago(int days, [int hour = 18, int minute = 30]) => DateTime(now.year, now.month, now.day - days, hour, minute);

  String id(String muscle) => fit.allExercises
      .firstWhere((e) => e.primary == muscle && e.equipment == 'Barbell' && !fit.isCardio(e.id),
          orElse: () => fit.allExercises.firstWhere((e) => e.primary == muscle))
      .id;
  const bench = 'EIeI8Vf', squat = 'qXTaZnJ', dead = 'ila4NZS';
  final run = fit.allExercises.firstWhere((e) => fit.isCardio(e.id)).id;

  final push = fit.createRoutine('سینه و سرشانه');
  final legs = fit.createRoutine('پا');
  for (final x in [bench, id('shoulders'), id('triceps')]) {
    fit.toggleRoutineExercise(push, x);
  }
  for (final x in [squat, dead, id('calves')]) {
    fit.toggleRoutineExercise(legs, x);
  }
  fit.weeklyPlan
    ..[DateTime.saturday] = push
    ..[DateTime.monday] = legs
    ..[now.weekday] = push;

  LoggedExercise logged(String ex, List<LoggedSet> sets) {
    final e = fit.exerciseById(ex)!;
    return LoggedExercise(ex, e.name, e.primary, sets);
  }

  for (var d = 420; d >= 0; d -= d % 7 == 0 ? 3 : 2) {
    final up = (420 - d) / 28;
    final leg = d % 3 == 0;
    fit.sessions.add(LoggedSession(
      ago(d),
      3300 + d % 5 * 240,
      [
        if (leg) ...[
          logged(squat, [
            LoggedSet(5, 40, kind: SetKind.warmup),
            for (var i = 0; i < 4; i++) LoggedSet(8 - i, 72.5 + up * 2.5, rpe: 8.5),
          ]),
          logged(dead, [for (var i = 0; i < 3; i++) LoggedSet(5, 97.5 + up * 2.5)]),
        ] else ...[
          logged(bench, [for (var i = 0; i < 4; i++) LoggedSet(8 - i, 57.5 + up * 1.25, rpe: 8)]),
          logged(id('shoulders'), [for (var i = 0; i < 3; i++) LoggedSet(12, 22.5)]),
        ],
        if (d % 5 == 0) logged(run, [LoggedSet(0, 0, sec: 1530, km: 4.75)]),
      ],
      routineId: leg ? legs : push,
      hrAvg: 128,
      hrMax: 171,
      sleep: 4,
      energy: 3,
      stars: 4.5,
      route: d % 35 == 0
          ? RouteTrack([
              for (var i = 0; i < 60; i++)
                RoutePoint(35.7 + i * 0.0006, 51.4 + (i % 9) * 0.0004, ele: 1310.0 + i, t: i * 25),
            ], climb: 64, kmSplits: const [365, 372, 358])
          : null,
    ));
  }

  for (var d = 400; d >= 0; d -= 6) {
    fit.bodyweight.add(BodyweightEntry(ago(d, 8), 84.6 - (400 - d) * 0.012));
  }
  for (var d = 390; d >= 0; d -= 26) {
    fit.addMeasure('waist', 92.5 - (390 - d) * 0.01, date: ago(d, 9));
    fit.addMeasure('arm', 0, left: 36.5, right: 36.8, date: ago(d, 9));
    fit.addMeasure('bodyfat', 19.4, date: ago(d, 9));
    fit.addPressure(122, 78, pulse: 61, date: ago(d, 9));
  }
  for (final d in [380, 190, 40, 3]) {
    fit.saveNote(
      exerciseId: d == 40 ? bench : '',
      date: ago(d),
      kind: d == 3 ? NoteKind.pain : NoteKind.note,
      text: 'شانه را ۳ سانت پایین‌تر نگه دار، 2 کیلو کمتر',
      links: [if (d == 3) const NoteLink(name: 'ویدیو', url: 'https://example.com/v/12345')],
    );
    fit.shots.add(ProgressEntry(id: 'p$d', date: ago(d), shots: {'front': 'shot$d.jpg'}, weightKg: 82.5));
  }

  fit.setNutritionBeta(true);
  fit.setNutritionGoals(const NutritionGoals(kcal: 2450, protein: 165, carbs: 260, fat: 75));
  final rice = fit.saveFood(name: 'برنج', serving: '1 بشقاب', grams: 180, macros: const Macros(kcal: 234, protein: 4.9, carbs: 51.5, fat: 0.5));
  final chicken = fit.saveFood(name: 'جوجه', grams: 150, macros: const Macros(kcal: 247, protein: 46.5, carbs: 0, fat: 5.4));
  fit.logFood(rice, servings: 1.5, meal: Meal.lunch);
  fit.logFood(chicken, meal: Meal.lunch);
  for (var d = 400; d > 0; d -= 3) {
    fit.foodLog.add(FoodEntry(
        id: 'e$d', at: ago(d, 13), meal: Meal.lunch, name: 'جوجه', grams: 150, per: const Macros(kcal: 1147, protein: 96.5, carbs: 120, fat: 35)));
    fit.waterLog.add(WaterSip(ago(d, 12), 1250));
  }
  fit.addWater(750);
  final creatine = fit.addSupplement('کراتین', dose: '5 g', amount: 5, unit: 'g', stock: 120, at: 8 * 60 + 30, from: ago(200))!;
  fit.addSupplement('ویتامین د', at: 9 * 60, every: 2, from: ago(60), until: ago(-90));
  for (var d = 200; d >= 0; d -= 2) {
    final day = ago(d);
    fit.supplementsTaken['${day.year}-${'${day.month}'.padLeft(2, '0')}-${'${day.day}'.padLeft(2, '0')}'] = {creatine.id};
  }
  for (var d = 300; d >= 0; d -= 11) {
    fit.addRecovery(kind: 'sauna', sec: 900, tempC: 82, date: ago(d, 21));
  }

  final keys = [for (var d = 27; d >= 0; d--) ago(d)]
      .map((d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}');
  fit
    ..stepsOn = true
    ..stepsAccess = HealthAccess.granted
    ..stepsByDay.addAll({for (final (i, k) in keys.indexed) k: 6400 + i * 310})
    ..healthShown.addAll([HealthMetric.sleep, HealthMetric.restingHr, HealthMetric.spo2, HealthMetric.distance])
    ..healthByDay.addAll({
      HealthMetric.sleep: {for (final (i, k) in keys.indexed) k: [410.0 + i]},
      HealthMetric.restingHr: {for (final k in keys) k: [58]},
      HealthMetric.spo2: {for (final k in keys) k: [97.5]},
      HealthMetric.distance: {for (final k in keys) k: [5.4]},
    })
    ..exerciseGoals[bench] = (target: 100, due: ago(-75))
    ..gymPasses.add(const GymPass(id: 'g1', name: 'باشگاه', code: '4006381333931', format: PassFormat.ean13));
  fit.refreshAwards(silent: true);
  // The celebration of a new medal would cover every page.
  fit.pendingAwards.clear();
  // Tells the caches and the screens that the lists above changed.
  fit.setLanguage('fa');
}

/// Taps the countdown away that covers a workout when it starts.
Future<void> skipCountdown(WidgetTester tester) async {
  final skip = find.text('لمس برای شروع الان');
  if (skip.evaluate().isEmpty) return;
  await tester.tap(skip, warnIfMissed: false);
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// A piece of text on the screen and the family its Latin digits are drawn with.
typedef ShownText = ({String text, String? family});

/// Every text laid out under the root view, with the style each part resolves to.
List<ShownText> shownTexts() {
  final out = <ShownText>[];
  void span(InlineSpan s, TextStyle inherited) {
    if (s is! TextSpan) return;
    final style = inherited.merge(s.style);
    if (s.text case final text? when text.trim().isNotEmpty) out.add((text: text, family: style.fontFamily));
    for (final c in s.children ?? const <InlineSpan>[]) {
      span(c, style);
    }
  }

  void visit(RenderObject o) {
    if (o is RenderParagraph) span(o.text, const TextStyle());
    if (o is RenderEditable && o.text != null) span(o.text!, const TextStyle());
    o.visitChildren(visit);
  }

  for (final view in RendererBinding.instance.renderViews) {
    visit(view);
  }
  return out;
}

final _amount = '[0-9۰-۹]+(?:[.,:٫٬][0-9۰-۹]+)*';

/// Two numbers with nothing but a sign (and maybe a Latin unit) between them: '3 / 4', '82.5 kg × 8', '8–12'.
final _pair = RegExp('($_amount)(?:\\s?[A-Za-z%٪]{1,6})?[\\s\u2066-\u2069]*[×x/–—+@→−-][\\s\u2066-\u2069]*@?($_amount)');

final _persianLetter = RegExp('[\u0621-\u064A\u067E-\u06D3]');
final _latinOrPersianDigit = RegExp('[0-9۰-۹]');

/// A plus or minus and its number: '+2.5'.
final _signed = RegExp('(?<![0-9۰-۹\\p{L}%٪]\\s?[\u2066-\u2069]?)([+−-])\\s?($_amount)', unicode: true);

/// A number and its Latin unit or percent sign: '82.5 kg'. (In a sentence '۵۰٪' with the Persian sign is left to the
/// direction rules, as in all Persian text.)
final _unit = RegExp('($_amount)\\s?((?:kg|lb|g|mg|ml|L|t|km|mi|cm|min|h|s|kcal|kJ|bpm|m|%)(?![A-Za-z]))');

/// Numbers that a Persian line shows the wrong way round. Arithmetic, amounts and signs run left to right in Persian
/// too, but the direction rules of the text turn '82.5 kg × 8' into '8 × 82.5 kg' and '+2.5' into '2.5+'.
List<String> misorderedNumbers() {
  final out = <String>[];
  void check(RenderParagraph p) {
    final text = p.text.toPlainText(includeSemanticsLabels: false);
    Rect? box(int start, int end) {
      final b = p.getBoxesForSelection(TextSelection(baseOffset: start, extentOffset: end));
      return b.isEmpty ? null : b.map((x) => x.toRect()).reduce((a, c) => a.expandToInclude(c));
    }

    if (p.textDirection == TextDirection.ltr && 
        text.split('\n').any((l) => _persianLetter.hasMatch(l) && _latinOrPersianDigit.hasMatch(l))) {
      out.add('Persian line that runs left to right: "$text"');
    }
    for (final (what, pattern) in [('order', _pair), ('sign', _signed), ('unit', _unit)]) {
      for (final m in pattern.allMatches(text)) {
        final a = m[1]!, b = m[2]!;
        final first = box(m.start, m.start + a.length), second = box(m.end - b.length, m.end);
        if (first == null || second == null || (first.center.dy - second.center.dy).abs() > first.height / 2) continue;
        if (first.center.dx > second.center.dx) out.add('$what of "${m[0]}" in "$text"');
      }
    }
  }

  void visit(RenderObject o) {
    if (o is RenderParagraph && !o.debugNeedsLayout) check(o);
    o.visitChildren(visit);
  }

  for (final view in RendererBinding.instance.renderViews) {
    visit(view);
  }
  return out;
}

/// Labels, values, hints and tooltips read out by a screen reader. On the web they are also the page's own text.
List<String> spokenTexts() {
  final out = <String>[];
  void visit(SemanticsNode n) {
    final d = n.getSemanticsData();
    out.addAll([d.label, d.value, d.hint, d.tooltip].where((s) => s.trim().isNotEmpty));
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  for (final view in RendererBinding.instance.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
  }
  return out;
}

const _letter = '[\u0621-\u064A\u066E-\u06D3\u200Ca-zA-Z]';

final _gregorianMonths = RegExp(
  '(?<!$_letter)(ژانویه|ژانویهٔ|فوریه|مارس|آوریل|آپریل|مه|ژوئن|ژوئیه|جولای|ژوئیهٔ|اوت|آگوست|سپتامبر|اکتبر|نوامبر|دسامبر|'
  'January|February|March|April|June|July|August|September|October|November|December|'
  'Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sept?|Oct|Nov|Dec)(?!$_letter)',
);
final _gregorianYear = RegExp(r'(?<!\d)(199\d|20[0-3]\d)(?!\d)');

/// A Gregorian month or year in the text, or null.
String? gregorianIn(String text) {
  final plain = latinDigits(text);
  return _gregorianMonths.firstMatch(plain)?[0] ?? _gregorianYear.firstMatch(plain)?[0];
}

/// Families that draw Latin digits as Persian ones.
bool drawsPersianDigits(String? family) => family == AppTheme.digits || family == AppTheme.persianNumerals;

/// Loads the fonts of the app and the icons, so that pictures look like the real thing.
Future<void> loadRealFonts() async {
  Future<void> load(String family, Iterable<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(File(f).readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await loader.load();
  }

  const weights = ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black'];
  for (final family in ['Nunito', 'Vazirmatn', 'VazirmatnFa']) {
    await load(family, weights.map((w) => 'assets/fonts/$family-$w.ttf'));
  }
  await load('Anton', ['assets/fonts/Anton-Regular.ttf']);
  await load('SpaceMono', ['assets/fonts/SpaceMono-Regular.ttf', 'assets/fonts/SpaceMono-Bold.ttf']);
  await load('InstrumentSerif', ['assets/fonts/InstrumentSerif-Regular.ttf']);
  await load('Archivo', ['assets/fonts/Archivo-Variable.ttf']);

  final flutter = Platform.environment['FLUTTER_ROOT'] ?? '';
  final material = File('$flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (material.existsSync()) await load('MaterialIcons', [material.path]);

  final config = jsonDecode(await File('.dart_tool/package_config.json').readAsString()) as Map;
  final phosphor = (config['packages'] as List).firstWhere((p) => (p as Map)['name'] == 'phosphoricons_flutter') as Map;
  final root = Uri.parse('${phosphor['rootUri']}/').toFilePath();
  for (final (family, file) in [
    ('Regular', 'Phosphor'),
    for (final w in ['Thin', 'Light', 'Bold', 'Fill', 'Duotone']) (w, 'Phosphor-$w'),
  ]) {
    await load('packages/phosphoricons_flutter/Phosphor$family', ['${root}lib/fonts/$file.ttf']);
  }
}
