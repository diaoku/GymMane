// The real pages with a fake server and sample data, for the eye. Skipped unless REAL_OUT names a folder:
//   REAL_OUT=C:/some/folder flutter test test/real_pages_test.dart
// REAL_ONLY=today,live renders only the pictures whose name contains one of these words.
// REAL_WIDTH=320, REAL_HEIGHT=700, REAL_TEXT=1.6, REAL_THEME=light change every picture, REAL_LONG=1 gives the exercises long names.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/desktop.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/coach_api.dart';
import 'package:gymmane/services/coach_menu.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/progress_reminder.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/state/coach_state.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _out = Platform.environment['REAL_OUT'];
final _only = (Platform.environment['REAL_ONLY'] ?? '').split(',').where((x) => x.isNotEmpty).toList();

double? _number(String key) => double.tryParse(Platform.environment[key] ?? '');
final _width = _number('REAL_WIDTH'), _height = _number('REAL_HEIGHT'), _text = _number('REAL_TEXT');
final _theme = Platform.environment['REAL_THEME'];
final _long = Platform.environment['REAL_LONG'] != null;

final _wd = todayDate().weekday;

Map<String, dynamic> _ex(String name, String fa, List<Map<String, Object?>> sets,
        {String cue = '', String muscle = 'quads', int rest = 120}) =>
    {
      'name': name,
      'name_fa': _long ? '$fa با دمبل روی نیمکت شیب‌دار با مکث در پایین' : fa,
      'category': 'strength',
      'muscle': muscle,
      'sets': sets,
      'rest_sec': rest,
      'tempo': '',
      'cue_fa': cue,
      'alt': '',
    };

Map<String, Object?> _set(num kg, int reps, {int max = 0, String kind = 'normal', int sec = 0}) =>
    {'reps': reps, 'reps_max': max, 'weight_kg': kg, 'rpe': 0, 'sec': sec, 'kind': kind};

List<Map<String, Object?>> _sets(int n, num kg, int reps, {int max = 0}) =>
    [for (var i = 0; i < n; i++) _set(kg, reps, max: max)];

final _legs = [
  _ex('Barbell Back Squat', 'اسکات', _sets(4, 100, 8), cue: 'کمر صاف، زانو هم‌راستای پنجه'),
  _ex('Leg Press', 'پرس پا', [_set(90, 12, kind: 'warmup'), ..._sets(4, 180, 8, max: 10)]),
  _ex('Romanian Deadlift', 'ددلیفت رومانیایی', _sets(3, 72.5, 10), muscle: 'hamstrings'),
  _ex('Leg Extension', 'جلو پا دستگاه', [..._sets(3, 45, 12), _set(35, 8, kind: 'drop'), _set(25, 10, kind: 'drop')]),
  _ex('Crunch', 'کرانچ', _sets(3, 0, 20), muscle: 'abdomen'),
  _ex('Standing Calf Raise', 'ساق پا ایستاده', _sets(3, 60, 15), muscle: 'calves'),
];

Map<String, dynamic> _day(int weekday, String slot, String title, List<Map<String, dynamic>> exercises,
        {int minutes = 60, List<Map<String, dynamic>> cardio = const []}) =>
    {
      'weekday': weekday,
      'slot': slot,
      'title': title,
      'type': exercises.isEmpty ? 'cardio' : 'strength',
      'duration_min': minutes,
      'routine_name': title,
      'warmup_fa': 'ده دقیقه دوچرخه',
      'exercises': exercises,
      'cardio': cardio,
      'cooldown_fa': 'ده دقیقه کشش پا و کمر',
      'notes_fa': '',
    };

Map<String, dynamic> _week({bool two = false}) => {
      'summary_fa': 'هفته‌ی حجم با تمرکز بر پا',
      'focus_fa': 'اسکات',
      'deload': false,
      'days': [
        _day(_wd, two ? 'pm' : 'single', 'پا و شکم', _legs),
        if (two)
          _day(_wd, 'am', 'هوازی', const [], minutes: 25, cardio: [
            {'name': 'Treadmill Run', 'name_fa': 'دویدن', 'kind': 'machine', 'minutes': 25, 'km': 4, 'intensity_fa': 'زون ۲', 'hr_zone': 2, 'intervals_fa': ''},
          ]),
        _day(_wd % 7 + 1, 'single', 'سینه و پشت بازو', [
          _ex('Barbell Bench Press', 'پرس سینه', _sets(4, 70, 8), muscle: 'chest'),
          _ex('Triceps Pushdown', 'پشت بازو سیم‌کش', _sets(3, 30, 12), muscle: 'triceps'),
        ]),
        _day((_wd + 2) % 7 + 1, 'single', 'زیربغل و جلو بازو', [
          _ex('Lat Pulldown', 'زیربغل سیم‌کش', _sets(4, 55, 10), muscle: 'lats'),
        ]),
      ],
      'nutrition': {'kcal': 2600, 'protein_g': 170, 'carbs_g': 280, 'fat_g': 80, 'water_l': 3, 'notes_fa': 'پروتئین را پخش کن'},
      'red_flag': '',
      'review': {'approved': true, 'fixed': false, 'score': 9, 'issues_fa': <String>[], 'must_fix': <String>[], 'summary_fa': ''},
    };

final _meals = <String, dynamic>{
  'week': {
    'targets': {'kcal': 2600, 'protein_g': 170, 'carbs_g': 280, 'fat_g': 80, 'water_l': 3, 'notes_fa': ''},
    'days': [
      {
        'weekday': _wd,
        'meals': [
          for (final (slot, time, title, foods) in const [
            ('breakfast', '08:00', 'املت و نان سنگک', [('تخم‌مرغ', 150, 210), ('نان سنگک', 80, 200)]),
            ('lunch', '13:30', 'جوجه با برنج', [('جوجه', 200, 330), ('برنج', 250, 320)]),
            ('snack', '17:00', 'ماست و گردو', [('ماست', 200, 120), ('گردو', 20, 130)]),
            ('dinner', '20:30', 'خوراک عدسی', [('عدسی', 300, 340)]),
          ])
            {
              'slot': slot,
              'time': time,
              'title_fa': title,
              'recipe_fa': '',
              'items': [
                for (final (n, g, k) in foods)
                  {'name_fa': n, 'grams': g, 'kcal': k, 'protein': 20, 'carbs': 30, 'fat': 8},
              ],
            },
        ],
        'kcal': 2600,
        'protein': 170,
        'carbs': 280,
        'fat': 80,
      },
    ],
    'shopping': [
      {'item_fa': 'سینه‌ی مرغ', 'amount_fa': '۱٫۵ کیلو'},
      {'item_fa': 'برنج', 'amount_fa': '۲ کیلو'},
    ],
    'notes_fa': '',
  },
};

final _habits = <String, dynamic>{
  'quit': {
    'active': true,
    'method': 'schedule',
    'perDay': 15,
    'plan': {
      'summary_fa': 'هر هفته سه نخ کمتر',
      'steps': [
        {'from_day': 1, 'to_day': 7, 'max_per_day': 10, 'interval_min': 90, 'rule_fa': 'فقط بعد از غذا'},
        {'from_day': 8, 'to_day': 14, 'max_per_day': 7, 'interval_min': 120, 'rule_fa': 'صبح‌ها نه'},
      ],
    },
  },
  'stats': {'freeHours': 30, 'avoided': 22, 'saved': 110000},
  'today': {'day': 3, 'max': 10, 'interval': 90, 'smoked': 2},
  'days': <String, dynamic>{},
};

void main() {
  if (_out == null) {
    test('real pages', () {}, skip: 'set REAL_OUT to render the pictures');
    return;
  }
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
    for (final family in ['Vazirmatn', 'Nunito']) {
      final loader = FontLoader(family);
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']) {
        loader.addFont(file('assets/fonts/$family-$w.ttf'));
      }
      await loader.load();
    }
    final sdk = File(Platform.resolvedExecutable).parent.path.split(RegExp(r'[\\/]bin[\\/]')).first;
    final material = File('$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (material.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(file(material.path))).load();
    }
    final icons = Directory('C:/gmpub/hosted/pub.dev')
        .listSync()
        .firstWhere((d) => d.path.contains('phosphoricons_flutter'))
        .path;
    for (final (name, tail) in [('Regular', ''), ('Bold', '-Bold'), ('Fill', '-Fill'), ('Light', '-Light')]) {
      final loader = FontLoader('packages/phosphoricons_flutter/Phosphor$name')
        ..addFont(file('$icons/lib/fonts/Phosphor$tail.ttf'));
      await loader.load();
    }
  });

  late Map<String, dynamic> status;
  final answers = <String, Object?>{};

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    ProgressReminder.instance.enabled = false;
    fit.resetAllData();
    setAppLanguage('fa');
    fit
      ..setLanguage('fa')
      ..onboarded = true
      ..startCountdown = false
      ..setThemePref('dark')
      ..awardsSeen.clear()
      ..pendingAwards.clear();
    ServerLink.instance.available = true;
    status = {
      'settings': {
        'provider': 'jarvis',
        'models': {'plan': 'GPT_3_1_ASTRA', 'review': 'GEMINI_4_NEON'},
        'providers': {
          'jarvis': {'hasKey': true, 'models': ['GPT_3_1_ASTRA', 'GEMINI_4_NEON'], 'currency': 'IRT'},
        },
        'labels': {'GPT_3_1_ASTRA': 'GPT 6.3 Astra'},
      },
      'usage': {'currency': 'IRT', 'toman': 12000, 'budgetToman': 500000},
      'plans': <String, dynamic>{'week': _week()},
      'gyms': [
        {'id': 'g1', 'name': 'باشگاه انقلاب', 'equipment': ['هالتر', 'دمبل', 'دستگاه پرس پا'], 'active': true},
        {'id': 'g2', 'name': 'خانه', 'equipment': ['کش', 'دمبل']},
      ],
      'readiness': {'score': 72, 'level': 'normal', 'why': ['خواب خوب', 'کوفتگی کم']},
      'onboarded': true,
      'admin': true,
      'person': 'آرش',
    };
    answers
      ..clear()
      ..addAll({
        'habits': _habits,
        'meals': _meals,
        'threads': [
          {'id': 'a', 'title': 'درد زانو', 'count': 4, 'updated': '2026-12-18T10:00:00Z', 'last': 'بهتره'},
          {'id': 'b', 'title': 'برنامه‌ی سفر', 'count': 2, 'updated': '2026-12-10T10:00:00Z', 'last': 'سه جلسه‌ی کوتاه'},
        ],
        'stalls': [
          {'name': 'Barbell Bench Press', 'best': 105.0, 'bestOn': '2026-11-20', 'recent': 103.0, 'weeks': 4},
        ],
        'gyms': status['gyms'],
        'board': [
          {'name': 'آرش', 'adherence': 90, 'sessions7': 4, 'prs30': 2, 'bodyFat': 18, 'weightChange30': -1.5},
          {'name': 'رضا', 'adherence': 70, 'sessions7': 3, 'prs30': 1, 'bodyFat': 22, 'weightChange30': 2},
        ],
        'health': {
          'history': 'مینیسک راست',
          'medication': '',
          'allergies': 'بادام',
          'blood': [
            for (final d in ['2026-09-01', '2026-12-01'])
              {
                'date': d,
                'values': [
                  {'name': 'Vitamin D', 'value': 18, 'unit': 'ng/mL', 'flag': 'low'},
                ],
              },
          ],
        },
        'memory': {
          'profile': {'سن': '30', 'هدف‌ها': 'قدرت، کاهش چربی', 'هدف‌های اصلی': 'حجم'},
          'facts': [
            {'id': 'f', 'cat': 'goal', 'text': 'رسیدن به ۷۸ کیلو', 'pin': true},
            {'id': 'g', 'cat': 'habit', 'text': 'عصرها تمرین می‌کند'},
          ],
          'weeks': <dynamic>[],
        },
        'reports': {
          'weekly': [
            {'week': '2026-W50', 'adherence': 80, 'summary_fa': 'هفته‌ی خوبی بود، پا یک جلسه کم داشت.', 'wins_fa': ['رکورد اسکات']},
          ],
          'body': [
            {'at': '2026-12-01T10:00:00Z', 'progress_pct': 40, 'body_fat_pct': 18, 'muscles': [{'group_fa': 'سینه', 'level': 'weak'}]},
          ],
        },
        'tests': {
          'kinds': [
            {'key': 'plank', 'name': 'پلانک', 'unit': 'ثانیه'},
          ],
          'list': <dynamic>[],
        },
        'challenges': {
          'kinds': {
            'water': {'label': 'آب', 'unit': 'لیتر'},
          },
          'list': [
            {
              'id': 'c', 'title': 'آب ۳۰ روزه', 'elapsed': 3, 'days': 30, 'joined': true,
              'standings': [
                {'label': 'سارا', 'me': true, 'done': 3, 'streak': 3},
                {'label': 'رضا', 'me': false, 'done': 2, 'streak': 1},
              ],
            },
          ],
        },
        'push': {
          'devices': 1,
          'reminders': {'on': true, 'checkin': '08:00', 'supplements': '09:00 کراتین ۵ گرم، منیزیم'},
        },
        'api/admin/people': {
          'people': [
            {'name': 'reza', 'label': 'رضا', 'status': 'pending'},
            {'name': 'sara', 'label': 'سارا', 'status': 'active'},
          ],
        },
      });
    CoachApi.instance.fake = (method, path, body) async {
      final call = Uri.parse(path).path.replaceFirst('api/coach/', '');
      if (call == 'status') return (200, jsonDecode(jsonEncode(status)));
      final list = const {'threads', 'stalls', 'gyms', 'board'}.contains(call);
      return (200, jsonDecode(jsonEncode(answers[call] ?? (list ? <dynamic>[] : <String, dynamic>{}))));
    };
    coach
      ..loaded = false
      ..loadedAt = null
      ..loadedDay = ''
      ..onboarded = true
      ..error = null
      ..checkin = null
      ..draft = null
      ..threadId = null
      ..chat = []
      ..plans = {}
      ..meals = {}
      ..habits = {}
      ..usage = {}
      ..settings = {}
      ..readiness = {}
      ..lastMemory = [];
    // Weeks of training, water and food, so that no page is empty.
    for (var d = 40; d > 0; d -= d % 3 == 0 ? 2 : 3) {
      final at = DateTime.now().subtract(Duration(days: d));
      final kg = 60.0 + (40 - d) * 0.5;
      fit.sessions.add(LoggedSession(at, 3300, [
        LoggedExercise('EIeI8Vf', 'Barbell Bench Press', 'chest',
            [LoggedSet(10, kg), LoggedSet(8, kg + 5), LoggedSet(8, kg + 5)]),
        LoggedExercise(fit.matchExerciseByName('Barbell Back Squat')?.id ?? 'EIeI8Vf', 'Barbell Back Squat', 'quads',
            [LoggedSet(8, kg + 25), LoggedSet(8, kg + 25), LoggedSet(8, kg + 25)]),
      ]));
    }
    fit.addWaterOn(todayDate(), 1250);
    fit.addSupplement('کراتین', dose: '۵ گرم');
    coach.meals = _meals;
    fit.mirrorCoachMenu(coachMealPlans(_meals['week'] as Map<String, dynamic>));
    fit.logEntriesOn(todayDate(), fit.planOn(todayDate())!.items.take(2).toList(), Meal.breakfast);
  });

  void noMedals() => fit
    ..refreshAwards(silent: true)
    ..pendingAwards.clear();

  tearDown(() {
    DesktopScope.forceWide = false;
    CoachApi.instance.fake = null;
    ServerLink.instance.available = false;
    fit.resetAllData();
    fit.resetRoute('home');
  });

  Future<void> settle(WidgetTester tester, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await settle(tester, 6);
    final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
    await tester.runAsync(() async {
      final image = await box.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
    final error = tester.takeException();
    if (error != null) debugPrint('PAGE $name: ${'$error'.split('\n').take(3).join(' ')}');
  }

  void pictures(String name, Future<void> Function(WidgetTester tester) body,
      {Size size = const Size(390, 844), double text = 1, String theme = 'dark'}) {
    if (_only.isNotEmpty && !_only.any(name.contains)) return;
    size = Size(_width ?? size.width, _height ?? size.height);
    text = _text ?? text;
    theme = _theme ?? theme;
    testWidgets(name, (tester) async {
      tester.view
        ..devicePixelRatio = 2
        ..physicalSize = size * 2
        ..padding = FakeViewPadding(top: 44 * 2, bottom: size.height < 1000 ? 20 * 2 : 0)
        ..systemGestureInsets = const FakeViewPadding(left: 40, right: 40)
        ..viewPadding = FakeViewPadding(top: 44 * 2, bottom: size.height < 1000 ? 20 * 2 : 0);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      debugDisableShadows = false;
      fit.setThemePref(theme);
      noMedals();
      await tester.pumpWidget(const RepaintBoundary(key: ValueKey('shot'), child: GymManeApp()));
      await settle(tester);
      await body(tester);
      debugDisableShadows = true;
      if (fit.session != null) fit.discardSession();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 12));
      tester.takeException();
    });
  }

  Future<void> down(WidgetTester tester, String key, double by) async {
    await tester.drag(find.byKey(PageStorageKey<String>(key)), Offset(0, -by), warnIfMissed: false);
    await settle(tester);
  }

  /// Opens today's session with two sets of the first exercise done.
  Future<void> train(WidgetTester tester, {int done = 2}) async {
    fit.startRoutine(fit.nextUpToday!);
    await settle(tester);
    for (var i = 0; i < done; i++) {
      fit.toggleSet(0, i);
    }
    await settle(tester);
  }

  pictures('today', (tester) async {
    await shoot(tester, 'today');
    await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
    await settle(tester);
    await shoot(tester, 'today-hard');
  });
  pictures('today-light', (tester) async => shoot(tester, 'today-light'), theme: 'light');
  pictures('today-narrow', (tester) async => shoot(tester, 'today-narrow'), size: const Size(320, 1100), text: 1.6);
  pictures('today-states', (tester) async {
    await train(tester);
    fit.parkSession();
    fit.goHome();
    await settle(tester);
    await shoot(tester, 'today-resume');
    fit.discardSession();
    fit.setDayOff(todayDate(), 'sick');
    await settle(tester);
    await shoot(tester, 'today-off');
    fit.setDayOff(todayDate(), null);
    coach.error = 'اتصال به سرور برقرار نشد.';
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    coach.notifyListeners();
    await settle(tester);
    await shoot(tester, 'today-error');
  });
  pictures('training', (tester) async {
    fit.goTraining();
    await settle(tester);
    await shoot(tester, 'training');
    await tester.ensureVisible(find.text('جلو پا دستگاه'));
    await settle(tester);
    await tester.tap(find.text('جلو پا دستگاه'));
    await settle(tester);
    await shoot(tester, 'training-open');
    await down(tester, 'training', 3000);
    await shoot(tester, 'training-end');
  });
  pictures('training-tall', (tester) async {
    status['plans'] = {'week': _week(two: true)};
    unawaited(coach.load());
    await settle(tester);
    final r = fit.routineById(coachRoutineId(_wd, 'pm'))!;
    // Before two o'clock the morning is the one that is shown first.
    fit.trainingView = (day: todayDate(), routine: r.id, open: const {});
    fit.toggleChain(r.id, r.exerciseIds[2]);
    fit.pushRoute('training');
    await settle(tester);
    for (final name in ['جلو پا دستگاه', 'پرس پا']) {
      await tester.tap(find.text(name));
      await settle(tester);
    }
    await shoot(tester, 'training-tall');
  }, size: const Size(390, 2100));
  pictures('live', (tester) async {
    await train(tester);
    fit.skipRest();
    await settle(tester);
    await shoot(tester, 'live');
    await tester.tap(find.bySemanticsLabel(t.moreOptions).first);
    await settle(tester);
    await shoot(tester, 'live-more');
    await tester.binding.handlePopRoute();
    await settle(tester);
    fit.toggleSet(0, 2);
    await settle(tester);
    await shoot(tester, 'live-rest');
    fit.skipRest();
    fit.goToExercise(3);
    fit.toggleSet(3, 0);
    fit.skipRest();
    await settle(tester);
    await shoot(tester, 'live-drop');
    fit.toggleSessionLink(3);
    fit.toggleSet(3, 1);
    await settle(tester);
    await shoot(tester, 'live-superset');
    fit.goToExercise(1);
    fit.setEffortMode('rpe');
    await settle(tester);
    await shoot(tester, 'live-rpe');
  });
  pictures('live-light', (tester) async {
    await train(tester);
    fit.skipRest();
    await settle(tester);
    await shoot(tester, 'live-light');
  }, theme: 'light');
  pictures('live-narrow', (tester) async {
    await train(tester);
    fit.skipRest();
    await settle(tester);
    await shoot(tester, 'live-narrow');
  }, size: const Size(320, 1300), text: 1.6);
  pictures('live-list', (tester) async {
    fit.setSessionLayout('list');
    await train(tester);
    await shoot(tester, 'live-list');
  });
  pictures('live-done', (tester) async {
    await train(tester);
    fit.finishSession();
    await settle(tester, 20);
    await shoot(tester, 'live-done');
  });
  for (final id in [
    'week', 'menu', 'habits', 'report', 'body', 'health', 'notify', 'board', 'challenges', 'tests', 'exports',
    'memory', 'profile', 'settings', 'admin', 'intake', 'gyms', 'chat',
  ]) {
    pictures('coach-$id', (tester) async {
      fit.goSettings();
      fit.goCoachPage(id);
      await settle(tester);
      await shoot(tester, 'coach-$id');
    }, size: Size(390, id == 'chat' ? 844 : 1500));
  }
  for (final theme in ['dark', 'light']) {
    pictures('questions-$theme', (tester) async {
      status['onboarded'] = false;
      status['plans'] = <String, dynamic>{};
      coach.onboarded = false;
      unawaited(coach.load());
      await settle(tester);
      fit.goCoachPage('intake');
      await settle(tester);
      await shoot(tester, 'questions-$theme-1');
      await tester.tap(find.text('بعدی'));
      await settle(tester);
      await shoot(tester, 'questions-$theme-2');
      await tester.tap(find.text('بعدی'));
      await settle(tester);
      await shoot(tester, 'questions-$theme-error');
    }, size: const Size(390, 1300), theme: theme);
  }
  pictures('coach-talk', (tester) async {
    fit.goCoachPage('chat');
    await settle(tester);
    coach
      ..threadId = 'a'
      ..chat = [
        {'role': 'me', 'text': 'امروز نیم ساعت بیشتر وقت ندارم، زانوم هم کمی درد می‌کند.'},
        {'role': 'coach', 'text': 'پس اسکات را با پرس پا عوض می‌کنیم و دو حرکت را سوپرست می‌زنیم. وزنه‌ها همان است.'},
      ]
      ..clearError();
    await settle(tester);
    await shoot(tester, 'coach-talk');
  });
  pictures('checkin', (tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^چک‌این کوتاه: ')).first);
    await settle(tester);
    await shoot(tester, 'checkin');
  });
  pictures('food', (tester) async {
    fit.goFood();
    await settle(tester);
    await shoot(tester, 'food');
  });
  pictures('food-tall', (tester) async {
    fit.goFood();
    await settle(tester);
    await shoot(tester, 'food-tall');
  }, size: const Size(390, 2600));
  pictures('me', (tester) async {
    fit.goSettings();
    await settle(tester);
    await shoot(tester, 'me');
  });
  pictures('me-tall', (tester) async {
    fit.goSettings();
    await settle(tester);
    await shoot(tester, 'me-tall');
  }, size: const Size(390, 2300));
  for (final (name, go) in <(String, VoidCallback)>[
    ('old-progress', fit.goProgress),
    ('old-exercises', fit.goExercises),
    ('old-routines', fit.goRoutines),
    ('old-preferences', fit.goPreferences),
    ('old-prefs-training', () => fit.pushRoute('preferences/training')),
    ('old-prefs-look', () => fit.pushRoute('preferences/appearance')),
    ('old-tools', fit.goTools),
    ('old-measures', () => fit.pushRoute('measures')),
    ('old-history', fit.goHistory),
    ('old-recovery', fit.goRecovery),
    ('old-notes', () => fit.goNotes(all: true)),
    ('old-about', fit.goAbout),
    ('old-exercise', () => fit.openExercise('EIeI8Vf')),
  ]) {
    pictures(name, (tester) async {
      fit.goSettings();
      go();
      await settle(tester);
      await shoot(tester, name);
    }, size: const Size(390, 1500));
  }
  pictures('old-home', (tester) async {
    ServerLink.instance.available = false;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    ServerLink.instance.notifyListeners();
    fit.goHome();
    await settle(tester);
    await shoot(tester, 'old-home');
    fit.startRoutine(fit.nextUpToday!);
    await settle(tester);
    await shoot(tester, 'old-live');
  });
  pictures('light', (tester) async {
    for (final (name, go) in <(String, VoidCallback)>[
      ('training', fit.goTraining),
      ('food', fit.goFood),
      ('week', () => fit.goCoachPage('week')),
      ('chat', () => fit.goCoachPage('chat')),
      ('progress', fit.goProgress),
    ]) {
      go();
      await settle(tester);
      await shoot(tester, 'light-$name');
    }
    await train(tester);
    await shoot(tester, 'light-live-rest');
  }, theme: 'light');
  pictures('live-about', (tester) async {
    await train(tester);
    fit.skipRest();
    await settle(tester);
    await shoot(tester, 'live-about');
  }, size: const Size(390, 1400));
  pictures('wide', (tester) async {
    DesktopScope.forceWide = true;
    fit.goHome();
    await settle(tester);
    await shoot(tester, 'wide-today');
    await train(tester);
    fit.skipRest();
    await settle(tester);
    await shoot(tester, 'wide-live');
    DesktopScope.forceWide = false;
  }, size: const Size(1200, 800));
}
