import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/screens/coach/coach_chat.dart';
import 'package:gymmane/screens/coach/coach_habits.dart';
import 'package:gymmane/screens/coach/coach_intake.dart';
import 'package:gymmane/screens/coach/coach_more.dart';
import 'package:gymmane/screens/coach/coach_page.dart';
import 'package:gymmane/screens/coach/coach_screen.dart';
import 'package:gymmane/screens/coach/coach_today.dart';
import 'package:gymmane/services/coach_api.dart';
import 'package:gymmane/services/coach_food.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/state/coach_state.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/ui_kit.dart' show Pill;
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host([Widget screen = const CoachScreen()]) => MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(body: screen),
    );

String get _today => coachDay;

/// What the server answers, and what it was sent.
class _Server {
  final calls = <(String, Object?)>[];
  final answers = <String, Object?>{};
  final broken = <String>{};

  /// Holds back the health record.
  Completer<void>? gate;
  Completer<void>? gymGate;

  List<Object?> sent(String call) => [for (final c in calls) if (c.$1 == call) c.$2];

  Future<(int, Object?)> answer(String method, String path, Object? body) async {
    final call = '$method ${Uri.parse(path).path.replaceFirst('api/coach/', '')}';
    calls.add((call, body));
    if (call == 'GET health') await gate?.future;
    if (call == 'PUT gyms') await gymGate?.future;
    if (broken.contains(call)) return (500, {'error': 'x', 'message': 'نشد: $call'});
    if (call == 'POST checkin') return (200, body);
    if (call == 'GET habits' && !answers.containsKey(call)) return (200, coach.habits);
    if (call == 'GET threads') return (200, coach.threads);
    // A real answer is new JSON every time.
    return (200, jsonDecode(jsonEncode(answers[call] ?? (_lists.contains(call) ? <dynamic>[] : <String, dynamic>{}))));
  }

  static const _lists = {'GET threads', 'GET stalls', 'GET board', 'GET gyms'};
}


final _week = <String, dynamic>{
  'summary_fa': 'هفته‌ی حجم با تمرکز بر پا',
  'focus_fa': 'اسکات',
  'deload': false,
  'days': [
    for (final slot in ['am', 'pm'])
      {
        'weekday': DateTime.now().weekday,
        'slot': slot,
        'title': slot == 'am' ? 'پا و اصلاحی' : 'هوازی',
        'type': slot == 'am' ? 'strength' : 'cardio',
        'duration_min': 70,
        'routine_name': 'Legs A',
        'warmup_fa': '۱۰ دقیقه دوچرخه',
        'exercises': [
          {
            'name': 'Barbell Back Squat',
            'name_fa': 'اسکات هالتر',
            'category': 'strength',
            'muscle': 'quads',
            'sets': [
              {'reps': 8, 'reps_max': 10, 'weight_kg': 102.5, 'rpe': 8, 'sec': 0, 'kind': 'normal'},
            ],
            'rest_sec': 150,
            'tempo': '3-1-1',
            'cue_fa': 'زانو هم‌راستای پنجه',
            'how_fa': '',
            'mistakes_fa': '',
            'alt': 'Leg Press',
          },
          {
            'name': 'Wall Slide',
            'name_fa': 'سُر خوردن روی دیوار',
            'category': 'corrective',
            'muscle': 'shoulders',
            'sets': [
              {'reps': 12, 'reps_max': 0, 'weight_kg': 0, 'rpe': 0, 'sec': 0, 'kind': 'normal'},
            ],
            'rest_sec': 30,
            'tempo': '',
            'cue_fa': '',
            'how_fa': 'پشت به دیوار، آرنج‌ها ۹۰ درجه',
            'mistakes_fa': 'قوس دادن کمر',
            'alt': '',
          },
        ],
        'cardio': [
          {'name': 'Treadmill Run', 'name_fa': 'دویدن', 'kind': 'machine', 'minutes': 25, 'km': 0, 'intensity_fa': 'زون ۲', 'hr_zone': 2, 'intervals_fa': ''},
        ],
        'cooldown_fa': 'کشش',
        'notes_fa': '',
      },
  ],
  'nutrition': {'kcal': 2600, 'protein_g': 170, 'carbs_g': 280, 'fat_g': 80, 'water_l': 3.5, 'notes_fa': ''},
  'red_flag': '',
  'review': {'approved': false, 'fixed': true, 'score': 7, 'issues_fa': ['حجم سینه زیاد بود'], 'must_fix': [], 'summary_fa': ''},
};

final _meals = <String, dynamic>{
  'week': {
    'targets': {'kcal': 2600, 'protein_g': 170, 'carbs_g': 280, 'fat_g': 80, 'water_l': 3.5, 'notes_fa': ''},
    'days': [
      {
        'weekday': DateTime.now().weekday,
        'meals': [
          {
            'slot': 'lunch',
            'time': '13:30',
            'title_fa': 'جوجه با برنج',
            'items': [
              {'name_fa': 'جوجه کباب', 'grams': 200, 'kcal': 330, 'protein': 54, 'carbs': 4, 'fat': 10},
              {'name_fa': 'برنج کته', 'grams': 250, 'kcal': 325, 'protein': 7, 'carbs': 70, 'fat': 1},
            ],
            'recipe_fa': '',
          },
        ],
        'kcal': 2600,
        'protein': 170,
        'carbs': 280,
        'fat': 80,
      },
    ],
    'shopping': [
      {'item_fa': 'سینه مرغ', 'amount_fa': '۱٫۵ کیلو'},
    ],
    'notes_fa': '',
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;

  tearDown(() {
    CoachApi.instance.fake = null;
    fit.resetAllData();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    Store.instance.setNote('coach_targets', '');
    Store.instance.setNote('coach_adjust', '');
    fit.resetAllData();
    setAppLanguage('fa');
    server = _Server();
    CoachApi.instance.fake = server.answer;
    coachTab = 0;
    coachPages.clear();
    forgetIntakeDraft();
    forgetTypedMessages();
    forgetTypedHealth();
    fit.route = 'coach';
    ServerLink.instance.available = true;
    coach
      ..loaded = true
      ..onboarded = true
      ..error = null
      ..admin = false
      ..person = 'سارا'
      ..checkin = null
      ..draft = null
      ..threadId = null
      ..chat = []
      ..gyms = []
      ..memory = {}
      ..health = {}
      ..reports = {}
      ..board = []
      ..menuOutdated = false
      ..plans = {'week': _week}
      ..meals = _meals
      ..stalled = [
        {'name': 'Barbell Bench Press', 'best': 105.0, 'bestOn': '2026-11-20', 'recent': 103.0, 'weeks': 4},
      ]
      ..readiness = {'score': 58, 'level': 'normal', 'why': ['خواب کم']}
      ..settings = {
        'provider': 'jarvis',
        'models': {'plan': 'GPT_3_1_ASTRA', 'review': 'GEMINI_4_NEON'},
        'providers': {
          'jarvis': {'hasKey': true, 'models': ['GPT_3_1_ASTRA', 'GEMINI_4_NEON'], 'currency': 'IRT'},
        },
        'labels': {'GPT_3_1_ASTRA': 'GPT 6.3 Astra'},
      }
      ..usage = {'currency': 'IRT', 'toman': 12000, 'budgetToman': 500000}
      ..habits = {
        'quit': {
          'active': true,
          'method': 'schedule',
          'perDay': 15,
          'plan': {
            'summary_fa': 'برنامه',
            'steps': [
              {'from_day': 1, 'to_day': 7, 'max_per_day': 10, 'interval_min': 90, 'rule_fa': 'فقط بعد از غذا'},
            ],
          },
        },
        'stats': {'freeHours': 30, 'avoided': 22, 'saved': 110000},
        'today': {'day': 3, 'max': 10, 'interval': 90, 'smoked': 2},
        'days': <String, dynamic>{},
      };
  });

  /// Lets delayed saves and quick message closings run out.
  Future<void> calm(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  Future<void> show(WidgetTester tester, int tab) async {
    // A phone's width and a tall page, so every part of the tab is built and checked for overflow.
    tester.view.physicalSize = const Size(390 * 3, 3200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    coachTab = tab;
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> page(WidgetTester tester, String id) async {
    tester.view.physicalSize = const Size(390 * 3, 3200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    fit.route = 'coach/$id';
    await tester.pumpWidget(_host(CoachPage(key: UniqueKey(), id: id)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('new people see the questionnaire first', (tester) async {
    coach.onboarded = false;
    // The basics are only real once the app's own welcome was filled in.
    fit.onboarded = true;
    await show(tester, 0);
    expect(find.text('بیا آشنا شویم 👋'), findsOneWidget);
    expect(find.textContaining('مرحله‌ی ۱ از ۱۰'), findsOneWidget);
    await tester.tap(find.text('بعدی'));
    await tester.pump();
    expect(find.textContaining('مرحله‌ی ۲ از ۱۰'), findsOneWidget, reason: 'basics come pre-filled from the profile');
    await tester.tap(find.text('بعدی'));
    await tester.pump();
    expect(find.text('لطفاً سؤال‌های ضروری این مرحله را جواب دهید.'), findsOneWidget);
  });

  testWidgets('today: readiness, morning and evening sessions, quick-time mode', (tester) async {
    await show(tester, 0);
    expect(find.text('۵۸'), findsOneWidget);
    expect(find.text('جلسه‌ی صبح'), findsOneWidget);
    expect(find.text('جلسه‌ی عصر'), findsOneWidget);
    expect(find.text('اسکات هالتر'), findsOneWidget);
    expect(find.text('۳۰ دقیقه'), findsOneWidget);
  });

  testWidgets('week: summary, review, plateau and days', (tester) async {
    await show(tester, 1);
    expect(find.text('هفته‌ی حجم با تمرکز بر پا'), findsOneWidget);
    expect(find.text('بازبین ایراد گرفت و برنامه اصلاح شد'), findsOneWidget);
    expect(find.text('پیشرفت متوقف شده'), findsOneWidget);
  });

  testWidgets('nutrition: text and photo logging, meals of the day', (tester) async {
    await show(tester, 2);
    expect(find.text('ثبت با متن'), findsOneWidget);
    expect(find.text('ثبت با عکس'), findsOneWidget);
    expect(find.textContaining('جوجه کباب'), findsOneWidget);
  });

  testWidgets('habits: water in glasses and liters, smoking plan', (tester) async {
    await show(tester, 3);
    expect(find.text('آب امروز'), findsOneWidget);
    expect(find.textContaining('لیوان'), findsWidgets);
    expect(find.text('هوس دارم'), findsOneWidget);
    expect(find.text('مشاوره‌ی ترک سیگار'), findsOneWidget);
    expect(find.text('۲۲'), findsOneWidget);
  });

  testWidgets('consultations list', (tester) async {
    coach
      ..threadId = null
      ..chat = []
      ..threads = [
        {'id': 'a', 'title': 'درد زانو', 'count': 4, 'updated': '2026-12-18T10:00:00Z', 'last': 'بهتره'},
      ];
    await show(tester, 4);
    expect(find.text('مشاوره‌ی شخصی'), findsOneWidget);
    expect(find.text('درد زانو'), findsOneWidget);
  });

  testWidgets('more: admin sees people management', (tester) async {
    coach.admin = true;
    await show(tester, 5);
    expect(find.text('مدیریت افراد'), findsOneWidget);
    expect(find.text('چالش‌ها'), findsOneWidget);
    expect(find.text('تست‌های دوره‌ای'), findsOneWidget);
    coach.admin = false;
  });

  testWidgets("the app's placeholder values are not shown as answers", (tester) async {
    coach.onboarded = false;
    await show(tester, 0);
    await tester.tap(find.text('بعدی'));
    await tester.pump();
    expect(find.textContaining('مرحله‌ی ۱ از ۱۰'), findsOneWidget);
    expect(find.text('لطفاً سؤال‌های ضروری این مرحله را جواب دهید.'), findsOneWidget);
  });

  // ---------- the pages ----------

  const ids = [
    'chat', 'week', 'menu', 'habits', 'report', 'body', 'health', 'notify', 'board', //
    'challenges', 'tests', 'exports', 'memory', 'profile', 'settings', 'admin', 'intake', 'gyms',
  ];

  for (final id in ids) {
    testWidgets('page $id opens on a phone', (tester) async {
      coach
        ..gyms = [
          {'id': 'g1', 'name': 'باشگاه انقلاب', 'kind': 'gym', 'missing': ['هاک'], 'extra': <String>[], 'notes': ''},
        ]
        ..onboarded = id != 'intake';
      server.answers.addAll({
        'GET memory': {
          'profile': {'سن': '30', 'هدف‌ها': 'قدرت، کاهش چربی', 'هدف‌های اصلی': 'حجم'},
          'facts': [
            {'id': 'f', 'cat': 'goal', 'text': 'رسیدن به ۷۸ کیلو', 'pin': true},
          ],
          'weeks': <dynamic>[],
        },
        'GET health': {
          'history': 'مینیسک',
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
        'GET reports': {
          'weekly': [
            {'week': '2026-W50', 'adherence': 80, 'summary_fa': 'خوب', 'wins_fa': ['رکورد']},
          ],
          'body': [
            for (var i = 0; i < 2; i++)
              {
                'at': '2026-12-0${i + 1}T10:00:00Z',
                'progress_pct': 40,
                'body_fat_pct': 18,
                'muscles': [
                  {'group_fa': 'سینه', 'level': 'weak'},
                ],
              },
          ],
        },
        'GET board': [
          {'name': 'سارا', 'adherence': 90, 'sessions7': 4, 'prs30': 2, 'bodyFat': 18, 'weightChange30': -1.5},
          {'name': 'رضا', 'adherence': 70, 'sessions7': 3, 'prs30': 1, 'bodyFat': 22, 'weightChange30': 2},
        ],
        'GET tests': {
          'kinds': [
            {'key': 'plank', 'name': 'پلانک', 'unit': 'ثانیه'},
          ],
          'list': <dynamic>[],
        },
        'GET challenges': {
          'kinds': {
            'water': {'label': 'آب', 'unit': 'لیتر'},
          },
          'list': [
            {
              'id': 'c',
              'title': 'آب ۳۰ روزه',
              'elapsed': 3,
              'days': 30,
              'joined': true,
              'standings': [
                {'label': 'سارا', 'me': true, 'done': 3, 'streak': 3},
              ],
            },
          ],
        },
        'GET push': {
          'devices': 1,
          'reminders': {'on': true, 'checkin': '08:00', 'supplements': '09:00 کراتین ۵ گرم، منیزیم'},
        },
        'GET api/admin/people': {
          'people': [
            {'name': 'reza', 'label': 'رضا', 'status': 'pending'},
          ],
        },
      });
      await page(tester, id);
      expect(tester.takeException(), isNull);
      expect(find.text(coachPageTitle(id)), findsWidgets);
      expect(find.text('تلاش دوباره'), findsNothing);
      expect(coach.error, isNull);
      expect(find.textContaining('چربی بدن', skipOffstage: false), id == 'body' || id == 'board' ? anything : findsNothing);
      await tester.tap(find.byTooltip('برگشت'));
      expect(fit.route, 'home');
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a page that was not loaded can be loaded again', (tester) async {
    coach.loaded = false;
    server.broken.add('GET status');
    await page(tester, 'week');
    expect(coach.error, isNotNull);
    server.broken.clear();
    server.answers['GET status'] = {'onboarded': true, 'plans': {'week': _week}};
    await tester.tap(find.text('تلاش دوباره'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('هفته‌ی حجم با تمرکز بر پا'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('pages open over the old coach screen and close one by one', (tester) async {
    await show(tester, 5);
    await tester.tap(find.text('گزارش‌ها'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('گزارش ماهانه و پرونده‌ی سلامت'));
    await tester.pump();
    expect(find.text('پرونده‌ی سلامت برای پزشک'), findsOneWidget);
    await tester.tap(find.byTooltip('برگشت'));
    await tester.pump();
    expect(find.text('گزارش این هفته را بنویس'), findsOneWidget);
    await tester.tap(find.byTooltip('برگشت'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('حافظه‌ی مربی'), findsOneWidget);
    await calm(tester);
  });

  test('no text sends anybody to «بیشتر» or to a tab', () {
    for (final f in Directory('lib/screens/coach').listSync().whereType<File>()) {
      final text = f.readAsStringSync();
      expect(text, isNot(contains('«بیشتر')), reason: f.path);
      expect(text, isNot(contains('بیشتر ←')), reason: f.path);
      expect(text, isNot(contains('از تب')), reason: f.path);
    }
  });

  // ---------- check-in ----------

  group('check-in', () {
    final saved = {
      'date': _today,
      'weight': 81.4,
      'sleepH': 5.5,
      'energy': 3,
      'stress': 8,
      'pain': [
        {'area': 'زانو چپ', 'level': 6, 'note': 'موقع اسکات'},
        {'area': 'ساق', 'level': 3},
      ],
      'note': 'خسته‌ام',
      'shots': ['old.jpg'],
    };

    testWidgets('one that arrives after the first build is shown as done', (tester) async {
      coach.loaded = false;
      server.answers['GET status'] = {'onboarded': true, 'checkin': saved};
      await tester.pumpWidget(_host());
      expect(find.text('ثبت و تنظیم برنامه‌ی امروز'), findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('چک‌این امروز ثبت شد'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      await calm(tester);
    });

    testWidgets('saving it again keeps the values, the pain and the photos', (tester) async {
      coach.checkin = saved;
      await show(tester, 0);
      await tester.tap(find.textContaining('چک‌این امروز ثبت شد'));
      await tester.pump();
      expect(find.text('زانو چپ ۶'), findsOneWidget);
      expect(find.text('ساق ۳'), findsOneWidget);
      await tester.tap(find.text('ثبت و تنظیم برنامه‌ی امروز'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final body = server.sent('POST checkin').single as Map;
      expect(body['pain'], [
        {'area': 'knee_l', 'level': 6, 'note': 'موقع اسکات'},
        {'area': 'ساق', 'level': 3},
      ]);
      expect(body, containsPair('weight', 81.4));
      expect(body, containsPair('sleepH', 5.5));
      expect(body, containsPair('stress', 8));
      expect(body, containsPair('note', 'خسته‌ام'));
      expect(body, containsPair('shots', ['old.jpg']));
      expect(server.sent('POST plan/today'), hasLength(1));
      await calm(tester);
    });

    testWidgets('the short one saves only what was touched, and the session is adjusted after it closed', (tester) async {
      var later = 0, done = 0;
      await tester.pumpWidget(_host(Directionality(
        textDirection: TextDirection.rtl,
        child: ListenableBuilder(
          listenable: coach,
          builder: (_, _) => SingleChildScrollView(
              child: CheckinCard.now(short: true, onLater: () => later++, onDone: () => done++)),
        ),
      )));
      expect(find.text('—'), findsNWidgets(2));
      await tester.tap(find.text('بعداً'));
      expect(later, 1);
      await tester.tap(find.text('بله'));
      await tester.pump();
      await tester.tap(find.text('ثبت'));
      await tester.pump();
      expect(find.text('جای درد را هم انتخاب کن.'), findsOneWidget);
      await tester.tap(find.text('شانه راست'));
      await tester.pump();
      await tester.tap(find.text('ثبت'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(server.sent('POST checkin').single, {
        'date': _today,
        'pain': [
          {'area': 'shoulder_r', 'level': 3},
        ],
      });
      expect(done, 1);
      expect(server.sent('POST plan/today'), hasLength(1));
      expect(find.textContaining('چک‌این امروز ثبت شد'), findsOneWidget);
      await calm(tester);
    });

    testWidgets('Persian digits count, and a wrong number is not dropped silently', (tester) async {
      await show(tester, 0);
      await tester.enterText(find.widgetWithText(TextField, 'وزن صبح (کیلو)'), '۸۲٫۵');
      await tester.enterText(find.widgetWithText(TextField, 'ضربان استراحت'), 'شصت');
      await tester.tap(find.text('ثبت و تنظیم برنامه‌ی امروز'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('عدد «ضربان استراحت» درست نیست.'), findsOneWidget);
      expect(server.sent('POST checkin'), isEmpty);
      await tester.enterText(find.widgetWithText(TextField, 'ضربان استراحت'), '۶۰');
      await tester.enterText(find.widgetWithText(TextField, 'قدم دیروز'), '۱۲٬۳۰۰');
      await tester.tap(find.text('ثبت و تنظیم برنامه‌ی امروز'));
      await tester.pump(const Duration(milliseconds: 100));
      final body = server.sent('POST checkin').single as Map;
      expect((body['weight'], body['rhr'], body['steps']), (82.5, 60, 12300));
      expect(fit.latestBodyweightKg, 82.5);
      await tester.pump(const Duration(milliseconds: 100));
      await calm(tester);
    });

    testWidgets('opens in a sheet from the habits', (tester) async {
      await page(tester, 'habits');
      await tester.tap(find.textContaining('برای چک‌این بزن'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ثبت و تنظیم برنامه‌ی امروز'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckinCard), findsNothing);
      expect(server.sent('POST checkin'), hasLength(1));
      await calm(tester);
    });
  });

  // ---------- questionnaire ----------

  testWidgets('the questionnaire keeps its answers when the page is left', (tester) async {
    coach.onboarded = false;
    fit.onboarded = true;
    await page(tester, 'intake');
    await tester.enterText(find.widgetWithText(TextField, 'دور کمر (سانتی‌متر) (اختیاری)'), '۸۸');
    await tester.tap(find.text('زن'));
    await tester.tap(find.text('بعدی'));
    await tester.pump();
    await tester.tap(find.byTooltip('برگشت'));
    await page(tester, 'intake');
    expect(find.textContaining('مرحله‌ی ۲ از ۱۰'), findsOneWidget);
    await tester.tap(find.text('قبلی'));
    await tester.pump();
    expect(find.text('۸۸'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'زن')).selected, isTrue);
    await calm(tester);
  });

  testWidgets('the questionnaire takes the places the app knows and ends in the first plan', (tester) async {
    final gym = {'id': 'g1', 'name': 'باشگاه انقلاب', 'kind': 'gym', 'missing': ['هاک'], 'extra': <String>[], 'notes': ''};
    coach
      ..onboarded = false
      ..gyms = [gym]
      ..plans = {};
    fit.onboarded = true;
    server.answers.addAll({
      'GET gyms': [gym],
      'PUT gyms': [gym],
      'GET status': {'onboarded': true, 'gyms': [gym], 'settings': coach.settings, 'plans': <String, dynamic>{}},
      'POST plan/week': {'plan': _week},
      'POST meals/week': {'meals': _meals['week']},
      'GET health': {'history': 'مینیسک', 'medication': 'متفورمین', 'allergies': 'بادام'},
    });
    await page(tester, 'intake');
    Future<void> next() async {
      await tester.tap(find.text('بعدی'));
      await tester.pump(const Duration(milliseconds: 50));
    }

    await next();
    await tester.enterText(find.byType(TextField).first, 'قدرت');
    for (final option in ['قدرت', 'حفظ وزن']) {
      await tester.tap(find.widgetWithText(ChoiceChip, option));
    }
    await next();
    for (var i = 0; i < 7; i++) {
      // The first option of every question that has some.
      for (final w in find.byType(Wrap).evaluate().toList()) {
        final chip = find.descendant(of: find.byWidget(w.widget), matching: find.byType(ChoiceChip)).first;
        await tester.tap(chip);
      }
      final ill = find.widgetWithText(TextField, 'بیماری‌ها (اختیاری)');
      if (ill.evaluate().isNotEmpty) await tester.enterText(ill, 'آسم');
      await tester.pump();
      expect(find.textContaining('روزه‌داری'), findsNothing);
      await next();
    }
    expect(find.textContaining('مرحله‌ی ۱۰ از ۱۰'), findsOneWidget);
    expect(find.text('باشگاه انقلاب'), findsOneWidget);
    expect(find.text('هاک'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse, reason: 'sharing is off by default');
    await tester.tap(find.text('تمام؛ اولین برنامه را بساز'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final body = server.sent('POST intake').single as Map;
    expect(body['sharePartner'], false);
    expect(body.containsKey('gyms'), isFalse, reason: 'known places are saved by id, not matched by name');
    expect(body['health'], {'history': 'مینیسک · آسم'}, reason: 'what the health page holds stays');
    expect(server.sent('POST plan/week'), hasLength(1));
    expect(server.sent('POST meals/week'), hasLength(1));
    expect(fit.logRpe, isTrue);
    expect(find.text('دیدن برنامه‌ی هفته'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('editing the profile sends only what changed and keeps the rest', (tester) async {
    server.answers['GET memory'] = {
      'profile': {
        'رژیم': 'روزه‌داری متناوب',
        'هدف‌ها': 'قدرت، کاهش چربی',
        'هدف اصلی': 'قدرت',
        'سبک مربی': 'دقیق و سخت‌گیر',
        'حساسیت‌ها': 'بادام',
        'هدف‌های اصلی': 'اصلاح قوز',
      },
      'facts': <dynamic>[],
      'weeks': <dynamic>[],
    };
    server.answers['PUT memory'] = server.answers['GET memory'];
    server.answers['GET health'] = {'allergies': 'بادام، گرده'};
    await page(tester, 'profile');
    await tester.tap(find.text('هدف‌ها'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'کاهش چربی')).selected, isTrue);
    await tester.tap(find.widgetWithText(ChoiceChip, 'استقامت و هوازی'));
    await tester.tap(find.text('سلامت و آسیب'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'حساسیت غذایی یا دارویی (اختیاری)'), 'شیر');
    await tester.tap(find.text('جواب‌های دیگر'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('ذخیره'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(server.sent('PUT memory').single, {
      'profile': {'هدف‌ها': 'قدرت، کاهش چربی، استقامت و هوازی', 'حساسیت‌ها': 'شیر', 'هدف‌های اصلی': ''},
    });
    expect(server.sent('PUT health').single, {'allergies': 'بادام، گرده · شیر'});
    expect(find.textContaining('ذخیره شد'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('an allergy that did not reach the health record is sent with the next save', (tester) async {
    server.answers['GET memory'] = {
      'profile': {'حساسیت‌ها': 'بادام'},
      'facts': <dynamic>[],
      'weeks': <dynamic>[],
    };
    server.answers['PUT memory'] = server.answers['GET memory'];
    server.answers['GET health'] = {'allergies': 'بادام'};
    server.broken.add('GET health');
    await page(tester, 'profile');
    await tester.tap(find.text('سلامت و آسیب'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'حساسیت غذایی یا دارویی (اختیاری)'), 'شیر');
    Future<void> save() async {
      await tester.tap(find.text('ذخیره'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await save();
    expect(find.textContaining('ذخیره شد'), findsNothing);
    server.broken.clear();
    await save();
    expect(server.sent('PUT health').single, {'allergies': 'شیر'});
    expect(server.sent('PUT memory'), hasLength(1));
    expect(find.textContaining('ذخیره شد'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('a gym the coach adds while the list is open survives saving it', (tester) async {
    Map<String, dynamic> gym(String id, String name) =>
        {'id': id, 'name': name, 'kind': 'gym', 'missing': <String>[], 'extra': <String>[], 'notes': ''};
    coach.gyms = [gym('g1', 'یک')];
    await page(tester, 'gyms');
    coach.gyms = [gym('g1', 'یک'), gym('g2', 'دو')];
    server.answers['GET gyms'] = coach.gyms;
    server.answers['PUT gyms'] = coach.gyms;
    await tester.tap(find.text('ذخیره'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect([for (final g in server.sent('PUT gyms').single as List) (g as Map)['id']], ['g1', 'g2']);
    expect(find.text('دو'), findsOneWidget, reason: 'the page shows it now');
    await calm(tester);
  });

  testWidgets('a change made while the gyms are being saved stays', (tester) async {
    coach.gyms = [
      {'id': 'g1', 'name': 'یک', 'kind': 'gym', 'missing': <String>[], 'extra': <String>[], 'notes': ''},
    ];
    server.answers['GET gyms'] = coach.gyms;
    server.answers['PUT gyms'] = coach.gyms;
    await page(tester, 'gyms');
    server.gymGate = Completer<void>();
    await tester.tap(find.text('ذخیره'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.widgetWithText(Pill, 'خانه'));
    await tester.pump();
    server.gymGate!.complete();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('وسایل موجود (به‌جز وزن بدن):'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('a profile that could not be read cannot be saved', (tester) async {
    server.broken.add('GET memory');
    await page(tester, 'profile');
    expect(find.text('ذخیره'), findsNothing);
    expect(find.text('تلاش دوباره'), findsOneWidget);
    await calm(tester);
  });

  // ---------- food, water, habits ----------

  testWidgets('a meal of the menu is eaten with one tap and can be taken back', (tester) async {
    await page(tester, 'menu');
    await tester.tap(find.text('خوردم'));
    await tester.pumpAndSettle();
    final eaten = fit.entriesOn(todayDate());
    expect([for (final e in eaten) (e.name, e.total.kcal, e.meal.id)],
        [('جوجه کباب', 330, 'lunch'), ('برنج کته', 325, 'lunch')]);
    expect(find.text('✓ ثبت شد'), findsOneWidget);
    await tester.tap(find.text('برگردان'));
    await tester.pumpAndSettle();
    expect(fit.entriesOn(todayDate()), isEmpty);
    expect(find.text('خوردم'), findsOneWidget);
    await calm(tester);
  });

  test('food from a photo or a text is logged with the numbers that were confirmed', () async {
    // The app's food library knows this one with other values.
    await logCoachFood({
      'items': [
        {'name': 'Banana', 'grams': 120, 'kcal': 118, 'protein': 1.5, 'carbs': 29, 'fat': 0.5},
      ],
    });
    final e = fit.entriesOn(todayDate()).single;
    expect((e.name, e.totalGrams, e.total.kcal, e.total.protein), ('Banana', 120, 118, 1.5));
  });

  testWidgets('a meal is logged once in the old coach screen too', (tester) async {
    await show(tester, 2);
    await tester.tap(find.text('خوردم'));
    await tester.pumpAndSettle();
    expect(find.text('✓ ثبت شد'), findsOneWidget);
    expect(fit.entriesOn(todayDate()), hasLength(2));
    await calm(tester);
  });

  testWidgets('the health record is not shown empty while it is still on its way', (tester) async {
    server.gate = Completer<void>();
    server.answers['GET health'] = {'history': 'مینیسک', 'medication': '', 'allergies': 'بادام'};
    await page(tester, 'health');
    await page(tester, 'health');
    expect(find.text('ذخیره'), findsNothing);
    server.gate!.complete();
    server.gate = null;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('بادام'), findsOneWidget);
    expect(find.text('ذخیره'), findsOneWidget);
    await calm(tester);
  });

  testWidgets('a new menu asks before it replaces an own meal plan', (tester) async {
    final own = fit.createMealPlan(name: 'Own');
    fit.mealWeek[todayDate().weekday] = own.id;
    server.answers['POST meals/week'] = {'meals': _meals['week']};
    await page(tester, 'menu');
    await tester.tap(find.text('منوی جدید'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بفرست'));
    await tester.pumpAndSettle();
    expect(server.sent('POST meals/week'), isEmpty);
    await tester.tap(find.text('برنامه‌ی خودم'));
    await tester.pumpAndSettle();
    expect(server.sent('POST meals/week'), hasLength(1));
    expect(fit.mealWeek[todayDate().weekday], own.id);
    await calm(tester);
  });

  testWidgets('water goes to today and shows the goal of the app', (tester) async {
    fit.setNutritionDay(shiftDays(todayDate(), -1));
    fit.setNutritionGoals(fit.activeGoals.copyWith(waterMl: 2000, glassMl: 250));
    await page(tester, 'habits');
    expect(find.text('هدف ۲ لیتر'), findsOneWidget);
    await tester.tap(find.text('+ ۰٫۵ لیتر'));
    await tester.pumpAndSettle();
    expect(fit.waterOn(todayDate()), 500);
    await tester.tap(find.text('برگردان'));
    await tester.pumpAndSettle();
    expect(fit.waterOn(todayDate()), 0);
    await calm(tester);
  });

  testWidgets('the cigarette row counts, and asks when the plan does not allow it', (tester) async {
    coach.habits = {
      'days': {
        _today: {'cig': 10},
      },
      'today': {'max': 10, 'smoked': 10},
    };
    await tester.pumpWidget(_host(Center(child: SizedBox(width: 340, child: CigaretteRow()))));
    expect(find.text('سیگار: ۱۰ از ۱۰'), findsOneWidget);
    await tester.tap(find.text('کشیدم'));
    await tester.pumpAndSettle();
    expect(server.sent('POST habits/log'), isEmpty);
    await tester.tap(find.text('کشیدم، ثبت کن'));
    await tester.pumpAndSettle();
    expect(server.sent('POST habits/log').single, {'cig': 1, 'date': _today});
    await calm(tester);
  });

  testWidgets('the limit counts the cigarettes of the day of the app', (tester) async {
    // Past midnight the server counts from zero, but the day of the app is not over.
    coach.habits = {
      'days': {
        _today: {'cig': 10},
      },
      'today': {'max': 10, 'smoked': 0},
    };
    await tester.pumpWidget(_host(Center(child: SizedBox(width: 340, child: CigaretteRow()))));
    await tester.tap(find.text('کشیدم'));
    await tester.pumpAndSettle();
    expect(find.text('مطمئنی؟'), findsOneWidget);
    expect(server.sent('POST habits/log'), isEmpty);
    await calm(tester);
  });

  testWidgets('what the check-in does not say is not shown as zero', (tester) async {
    coach.checkin = {'date': _today, 'energy': 5};
    await page(tester, 'habits');
    expect(find.text('انرژی ۵/۱۰'), findsOneWidget);
    expect(find.textContaining('استرس ۰'), findsNothing);
    await calm(tester);
  });

  testWidgets('a text prepared while a conversation is open lands in its field', (tester) async {
    coach.chat = [
      {'role': 'coach', 'text': 'سلام'},
    ];
    await page(tester, 'chat');
    await tester.enterText(find.byType(TextField), 'نوشته');
    coach.ask('سؤال تازه');
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'نوشته\nسؤال تازه');
    await calm(tester);
  });

  test('numbers in the quit form and supplements in the old text', () {
    expect(numberIn('۵۰٬۰۰۰ تومان'), 50000);
    expect(numberIn('حدود ۱۵ تا'), 15);
    expect(numberIn('50000'), 50000);
    expect(numberIn('زیاد'), isNull);
    expect(supplementsIn('09:00 کراتین ۵ گرم، ۲۲:۳۰ منیزیم\nویتامین D، '), [
      (name: 'کراتین', dose: '۵ گرم', at: 540),
      (name: 'منیزیم', dose: '', at: 1350),
      (name: 'ویتامین D', dose: '', at: null),
    ]);
  });

  testWidgets('old supplement text moves to the app once', (tester) async {
    server.answers['GET push'] = {
      'reminders': {'on': true, 'supplements': '09:00 کراتین ۵ گرم، 22:00 کراتین ۵ گرم'},
    };
    await page(tester, 'notify');
    await tester.tap(find.text('اضافه کن به مکمل‌های اپ'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(server.sent('PUT push/reminders').single, {'supplements': ''});
    expect([for (final s in fit.supplements) (s.name, s.dose, s.at)], [('کراتین', '۵ گرم', 540), ('کراتین', '۵ گرم', 1320)]);
    expect(find.text('اضافه کن به مکمل‌های اپ'), findsNothing);
    await calm(tester);
  });

  // ---------- chat ----------

  testWidgets('a prepared text waits in the chat, and a failed message can be sent again', (tester) async {
    coach.draft = 'نظرت درباره‌ی تمرین امروز؟';
    server.broken.add('POST chat');
    await page(tester, 'chat');
    expect(find.text('نظرت درباره‌ی تمرین امروز؟'), findsOneWidget);
    expect(server.sent('POST chat'), isEmpty);
    await tester.tap(find.byIcon(PhosphorIconsFill.paperPlaneTilt));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    server
      ..broken.clear()
      ..answers['POST chat'] = {'reply_fa': 'عالی بود', 'threadId': 'x', 'title': 'تمرین'};
    await tester.tap(find.text('نرسید؛ دوباره بفرست'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('عالی بود'), findsOneWidget);
    expect(find.text('نظرت درباره‌ی تمرین امروز؟'), findsOneWidget);
    expect(find.text('نرسید؛ دوباره بفرست'), findsNothing);
    await calm(tester);
  });

  testWidgets('a reply that changed the plan leads there', (tester) async {
    coach.chat = [
      {
        'role': 'coach',
        'text': 'انجام شد',
        'changed': ['week', 'meals'],
      },
    ];
    await page(tester, 'chat');
    await tester.tap(find.text('دیدن منو'));
    expect(fit.route, 'coach/menu');
    expect(find.text('دیدن هفته'), findsOneWidget);
    expect(find.text('دیدن امروز'), findsNothing);
    await calm(tester);
  });

  // ---------- plan and settings ----------

  testWidgets('the week shows its age, opens a stalled lift and asks before new goals', (tester) async {
    fit.setNutritionGoals(fit.activeGoals.copyWith(kcal: 2300));
    coach.plans = {
      'week': _week,
      'weekAt': DateTime.now().subtract(const Duration(days: 9)).toUtc().toIso8601String(),
    };
    await page(tester, 'week');
    expect(find.textContaining('۹ روز پیش'), findsOneWidget);
    expect(find.text('کالری: از ۲۳۰۰ به ۲۶۰۰'), findsOneWidget);
    expect(fit.activeGoals.kcal, 2300);
    await tester.tap(find.text('نه، همین بماند'));
    await tester.pump();
    expect(find.text('نه، همین بماند'), findsNothing);
    expect(fit.activeGoals.kcal, 2300);
    await tester.tap(find.textContaining('Barbell Bench Press'));
    expect(fit.route, 'exercise-detail');
    await calm(tester);
  });

  testWidgets('a member cannot change the service, the admin can', (tester) async {
    await page(tester, 'settings');
    expect(find.text('سرویس هوش مصنوعی'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.tap(find.text('ذخیره'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(server.sent('PUT settings').single, {'sharePartner': true});
    await calm(tester);
  });

  testWidgets('a limit typed in Persian digits is a limit', (tester) async {
    coach.admin = true;
    await page(tester, 'settings');
    final budget = find.widgetWithText(TextField, 'سقف هزینه‌ی ماهانه (تومان، خالی = بدون سقف)');
    await tester.enterText(budget, 'زیاد');
    await tester.tap(find.text('ذخیره'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(server.sent('PUT settings'), isEmpty);
    await tester.enterText(budget, '۵۰۰٬۰۰۰');
    await tester.tap(find.text('ذخیره'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(server.sent('PUT settings').single, containsPair('budgetToman', 500000));
    coach.admin = false;
    await calm(tester);
  });
}
