import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/screens/coach/coach_screen.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/state/coach_state.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';

/// The scrollable of the tab's own list (text fields inside it have scrollables too).
Finder get _down => find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;

Widget _host() => MaterialApp(
      theme: AppTheme.dark,
      home: AnimatedBuilder(animation: fit, builder: (_, _) => const Scaffold(body: CoachScreen())),
    );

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

  setUp(() {
    setAppLanguage('fa');
    ServerLink.instance.available = true;
    coach
      ..loaded = true
      ..onboarded = true
      ..error = null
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

  Future<void> show(WidgetTester tester, int tab) async {
    // A phone's width and a tall page, so every part of the tab is built and checked for overflow.
    tester.view.physicalSize = const Size(390 * 3, 3200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    coachTab = tab;
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('new people see the questionnaire first', (tester) async {
    coach.onboarded = false;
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
}
