import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/app/coach_bar.dart';
import 'package:gymmane/app/desktop.dart';
import 'package:gymmane/app/gymmane_app.dart';
import 'package:gymmane/app/nav.dart';
import 'package:gymmane/app/page_bits.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/screens/coach/coach_chat.dart' show forgetTypedMessages;
import 'package:gymmane/screens/coach/coach_intake.dart' show forgetIntakeDraft;
import 'package:gymmane/screens/coach/coach_more.dart' show forgetTypedHealth;
import 'package:gymmane/screens/coach/coach_page.dart';
import 'package:gymmane/screens/coach/coach_today.dart' show showCheckinSheet;
import 'package:gymmane/screens/home_screen.dart';
import 'package:gymmane/screens/start_sheet.dart';
import 'package:gymmane/screens/today_screen.dart';
import 'package:gymmane/screens/training_screen.dart';
import 'package:gymmane/services/coach_api.dart';
import 'package:gymmane/services/coach_menu.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/progress_reminder.dart';
import 'package:gymmane/services/push_links.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/services/server/sync_engine.dart';
import 'package:gymmane/state/coach_state.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/state/today_plan.dart';
import 'package:gymmane/widgets/look.dart' show StatRow;
import 'package:gymmane/widgets/ui_kit.dart' show Pressable, titleCase;
import 'package:shared_preferences/shared_preferences.dart';

final _wd = todayDate().weekday;

Map<String, dynamic> _exercise(String name, String fa, {num kg = 100, int sets = 4, int reps = 8, int max = 0}) => {
      'name': name,
      'name_fa': fa,
      'category': 'strength',
      'muscle': 'quads',
      'sets': [
        {'reps': 10, 'reps_max': 0, 'weight_kg': kg / 2, 'rpe': 0, 'sec': 0, 'kind': 'warmup'},
        for (var i = 0; i < sets; i++)
          {'reps': reps, 'reps_max': max, 'weight_kg': kg, 'rpe': 8, 'sec': 0, 'kind': 'normal'},
      ],
      'rest_sec': 120,
      'tempo': '',
      'cue_fa': 'کمر صاف',
      'alt': '',
    };

Map<String, dynamic> _day(int weekday, {String slot = 'single', String title = 'پا و شکم'}) => {
      'weekday': weekday,
      'slot': slot,
      'title': title,
      'type': 'strength',
      'duration_min': 60,
      'routine_name': 'Legs $slot',
      'warmup_fa': 'ده دقیقه دوچرخه',
      'exercises': [
        _exercise('Barbell Back Squat', 'اسکات', kg: 102.5),
        _exercise('Leg Press', 'پرس پا', kg: 180, sets: 3, reps: 8, max: 10),
      ],
      'cardio': const <Map<String, dynamic>>[],
      'cooldown_fa': 'کشش',
      'notes_fa': '',
    };

Map<String, dynamic> _week(List<Map<String, dynamic>> days) => {'summary_fa': 'هفته', 'days': days};

/// What the server answers to a load.
Map<String, dynamic> _status = {};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    ProgressReminder.instance.enabled = false;
    fit.resetAllData();
    forgetTypedMessages();
    forgetTypedHealth();
    forgetIntakeDraft();
    setAppLanguage('fa');
    fit
      ..onboarded = true
      ..startCountdown = false
      ..awardsSeen.clear()
      ..pendingAwards.clear();
    ServerLink.instance.available = true;
    CoachApi.instance.fake = (method, path, body) async {
      if (path.startsWith('api/coach/status')) return (200, jsonDecode(jsonEncode(_status)));
      if (path.endsWith('/meals')) return (200, jsonDecode(jsonEncode(coach.meals)));
      final list = const ['stalls', 'threads', 'gyms', 'board'].any((x) => path.endsWith(x));
      return (200, list ? <dynamic>[] : <String, dynamic>{});
    };
    _status = {
      'settings': {
        'provider': 'jarvis',
        'providers': {
          'jarvis': {'hasKey': true},
        },
      },
      'usage': <String, dynamic>{},
      'plans': <String, dynamic>{'week': _week([_day(_wd)])},
      'gyms': <dynamic>[],
      'onboarded': true,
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
  });

  tearDown(() {
    DesktopScope.forceWide = false;
    CoachApi.instance.fake = null;
    ServerLink.instance.available = false;
    if (fit.session != null) fit.saveAndExit();
    fit.resetAllData();
    fit.resetRoute('home');
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The whole app on a phone, 390 wide.
  Future<void> open(WidgetTester tester, {Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GymManeApp());
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    if (fit.session != null) fit.saveAndExit();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  final play = find.byKey(const ValueKey('coach-play'));

  group('the bar', () {
    testWidgets('has four Persian places, «امروز» on the right', (tester) async {
      await open(tester);
      final bar = find.byType(CoachBar);
      double x(String label) => tester.getCenter(find.descendant(of: bar, matching: find.text(label))).dx;
      final places = [x('امروز'), x('تمرین'), tester.getCenter(play).dx, x('غذا'), x('من')];
      expect(places, [...places]..sort((a, b) => b.compareTo(a)));
      for (final (label, route) in const [('تمرین', 'training'), ('غذا', 'nutrition'), ('من', 'settings'), ('امروز', 'home')]) {
        await tester.tap(find.descendant(of: bar, matching: find.text(label)));
        await settle(tester);
        expect(fit.route, route);
        expect(tester.takeException(), isNull, reason: route);
        expect(find.bySemanticsLabel('گفتگو با مربی'), findsWidgets, reason: 'the chat is in the header of $route');
      }
      await close(tester);
    });

    testWidgets('stays on coach pages and leaves for the chat', (tester) async {
      await open(tester);
      fit.goSettings();
      for (final route in ['coach/report', 'coach/week', 'progress', 'exercises']) {
        fit.pushRoute(route);
        await settle(tester);
        expect(find.byType(CoachBar), findsOneWidget, reason: route);
      }
      fit.goCoachPage('chat');
      await settle(tester);
      expect(find.byType(CoachBar), findsNothing);
      await close(tester);
    });

    testWidgets('Back from a coach page returns to the page before it', (tester) async {
      await open(tester);
      fit.goSettings();
      fit.goCoachPage('body');
      fit.goCoachPage('tests');
      await settle(tester);
      expect(tester.widget<CoachPage>(find.byType(CoachPage)).id, 'tests');
      await back(tester);
      expect(fit.route, 'coach/body');
      await back(tester);
      expect(fit.route, 'settings');
      await close(tester);
    });

    test('every page belongs to a place, and no unknown one lights up «امروز»', () {
      expect(navParent('exercises'), 'training');
      expect(navParent('coach/week'), 'training');
      expect(navParent('coach/menu'), 'nutrition');
      expect(navParent('progress'), 'settings');
      expect(navParent('coach/health'), 'settings');
      expect(navParent('session'), '');
      expect(navParent('coach/chat'), '');
    });

    testWidgets('without a server the original home stays', (tester) async {
      ServerLink.instance.available = false;
      await open(tester);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(CoachBar), findsNothing);
      expect(find.bySemanticsLabel(t.progress), findsOneWidget);
      await close(tester);
    });

    testWidgets('a server that is found later brings the four places', (tester) async {
      ServerLink.instance.available = false;
      await open(tester);
      ServerLink.instance.available = true;
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ServerLink.instance.notifyListeners();
      await settle(tester);
      expect(find.byType(CoachBar), findsOneWidget);
      expect(find.byType(TodayScreen), findsOneWidget);
      await close(tester);
    });
  });

  group('the centre button', () {
    testWidgets('starts the planned session, then goes on with it', (tester) async {
      await open(tester);
      await tester.tap(play);
      await settle(tester);
      expect(fit.session?.routineId, coachRoutineId(_wd, 'single'));
      final session = fit.session;
      fit.parkSession();
      await settle(tester);
      expect(find.text('ادامه‌ی تمرین'), findsOneWidget);
      await tester.tap(play);
      await settle(tester);
      expect(fit.route, 'session');
      expect(identical(fit.session, session), isTrue);
      await close(tester);
    });

    testWidgets('opens the start sheet when everything is done', (tester) async {
      await open(tester);
      final r = fit.nextUpToday!;
      fit.sessions.add(LoggedSession(DateTime.now(), 1800, [
        LoggedExercise(r.exerciseIds.first, 'x', 'quads', [LoggedSet(8, 100)]),
      ], routineId: r.id));
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      fit.notifyListeners();
      await settle(tester);
      expect(currentStep, NowStep.done);
      expect(find.text('تمرین امروز انجام شد'), findsOneWidget);
      await tester.tap(play);
      await settle(tester);
      expect(fit.session, isNull);
      expect(find.byType(StartSheet), findsOneWidget);
      await close(tester);
    });
  });

  group('Back during a workout', () {
    Future<void> train(WidgetTester tester) async {
      await open(tester);
      await tester.tap(play);
      await settle(tester);
      await back(tester);
    }

    testWidgets('can step out and keep it open', (tester) async {
      await train(tester);
      final session = fit.session;
      await tester.tap(find.text(t.stepOutOfWorkout));
      await settle(tester);
      expect(fit.route, 'home');
      expect(identical(fit.session, session) && session != null, isTrue);
      // Moving around never closes it.
      for (final go in [fit.goTraining, fit.goFood, fit.goSettings, () => fit.goCoachPage('week'), fit.goHome]) {
        go();
        await settle(tester);
        expect(identical(fit.session, session), isTrue);
      }
      await close(tester);
    });

    testWidgets('can go on, and only discards after a second question', (tester) async {
      await train(tester);
      await tester.tap(find.text(t.keepTraining));
      await settle(tester);
      expect(fit.route, 'session');
      await back(tester);
      await tester.tap(find.text(t.discard));
      await settle(tester);
      expect(fit.session, isNotNull);
      expect(find.text(t.discardTitle), findsOneWidget);
      await tester.tap(find.text(t.discard).last);
      await settle(tester);
      expect(fit.session, isNull);
      await close(tester);
    });
  });

  group('links of notifications', () {
    test('open the page the server names', () {
      for (final (page, route) in const [('today', 'home'), ('food', 'nutrition'), ('coach/tests', 'coach/tests')]) {
        expect(openCoachLink(page), isTrue);
        expect(fit.route, route);
      }
      for (final page in ['', 'coach/', 'coach/nothing', 'session', 'https://example.com']) {
        expect(openCoachLink(page), isFalse, reason: page);
        expect(fit.route, 'coach/tests');
      }
    });

    testWidgets('leave an open workout alone', (tester) async {
      await open(tester);
      await tester.tap(play);
      await settle(tester);
      expect(openCoachLink('food'), isFalse);
      expect(fit.route, 'session');
      await close(tester);
    });

    testWidgets('open their page beside a workout that was stepped out of', (tester) async {
      await open(tester);
      await tester.tap(play);
      await settle(tester);
      final session = fit.session;
      fit.parkSession();
      await settle(tester);
      expect(openCoachLink('coach/habits'), isTrue);
      await settle(tester);
      expect(fit.route, 'coach/habits');
      expect(identical(fit.session, session), isTrue);
      await tester.tap(play);
      await settle(tester);
      expect((fit.route, identical(fit.session, session)), ('session', true));
      await close(tester);
    });

    test('are taken out of the address, the rest of it stays', () {
      final link = openIn(Uri.parse('https://x.ir/ali/?a=1&open=coach/report#/'));
      expect((link!.page, link.rest), ('coach/report', 'https://x.ir/ali/?a=1#/'));
      expect(openIn(Uri.parse('https://x.ir/ali/?open=today'))!.rest, 'https://x.ir/ali/');
      expect(openIn(Uri.parse('https://x.ir/ali/')), isNull);
    });

    test('switching notifications off only touches the own page', () {
      const base = 'https://x.ir/ali/';
      expect(isOwnScope('https://x.ir/ali/', base), isTrue);
      expect(isOwnScope('https://x.ir/reza/', base), isFalse);
      expect(isOwnScope('https://x.ir/', base), isFalse);
      expect(isOwnScope('https://x.ir/ali/', '${base}index.html?a=1'), isTrue);
    });
  });

  testWidgets('a workout on the screen hears that its last set is not saved', (tester) async {
    await open(tester);
    await tester.tap(play);
    await settle(tester);
    final engine = _FullPhone();
    ServerLink.instance.engine = engine;
    engine.phoneSaveFailed = true;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    ServerLink.instance.notifyListeners();
    await settle(tester);
    expect(find.text(SyncNote.notSaved.text), findsOneWidget);
    expect(fit.route, 'session');
    await close(tester);
    ServerLink.instance.engine = null;
  });

  test('the sync sign only speaks when there is something to know', () {
    SyncNote? note({bool online = true, bool unsent = false, bool failed = false, bool signIn = false, bool refused = false}) =>
        syncNote(online: online, unsent: unsent, phoneSaveFailed: failed, needsSignIn: signIn, refused: refused);
    expect(note(), isNull);
    expect(note(unsent: true), isNull, reason: 'on its way');
    expect(note(online: false), SyncNote.offline);
    expect(note(online: false, unsent: true), SyncNote.waiting);
    expect(note(signIn: true, unsent: true), SyncNote.signIn);
    expect(note(refused: true, unsent: true), SyncNote.refused);
    expect(note(failed: true, unsent: true, signIn: true), SyncNote.notSaved, reason: 'leaving the page would lose it');
    expect(note(failed: true), isNull, reason: 'the server has everything');
  });

  test('what comes first today', () {
    NowStep step({
      bool open = false,
      bool loaded = true,
      bool intake = true,
      bool building = false,
      bool needsPlan = false,
      int pending = 0,
      bool done = false,
      bool off = false,
      bool rest = false,
    }) =>
        nowStep(
          sessionOpen: open,
          coachLoaded: loaded,
          intakeDone: intake,
          building: building,
          needsPlan: needsPlan,
          pending: pending,
          doneToday: done,
          dayOff: off,
          restToday: rest,
        );
    expect(step(open: true, intake: false, pending: 2), NowStep.resume);
    expect(step(intake: false), NowStep.intake);
    expect(step(loaded: false, intake: false, pending: 1), NowStep.session, reason: 'nothing waits for the coach');
    expect(step(building: true, intake: false), NowStep.building);
    expect(step(building: true, pending: 1), NowStep.session);
    expect(step(pending: 1), NowStep.session);
    expect(step(pending: 1, done: true), NowStep.session, reason: 'the second session is left');
    expect(step(done: true), NowStep.done);
    expect(step(off: true, pending: 1), NowStep.off);
    expect(step(needsPlan: true), NowStep.needsPlan);
    expect(step(rest: true), NowStep.rest);
    expect(step(), NowStep.free);
  });

  group('«امروز»', () {
    testWidgets('shows the session with exercises, sets and minutes, and one main button', (tester) async {
      await open(tester);
      expect(find.text('پا و شکم'), findsOneWidget);
      for (final (value, word) in const [('۲', 'حرکت'), ('۷', 'ست'), ('۶۰', 'دقیقه')]) {
        expect(find.descendant(of: find.widgetWithText(StatRow, word), matching: find.text(value)), findsOneWidget);
      }
      expect(find.text('شروع تمرین'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-main')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('works from the plan on the phone while the coach cannot be reached', (tester) async {
      coach.plans = {'week': _week([_day(_wd)])};
      coach.syncPlan();
      coach.plans = {};
      CoachApi.instance.fake = (_, _, _) async => (0, null);
      await open(tester);
      expect(coach.loaded, isFalse);
      expect(find.text('پا و شکم'), findsOneWidget, reason: 'the title was kept');
      expect(find.text('۶۰'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('today-main')));
      await settle(tester);
      expect(fit.route, 'session');
      await close(tester);
    });

    testWidgets('names the second session of the day', (tester) async {
      (_status['plans'] as Map)['week'] = _week([_day(_wd, slot: 'am'), _day(_wd, slot: 'pm', title: 'هوازی')]);
      await open(tester);
      expect(sessionsLeft, hasLength(2));
      expect(find.textContaining('تمرین دیگر امروز'), findsOneWidget);
      expect(find.byKey(const ValueKey('today-main')), findsOneWidget);
      await close(tester);
    });

    testWidgets('rest day, day off, no plan, questionnaire and first plan each have their own card', (tester) async {
      final other = todayDate().weekday % 7 + 1;
      (_status['plans'] as Map)['week'] = _week([_day(other)]);
      await open(tester);
      expect(find.text('امروز استراحت است'), findsOneWidget);
      expect(find.textContaining('تمرین بعدی: فردا، پا و شکم'), findsOneWidget);

      fit.setDayOff(todayDate(), 'sick');
      await settle(tester);
      expect(find.text('امروز تمرین نداری'), findsOneWidget);
      fit.setDayOff(todayDate(), null);

      fit.resetAllData();
      fit.onboarded = true;
      coach.plans = {};
      coach.keepMenu();
      await settle(tester);
      expect(find.text('اولین برنامه را بساز'), findsOneWidget);

      coach.usage = {'blocked': 'budget', 'message': 'سهم این ماه تمام شد.'};
      coach.keepMenu();
      await settle(tester);
      expect(find.text('اولین برنامه را بساز'), findsNothing);
      expect(find.text('سهم این ماه تمام شد.'), findsOneWidget);
      expect(find.text('تمرین آزاد'), findsOneWidget);

      coach.onboarded = false;
      coach.keepMenu();
      await settle(tester);
      expect(find.text('شروع پرسشنامه'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('keeps the plan and the start when the cap is reached, with one calm line', (tester) async {
      _status['usage'] = {'blocked': 'budget', 'message': 'سهم هوش مصنوعی این ماه تمام شد.'};
      await open(tester);
      expect(find.text('سهم هوش مصنوعی این ماه تمام شد.'), findsOneWidget);
      expect(find.text('شروع تمرین'), findsOneWidget);
      await tester.ensureVisible(find.text('امروز نمی‌تونم یا سختمه'));
      await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
      await settle(tester);
      expect(find.textContaining('دقیقه وقت دارم'), findsNothing);
      expect(find.text('ببرش به یک روز دیگر'), findsOneWidget);
      await close(tester);
    });

    testWidgets('moves the session to another day and back', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.text('امروز نمی‌تونم یا سختمه'));
      await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
      await settle(tester);
      expect(find.textContaining('دقیقه وقت دارم'), findsNWidgets(3));
      await tester.ensureVisible(find.text('ببرش به یک روز دیگر'));
      await tester.tap(find.text('ببرش به یک روز دیگر'));
      await settle(tester);
      await tester.tap(find.textContaining('فردا'));
      await settle(tester);
      expect(fit.routinesOn(todayDate()), isEmpty);
      expect(fit.routinesOn(shiftDays(todayDate(), 1)).map((r) => r.id), [coachRoutineId(_wd, 'single')]);
      await tester.tap(find.text('برگردان'));
      await settle(tester);
      expect(fit.routinesOn(todayDate()).map((r) => r.id), [coachRoutineId(_wd, 'single')]);
      // Every other day of the week, so the result does not depend on the date of the test.
      for (var i = 2; i < 7; i++) {
        final day = shiftDays(todayDate(), i);
        await tester.pump(const Duration(seconds: 6));
        await settle(tester);
        await tester.ensureVisible(find.text('امروز نمی‌تونم یا سختمه'));
        await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
        await settle(tester);
        await tester.ensureVisible(find.text('ببرش به یک روز دیگر'));
        await tester.tap(find.text('ببرش به یک روز دیگر'));
        await settle(tester);
        await tester.tap(find.textContaining(t.shortDate(day)));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$day');
        expect(fit.routinesOn(day), hasLength(1));
        await tester.tap(find.text('برگردان'));
        await settle(tester);
        expect(fit.routinesOn(day), isEmpty);
      }
      await close(tester);
    });

    testWidgets('logs water with one tap and takes it back', (tester) async {
      await open(tester);
      await tester.tap(find.text('+ لیوان'));
      await settle(tester);
      expect(fit.waterOn(todayDate()), fit.activeGoals.glassMl);
      await tester.tap(find.text('برگردان'));
      await settle(tester);
      expect(fit.waterOn(todayDate()), 0);
      await close(tester);
    });

    testWidgets('never shows more than three things to log', (tester) async {
      fit.addSupplement('کراتین', dose: '۵ گرم');
      coach.meals = _menu;
      fit.mirrorCoachMenu(coachMealPlans(_menu['week'] as Map<String, dynamic>));
      await open(tester);
      final rows = ['خوردم', '+ لیوان', 'شروع'].map((x) => find.text(x).evaluate().length).toList();
      expect(rows, [1, 1, 1]);
      expect(find.text('کراتین'), findsNothing, reason: 'it waits for its turn');
      await close(tester);
    });
  });

  group('«امروز» tells the truth', () {
    testWidgets('about the cigarettes just counted', (tester) async {
      fit.setTracker(Tracker.water, false);
      coach.habits = {
        'quit': {'active': true},
        'today': <String, dynamic>{},
        'days': <String, dynamic>{},
      };
      await open(tester);
      expect(find.textContaining('سیگار: ۰'), findsOneWidget);
      final tap = coach.logHabit({'cig': 1});
      await tester.pump();
      expect(find.textContaining('سیگار: ۱'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      await tap;
      await close(tester);
    });

    testWidgets('about a session the coach turned into rest', (tester) async {
      (_status['plans'] as Map)['today'] = {
        'date': '${todayDate()}'.substring(0, 10),
        'sessions': {
          'single': {'verdict': 'rest', 'message_fa': 'خوابت کم بود، امروز استراحت کن.', 'day': _day(_wd)},
        },
      };
      await open(tester);
      expect(find.text('پیشنهاد مربی برای امروز'), findsOneWidget);
      expect(find.textContaining('خوابت کم بود'), findsOneWidget);
      fit.goTraining();
      await settle(tester);
      expect(find.text('خوابت کم بود، امروز استراحت کن.'), findsOneWidget);
      await close(tester);
    });

    testWidgets('and lets a wrong «trained» be taken back', (tester) async {
      await open(tester);
      fit.setCheckedIn(todayDate(), true);
      await settle(tester);
      expect(currentStep, NowStep.done);
      await tester.tap(find.byKey(const ValueKey('today-main')));
      await settle(tester);
      await tester.tap(find.text(t.dayOffTrained));
      await settle(tester);
      expect(currentStep, NowStep.session);
      await close(tester);
    });

    testWidgets('a past day can still be marked', (tester) async {
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      await tester.tap(find.text('ثبت روزهای گذشته'));
      await settle(tester);
      final day = shiftDays(todayDate(), -1);
      await tester.tap(find.text(t.longDate(day)));
      await settle(tester);
      await tester.tap(find.text(t.dayOffTrained));
      await settle(tester);
      expect(fit.isCheckedIn(day), isTrue);
      await close(tester);
    });

    test('a cue or a warm-up is never shown as the name of an exercise', () {
      final day = _day(_wd)..['warmup_fa'] = 'دوچرخه\nکشش پا';
      (day['exercises'] as List)[0] = _exercise('Barbell Back Squat', '');
      coach.plans = {'week': _week([day])};
      coach.syncPlan();
      final lines = planLines(fit.routineById(coachRoutineId(_wd, 'single'))!);
      expect(lines.map((l) => l.name), [t.catalogName(lines.first.exercise.id, lines.first.exercise.name), 'پرس پا']);
    });
  });

  group('one tap', () {
    test('logs only the right one of two snacks', () {
      coach.meals = _menu;
      fit.mirrorCoachMenu(coachMealPlans(_menu['week'] as Map<String, dynamic>));
      final day = todayDate();
      final first = nextMeal(day.add(const Duration(hours: 10)))!;
      expect((first.title, first.items.single.name, first.exact), ('میان‌وعده', 'سیب', true));
      fit.logEntriesOn(day, first.items, first.meal);
      final lunch = nextMeal(day.add(const Duration(hours: 12)))!;
      expect(lunch.title, 'ناهار');
      fit.logEntriesOn(day, lunch.items, lunch.meal);
      expect(nextMeal(day.add(const Duration(hours: 16)))!.items.map((e) => e.name), ['ماست']);
      // Without the menu itself the two cannot be told apart, so nothing is logged blindly.
      fit.foodLog.clear();
      coach.meals = {};
      final merged = nextMeal();
      if (merged?.meal == Meal.snacks) expect(merged!.exact, isFalse);
    });

    test('takes a supplement and gives it back with its stock', () {
      fit.addSupplement('کراتین');
      final id = fit.supplements.single.id;
      fit.supplements[0] = fit.supplements[0].copyWith(stock: 10);
      final today = todayDate();
      fit.nutritionDay = shiftDays(today, -1);
      expect(nextSupplement()?.id, id);
      fit.takeSupplementsOn(today, [id]);
      expect((nextSupplement(), fit.supplements[0].stock), (null, 9));
      fit.untakeSupplementOn(today, id);
      expect((nextSupplement()?.id, fit.supplements[0].stock), (id, 10));
    });
  });

  group('«تمرین»', () {
    testWidgets('gives every exercise its sets, reps and weight, each with its word', (tester) async {
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      expect(find.byType(TrainingScreen), findsOneWidget);
      expect(find.text('اسکات'), findsOneWidget);
      expect(find.text('۱۰۲٫۵'), findsOneWidget);
      expect(find.text('۸ تا ۱۰'), findsOneWidget);
      expect(find.text('کیلو'), findsNWidgets(2));
      expect(find.text('تکرار'), findsNWidgets(2));
      final kilo = [for (final e in find.text('کیلو').evaluate()) tester.getRect(find.byWidget(e.widget)).right];
      expect(kilo, hasLength(2));
      await tester.tap(find.text('اسکات'));
      await settle(tester);
      expect(find.text(t.setTypeWarmup), findsOneWidget);
      // The number stands in a table now, its word in the heading; read out they are still one.
      expect(find.bySemanticsLabel(RegExp('^ست ۴,')), findsOneWidget);
      expect(find.textContaining('گرم‌کردن: ده دقیقه دوچرخه'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('shows another day, and an own routine without the coach', (tester) async {
      final id = fit.createRoutine('خودم');
      fit.toggleRoutineExercise(id, fit.allExercises.firstWhere((e) => e.equipment == 'Bodyweight' && fit.modeOf(e.id).isEmpty).id);
      final tomorrow = shiftDays(todayDate(), 1);
      fit.weeklyPlan[tomorrow.weekday] = id;
      CoachApi.instance.fake = (_, _, _) async => (0, null);
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      expect(find.text('این روز استراحت است.'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp('^${RegExp.escape(t.longDate(tomorrow))}')));
      await settle(tester);
      expect(find.text('خودم'), findsOneWidget);
      expect(find.text('وزن بدن'), findsOneWidget);
      expect(find.text('ویرایش'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('and «من» lead to every page the old coach screen had', (tester) async {
      await open(tester, size: const Size(390, 3600));
      final seen = <String>{};
      for (final (go, labels) in [
        (fit.goTraining, ['برنامه‌ی کامل هفته و بلوک', 'جاهای تمرین', 'تمرین‌های قبلی', 'کتابخانه‌ی حرکات', 'روتین‌ها و برنامه‌ی خودم', 'ابزارها و ماشین‌حساب‌ها']),
        (fit.goFood, ['منوی هفته و لیست خرید']),
        (fit.goSettings, [
          'پیشرفت و رکوردها', 'بدن من', 'گزارش‌ها', 'سلامت و آزمایش خون', 'عادت‌ها و ترک سیگار', 'دوستان و چالش‌ها',
          'هدف‌ها و حافظه‌ی مربی', 'یادداشت‌ها', 'یادآورها', 'تنظیمات مربی', 'تنظیمات اپ', 'درباره و مجوز',
        ]),
      ]) {
        for (final label in labels) {
          go();
          await settle(tester);
          await tester.tap(find.text(label));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: label);
          seen.add(fit.route);
          await back(tester);
          // The list of all notes first goes back to the calendar of the notes, as before.
          if (fit.route == 'notes') await back(tester);
          expect(fit.routeDepth, 0, reason: 'one step back from $label');
        }
      }
      expect(
          seen,
          containsAll([
            'coach/week', 'coach/gyms', 'history', 'exercises', 'routines', 'tools', 'coach/menu', 'progress', 'coach/body',
            'coach/report', 'coach/health', 'coach/habits', 'coach/board', 'coach/profile', 'notes', 'coach/notify',
            'coach/settings', 'preferences', 'about',
          ]));
      await close(tester);
    });
  });

  testWidgets('on a wide screen the sidebar leads to the chat, the four places and the pages', (tester) async {
    DesktopScope.forceWide = true;
    await open(tester, size: const Size(1200, 760));
    expect(tester.takeException(), isNull);
    expect(find.byType(CoachBar), findsNothing);
    expect(find.text('مربیتم'), findsOneWidget);
    await tester.tap(find.text('مربی'));
    await settle(tester);
    expect(fit.route, 'coach/chat');
    for (final (label, route) in const [('تمرین', 'training'), ('غذا', 'nutrition'), ('من', 'settings'), ('امروز', 'home')]) {
      await tester.tap(find.text(label).first);
      await settle(tester);
      expect(fit.route, route);
      expect(tester.takeException(), isNull, reason: route);
    }
    for (final id in coachPageIds) {
      fit.goCoachPage(id);
      await settle(tester);
      expect(find.byType(CoachPage), findsOneWidget, reason: id);
      expect(tester.takeException(), isNull, reason: id);
    }
    await close(tester);
  });

  /// A finished workout of [r], today.
  void done(Routine r) {
    fit.sessions.add(LoggedSession(DateTime.now(), 1800, [
      LoggedExercise(r.exerciseIds.first, 'x', 'quads', [LoggedSet(8, 100)]),
    ], routineId: r.id));
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    fit.notifyListeners();
  }

  group('a day that goes differently', () {
    testWidgets('the centre button asks on a day off and on a day marked as trained', (tester) async {
      // No medal in front of the button.
      fit.gamification = false;
      await open(tester);
      fit.setDayOff(todayDate(), 'sick');
      await settle(tester);
      await tester.tap(play);
      await settle(tester);
      expect(fit.session, isNull);
      expect(find.byType(StartSheet), findsOneWidget);
      await back(tester);

      fit.setCheckedIn(todayDate(), true);
      await settle(tester);
      await tester.tap(play);
      await settle(tester);
      expect(fit.session, isNull);
      expect(find.byType(StartSheet), findsOneWidget);
      await close(tester);
    });

    testWidgets('«تمرین» says that today is off, and takes it back', (tester) async {
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      fit.setDayOff(todayDate(), 'sick');
      await settle(tester);
      expect(find.text('شروع تمرین'), findsNothing);
      await tester.tap(find.text('نظرم عوض شد'));
      await settle(tester);
      expect(fit.dayOffOn(todayDate()), isNull);
      expect(find.text('شروع تمرین'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a wrong «trained» can be taken back in «تمرین» too', (tester) async {
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      fit.setCheckedIn(todayDate(), true);
      await settle(tester);
      expect(find.text('انجام شد، دیدن تمرین'), findsNothing, reason: 'there is no workout to see');
      await tester.tap(find.text('انجام شد، تغییر'));
      await settle(tester);
      await tester.tap(find.text(t.dayOffTrained));
      await settle(tester);
      expect(fit.isCheckedIn(todayDate()), isFalse);
      await close(tester);
    });

    testWidgets('a session moved to today is not mixed up with the coach\'s own one of today', (tester) async {
      final sent = <Map>[];
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async {
        if (path.endsWith('plan/today')) sent.add(body as Map);
        return was(method, path, body);
      };
      final yesterday = shiftDays(todayDate(), -1).weekday;
      (_status['plans'] as Map)
        ..['week'] = _week([_day(_wd), _day(yesterday, title: 'سینه')])
        ..['today'] = {
          'date': '${todayDate()}'.substring(0, 10),
          'sessions': {
            'single': {'verdict': 'go', 'message_fa': 'پیام پا', 'day': _day(_wd)},
          },
        };
      await open(tester, size: const Size(390, 2400));
      final chest = coachRoutineId(yesterday, 'single');
      expect(fit.routineById(chest), isNotNull);
      fit.setDayRoutines(todayDate(), [chest]);
      await settle(tester);
      expect(find.text('سینه'), findsOneWidget);
      await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
      await settle(tester);
      expect(find.textContaining('دقیقه وقت دارم'), findsNothing, reason: 'it would change the other session');
      await tester.tap(find.text('به مربی بگو'));
      await settle(tester);
      expect(fit.route, 'coach/chat');
      fit.goTraining();
      await settle(tester);
      expect(find.text('پیام پا'), findsNothing);
      expect(sent, isEmpty);
      await close(tester);
    });

    Future<List<Object?>> checkIn(WidgetTester tester, {required bool both}) async {
      final slots = <Object?>[];
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async {
        if (path.endsWith('plan/today')) {
          slots.add((body as Map)['slot']);
          return (200, {'today': (_status['plans'] as Map)['today']});
        }
        if (method == 'POST' && path.endsWith('checkin')) return (200, body);
        return was(method, path, body);
      };
      (_status['plans'] as Map)['week'] = _week([_day(_wd, slot: 'am'), _day(_wd, slot: 'pm', title: 'هوازی')]);
      await open(tester, size: const Size(390, 1600));
      done(fit.routineById(coachRoutineId(_wd, 'am'))!);
      if (both) done(fit.routineById(coachRoutineId(_wd, 'pm'))!);
      // Loaded in the morning, now it is evening.
      coach.slot = 'am';
      unawaited(showCheckinSheet(tester.element(find.byType(TodayScreen)), short: true));
      await settle(tester);
      await tester.tap(find.text('ثبت'));
      await settle(tester);
      expect(coach.checkedInToday, isTrue);
      await close(tester);
      return slots;
    }

    testWidgets('a check-in after the morning session changes the evening one', (tester) async {
      expect(await checkIn(tester, both: false), ['pm']);
    });

    testWidgets('a check-in after both sessions changes neither', (tester) async {
      expect(await checkIn(tester, both: true), isEmpty);
    });

    testWidgets('an own rotation has no button that does nothing', (tester) async {
      (_status['plans'] as Map).clear();
      final id = fit.createRoutine('خودم');
      fit.toggleRoutineExercise(id, fit.allExercises.first.id);
      fit
        ..toggleRotationRoutine(id)
        ..setRotation(true);
      await open(tester, size: const Size(390, 2400));
      expect(currentStep, NowStep.session);
      await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
      await settle(tester);
      expect(find.text('ببرش به یک روز دیگر'), findsNothing);
      await back(tester);
      fit.goTraining();
      await settle(tester);
      expect(find.text('ویرایش'), findsOneWidget);
      expect(find.text('جابه‌جایی روز'), findsNothing);
      await close(tester);
    });
  });

  testWidgets('Back returns to the chosen day of «تمرین», its tab to today', (tester) async {
    final next = shiftDays(todayDate(), 1);
    (_status['plans'] as Map)['week'] = _week([_day(_wd), _day(next.weekday, title: 'سینه')]);
    fit.goTraining();
    await open(tester, size: const Size(390, 2400));
    await tester.tap(find.bySemanticsLabel(RegExp('^${RegExp.escape(t.longDate(next))}')));
    await settle(tester);
    await tester.tap(find.text('پرس پا'));
    await settle(tester);
    await tester.tap(find.text('آموزش و سابقه‌ی حرکت'));
    await settle(tester);
    expect(fit.route, 'exercise-detail');
    await back(tester);
    expect(find.text('سینه'), findsOneWidget);
    expect(find.text('آموزش و سابقه‌ی حرکت'), findsOneWidget, reason: 'still opened');
    fit.goHome();
    await settle(tester);
    fit.goTraining();
    await settle(tester);
    expect(find.text('پا و شکم'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a new person finds the questionnaire in «تمرین» also while the AI is off', (tester) async {
    _status
      ..['onboarded'] = false
      ..['usage'] = {'blocked': 'no_cap', 'message': 'سقف هنوز تعیین نشده.'};
    (_status['plans'] as Map).clear();
    fit.goTraining();
    await open(tester, size: const Size(390, 2400));
    expect(find.text('شروع پرسشنامه'), findsOneWidget);
    await close(tester);
  });

  group('after midnight', () {
    tearDown(() => dayCutoffHour = 0);

    testWidgets('a tap on a page from yesterday is logged today', (tester) async {
      final now = DateTime.now();
      // The day starts later than now, so it is still yesterday; then the start is moved back.
      dayCutoffHour = now.hour + 1;
      final yesterday = todayDate();
      await open(tester);
      final tap = tester.widget<Pressable>(find.ancestor(of: find.text('+ لیوان'), matching: find.byType(Pressable)).first).onTap!;
      dayCutoffHour = 0;
      expect(todayDate(), isNot(yesterday));
      tap();
      await settle(tester);
      expect(fit.waterOn(todayDate()), greaterThan(0));
      expect(fit.waterOn(yesterday), 0);
      await close(tester);
    });

    testWidgets('a page that stays open shows the new day by itself', (tester) async {
      dayCutoffHour = DateTime.now().hour + 1;
      final yesterday = todayDate();
      fit
        ..goFood()
        ..goHome();
      await open(tester);
      expect(find.text(t.longDate(yesterday)), findsOneWidget);
      dayCutoffHour = 0;
      await tester.pump(const Duration(hours: 25));
      await settle(tester);
      expect(find.text(t.longDate(yesterday)), findsNothing);
      expect(find.text(t.longDate(todayDate())), findsOneWidget);
      await close(tester);
    });

    test('the allowed cigarettes of a new day are asked for again', () async {
      var max = 10;
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async => path.endsWith('habits')
          ? (200, {
              'quit': {'active': true},
              'today': {'max': max},
              'days': <String, dynamic>{},
            })
          : was(method, path, body);
      dayCutoffHour = DateTime.now().hour + 1;
      await coach.load();
      await coach.loadHabits();
      expect((coach.habits['today'] as Map)['max'], 10);
      max = 8;
      dayCutoffHour = 0;
      await coach.refresh();
      expect((coach.habits['today'] as Map)['max'], 8);
    });
  });

  group('large text and narrow phones', () {
    // The font of the tests is much wider than a real one, so the real ones are used.
    setUpAll(() async {
      for (final (family, weights) in const [
        ('Nunito', ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']),
        ('Vazirmatn', ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']),
      ]) {
        final loader = FontLoader(family);
        for (final w in weights) {
          loader.addFont(rootBundle.load('assets/fonts/$family-$w.ttf'));
        }
        await loader.load();
      }
    });

    for (final width in const [320.0, 390.0, 1200.0]) {
      testWidgets('$width wide', (tester) async {
        DesktopScope.forceWide = width >= 1000;
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        fit.setTextSize('large');
        // The original empty card for a gym pass is too low for its text on the narrowest phones.
        if (width < 360) fit.passOn = false;
        fit.addSupplement('کراتین', dose: '۵ گرم');
        coach.meals = _menu;
        fit.mirrorCoachMenu(coachMealPlans(_menu['week'] as Map<String, dynamic>));
        (_status['plans'] as Map)['week'] = _week([_day(_wd, slot: 'am'), _day(_wd, slot: 'pm', title: 'هوازی و تمرین اصلاحی شانه')]);
        await open(tester, size: Size(width, 760));
        void fine(String what) => expect(tester.takeException(), isNull, reason: '$width $what');
        fine('today');
        await tester.scrollUntilVisible(find.text('امروز نمی‌تونم یا سختمه'), 200,
            scrollable: find.descendant(of: find.byType(TodayScreen), matching: find.byType(Scrollable)).first);
        await tester.ensureVisible(find.text('امروز نمی‌تونم یا سختمه'));
        await settle(tester);
        await tester.tap(find.text('امروز نمی‌تونم یا سختمه'));
        await settle(tester);
        fine('hard day');
        await tester.ensureVisible(find.text('ببرش به یک روز دیگر'));
        await tester.tap(find.text('ببرش به یک روز دیگر'));
        await settle(tester);
        fine('move');
        await back(tester);
        for (final parked in [false, true]) {
          for (final (name, go) in [
            ('today', fit.goHome), ('training', fit.goTraining), ('food', fit.goFood), ('me', fit.goSettings),
            ('progress', fit.goProgress), ('exercises', fit.goExercises), ('week', () => fit.goCoachPage('week')),
          ]) {
            go();
            await settle(tester);
            fine('$name, open workout: $parked');
            if (const {'today', 'training'}.contains(name)) {
              await tester.drag(find.byKey(PageStorageKey(name)), const Offset(0, -3000));
              await settle(tester);
              fine('$name below');
            }
          }
          if (parked) break;
          fit.goHome();
          fit.startRoutine(fit.nextUpToday!);
          await settle(tester);
          await back(tester);
          fine('back sheet');
          await tester.tap(find.text(t.stepOutOfWorkout));
          await settle(tester);
        }
        expect(fit.sessionParked, isTrue);
        await close(tester);
      });
    }
  });

  testWidgets('every page that is one link deeper can be tapped', (tester) async {
    final was = CoachApi.instance.fake!;
    CoachApi.instance.fake = (method, path, body) async => path.endsWith('memory')
        ? (200, {'profile': <String, dynamic>{}, 'facts': <dynamic>[]})
        : was(method, path, body);
    await open(tester, size: const Size(390, 6000));
    for (final (go, label, route) in [
      (() => fit.goCoachPage('board'), 'چالش‌ها', 'coach/challenges'),
      (() => fit.goCoachPage('body'), 'تست‌های دوره‌ای', 'coach/tests'),
      (() => fit.goCoachPage('body'), 'عکس‌ها', 'timeline'),
      (() => fit.goCoachPage('body'), 'اندازه‌ها', 'measures'),
      (() => fit.goCoachPage('report'), 'گزارش ماهانه و پرونده‌ی سلامت', 'coach/exports'),
      (() => fit.goCoachPage('profile'), 'حافظه‌ی مربی', 'coach/memory'),
      (fit.goRoutines, titleCase(t.aiRoutine), 'ai-plan'),
      (() => fit.pushRoute('preferences/training'), t.placesLabel, 'places'),
    ]) {
      fit.goSettings();
      go();
      await settle(tester);
      final from = fit.route;
      expect(find.text(label), findsWidgets, reason: '$label on $from');
      await tester.tap(find.text(label).first);
      await settle(tester);
      expect(fit.route, route, reason: label);
      expect(tester.takeException(), isNull, reason: label);
      await back(tester);
      expect(fit.route, from, reason: label);
    }
    await close(tester);
  });

  group('found by the second look', () {
    testWidgets('an error of one page does not follow to the next ones', (tester) async {
      await open(tester);
      fit.goCoachPage('report');
      await settle(tester);
      coach
        ..error = 'گزارش ساخته نشد'
        ..clearErrorLater();
      await settle(tester);
      expect(find.text('گزارش ساخته نشد'), findsOneWidget);
      fit.goCoachPage('exports');
      await settle(tester);
      expect(find.text('گزارش ساخته نشد'), findsNothing);
      coach
        ..error = 'گزارش ساخته نشد'
        ..clearErrorLater();
      fit.goHome();
      await settle(tester);
      expect(coach.error, isNull);
      expect(find.text('گزارش ساخته نشد'), findsNothing);
      await close(tester);
    });

    test('a phone that keeps nothing says so only when the server is not getting it either', () {
      SyncNote? note({required bool online, bool signIn = false, bool refused = false}) =>
          syncNote(online: online, unsent: true, phoneSaveFailed: true, needsSignIn: signIn, refused: refused);
      expect(note(online: true), isNull, reason: 'every set is on its way for a moment');
      expect(note(online: false), SyncNote.notSaved);
      expect(note(online: true, signIn: true), SyncNote.notSaved);
      expect(note(online: true, refused: true), SyncNote.notSaved);
    });

    test('two snacks with the same food are two snacks', () {
      Map<String, dynamic> snack(String time) => {
            'slot': 'snack',
            'time': time,
            'items': [
              {'name_fa': 'سیب', 'grams': 100, 'kcal': 50, 'protein': 0, 'carbs': 12, 'fat': 0},
            ],
          };
      coach.meals = {
        'week': {
          'days': [
            {'weekday': _wd, 'meals': [snack('10:00'), snack('17:00')]},
          ],
        },
      };
      fit.mirrorCoachMenu(coachMealPlans(coach.meals['week'] as Map<String, dynamic>));
      final day = todayDate();
      final now = DateTime.now(), minute = now.hour * 60 + now.minute;
      final first = fit.logEntriesOn(day, nextMeal(now)!.items, Meal.snacks);
      expect(nextMeal(now), isNotNull, reason: 'one is left');
      // The one nearest to the time it was eaten is done.
      if (minute > 17 * 60) expect(nextMeal(day.add(const Duration(hours: 10)))?.items.single.name, 'سیب');
      fit.logEntriesOn(day, nextMeal(now)!.items, Meal.snacks);
      expect(nextMeal(now), isNull);
      fit.removeEntry(first.single.id);
      expect(nextMeal(now), isNotNull);
    });

    test('the readiness of yesterday is not shown as the one of today', () {
      addTearDown(() => dayCutoffHour = 0);
      dayCutoffHour = DateTime.now().hour + 1;
      coach.readiness = {'score': 80};
      expect(coach.readiness['score'], 80);
      dayCutoffHour = 0;
      expect(coach.readiness, isEmpty);
    });

    testWidgets('the first plan that is being written is not ordered again after reopening the app', (tester) async {
      (_status['plans'] as Map).clear();
      final asked = <String>[];
      final was = CoachApi.instance.fake!;
      final never = Completer<(int, Object?)>();
      CoachApi.instance.fake = (method, path, body) {
        if (method == 'POST') asked.add(path);
        return path.endsWith('plan/week') ? never.future : was(method, path, body);
      };
      await open(tester);
      await tester.tap(find.text('اولین برنامه را بساز'));
      await settle(tester);
      expect(asked.where((p) => p.endsWith('plan/week')), hasLength(1));
      // The app is closed and opened again while the server still writes.
      final again = CoachState.fresh();
      addTearDown(again.dispose);
      final loading = again.load();
      await settle(tester);
      await loading;
      expect(again.needsFirstPlan, isFalse);
      expect(again.buildingFirstPlan, isTrue);
      await again.buildFirstPlan();
      expect(asked.where((p) => p.endsWith('plan/week')), hasLength(1), reason: 'it would be paid twice');
      // It is finished: the plan appears by itself.
      (_status['plans'] as Map)['week'] = _week([_day(_wd)]);
      await tester.pump(const Duration(seconds: 31));
      await settle(tester);
      expect(again.week, isNotNull);
      expect(again.buildingFirstPlan, isFalse);
      expect(asked.where((p) => p.endsWith('meals/week')), hasLength(1), reason: 'the menu belongs to it');
      never.complete((200, {'plan': _week([_day(_wd)])}));
      await settle(tester);
      await close(tester);
    });

    testWidgets('a text typed to the coach is still there after a look at another page', (tester) async {
      await open(tester);
      coach.ask('درباره‌ی پا: ');
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'درباره‌ی پا: زانویم درد می‌کند');
      expect(openCoachLink('food'), isTrue);
      await settle(tester);
      fit.goCoachPage('chat');
      await settle(tester);
      expect(find.text('درباره‌ی پا: زانویم درد می‌کند'), findsOneWidget);
      // A prepared text nobody changed is not worth keeping: the next question would come after it.
      await tester.enterText(find.byType(TextField), '');
      fit.goHome();
      await settle(tester);
      coach.ask('درباره‌ی سینه: ');
      await settle(tester);
      fit.goHome();
      await settle(tester);
      coach.ask('درباره‌ی پشت: ');
      await settle(tester);
      expect(find.text('درباره‌ی پشت: '), findsOneWidget);
      fit.goHome();
      await settle(tester);
      await close(tester);
    });

    testWidgets('a session for a rest day can be asked for', (tester) async {
      (_status['plans'] as Map)['week'] = _week([_day(shiftDays(todayDate(), 1).weekday)]);
      final slots = <Object?>[];
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async {
        if (path.endsWith('plan/today')) {
          slots.add((body as Map)['slot']);
          return (200, {
            'today': {
              'date': '${todayDate()}'.substring(0, 10),
              'sessions': {
                'single': {'verdict': 'go', 'message_fa': '', 'day': _day(_wd, title: 'سبک')},
              },
            },
          });
        }
        return was(method, path, body);
      };
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      expect(find.text('جلسه‌ی دوم برای امروز'), findsNothing, reason: 'there is no first one');
      await tester.tap(find.text('یک تمرین برای امروز'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'نیم ساعت');
      await tester.tap(find.text('بفرست'));
      await settle(tester);
      expect(slots, ['single']);
      expect(find.text('سبک'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a session asked for a day whose own one was moved leaves the moved one alone', (tester) async {
      final slots = <Object?>[];
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async {
        if (path.endsWith('plan/today')) {
          final slot = '${(body as Map)['slot']}';
          slots.add(slot);
          return (200, {
            'today': {
              'date': '${todayDate()}'.substring(0, 10),
              'sessions': {
                slot: {'verdict': 'go', 'message_fa': '', 'day': _day(_wd, slot: slot, title: 'سبک')..['routine_name'] = 'Light'},
              },
            },
          });
        }
        return was(method, path, body);
      };
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      final id = coachRoutineId(_wd, 'single'), tomorrow = shiftDays(todayDate(), 1);
      fit.moveRoutineDay(id, todayDate(), tomorrow);
      final moved = jsonEncode(fit.routineById(id)!.toJson());
      await settle(tester);
      await tester.tap(find.text('یک تمرین برای امروز'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'نیم ساعت');
      await tester.tap(find.text('بفرست'));
      await settle(tester);
      expect(slots, hasLength(1));
      expect(jsonEncode(fit.routineById(id)!.toJson()), moved);
      expect(fit.routinesOn(tomorrow).map((r) => r.id), [id]);
      expect(fit.routinesOn(todayDate()).map((r) => r.id), [coachRoutineId(_wd, 'pm')]);
      await close(tester);
    });

    testWidgets('«تمرین» and «امروز» tell when the coach could not change the session', (tester) async {
      final answer = Completer<(int, Object?)>();
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake =
          (method, path, body) => path.endsWith('plan/today') ? answer.future : was(method, path, body);
      fit.setNutritionGoals(fit.activeGoals);
      ((_status['plans'] as Map)['week'] as Map)['nutrition'] = {
        'kcal': 2750, 'protein_g': 170, 'carbs_g': 300, 'fat_g': 80, 'water_ml': 3000,
      };
      fit.goTraining();
      await open(tester, size: const Size(390, 2400));
      final asked = coach.adjustToday(note: 'سبک‌تر');
      await settle(tester);
      expect(find.textContaining('مربی دارد'), findsOneWidget);
      answer.complete((500, {'message': 'نشد'}));
      await settle(tester);
      await asked;
      final why = coach.error!;
      expect(find.text(why), findsOneWidget);
      fit.goHome();
      await settle(tester);
      expect(coach.goalProposal, isNotNull);
      expect(find.text(why), findsOneWidget);
      await close(tester);
    });

    testWidgets('a first plan whose answer got lost is not ordered twice', (tester) async {
      (_status['plans'] as Map).clear();
      var orders = 0;
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async {
        if (!path.endsWith('plan/week')) return was(method, path, body);
        orders++;
        return (0, null);
      };
      await open(tester);
      await tester.tap(find.text('اولین برنامه را بساز'));
      await settle(tester);
      expect(orders, 1);
      if (coach.needsFirstPlan) await tester.tap(find.text('اولین برنامه را بساز'));
      await settle(tester);
      expect(orders, 1, reason: 'the server can still be writing it');
      expect(coach.buildingFirstPlan, isTrue);
      await tester.pump(const Duration(seconds: 31));
      await settle(tester);
      expect(orders, 1);
      (_status['plans'] as Map)['week'] = _week([_day(_wd)]);
      await tester.pump(const Duration(seconds: 31));
      await settle(tester);
      expect(coach.week, isNotNull);
      expect(coach.buildingFirstPlan, isFalse);
      await close(tester);
    });

    testWidgets('unsaved words on the health and the profile page survive a tap on the bar', (tester) async {
      final was = CoachApi.instance.fake!;
      CoachApi.instance.fake = (method, path, body) async {
        if (path.endsWith('memory')) return (200, {'profile': {'سن': '30'}, 'facts': <dynamic>[]});
        if (path.endsWith('health')) return (200, {'history': 'قدیمی', 'medication': '', 'allergies': '', 'blood': <dynamic>[]});
        return was(method, path, body);
      };
      await open(tester, size: const Size(390, 2400));
      Future<void> away() async {
        await tester.tap(find.descendant(of: find.byType(CoachBar), matching: find.text('غذا')));
        await settle(tester);
        expect(fit.route, 'nutrition');
      }

      fit.goCoachPage('health');
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'قدیمی'), 'قدیمی، زانو');
      await away();
      fit.goCoachPage('health');
      await settle(tester);
      expect(find.text('قدیمی، زانو'), findsOneWidget);

      fit.goCoachPage('profile');
      await settle(tester);
      await tester.tap(find.text('مشخصات'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, '30'), '31');
      await away();
      fit.goCoachPage('profile');
      await settle(tester);
      await tester.tap(find.text('مشخصات'));
      await settle(tester);
      expect(find.text('31'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, '31'), '30');
      await tester.pump();
      await away();
      await close(tester);
    });

    test('a link does not close a note that is being written', () {
      fit.pushRoute('note-edit');
      expect(openCoachLink('food'), isFalse);
      expect(fit.route, 'note-edit');
    });

    testWidgets('a question of the coach comes before the line about the cap', (tester) async {
      const ask = 'مربی برای هدف غذای روزانه‌ات عدد تازه‌ای دارد.';
      _status['usage'] = {'blocked': 'budget', 'message': 'سقف این ماه پر شده.'};
      await open(tester);
      expect(find.text('سقف این ماه پر شده.'), findsOneWidget);
      expect(find.text(ask), findsNothing);
      fit.setNutritionGoals(fit.activeGoals);
      ((_status['plans'] as Map)['week'] as Map)['nutrition'] = {
        'kcal': 2750, 'protein_g': 170, 'carbs_g': 300, 'fat_g': 80, 'water_ml': 3000,
      };
      await tester.runAsync(coach.load);
      await settle(tester);
      expect(coach.goalProposal, isNotNull);
      expect(find.text(ask), findsOneWidget);
      await close(tester);
    });

    testWidgets('a link opens under a sheet and keeps what is typed in it', (tester) async {
      await open(tester);
      unawaited(showCheckinSheet(tester.element(find.byType(TodayScreen)), short: true));
      await settle(tester);
      expect(openCoachLink('food'), isTrue);
      await settle(tester);
      expect(find.text('ثبت'), findsWidgets);
      await back(tester);
      expect(fit.route, 'nutrition');
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('leaving the summary by the sidebar keeps the workout, once', (tester) async {
      DesktopScope.forceWide = true;
      fit.gamification = false;
      await open(tester, size: const Size(1600, 1200));
      final r = fit.nextUpToday!;
      fit.startRoutine(r);
      await settle(tester);
      fit.toggleSet(0, 0);
      fit.finishSession();
      await settle(tester);
      expect(fit.isSessionComplete, isTrue);
      expect(fit.sessions, hasLength(1));
      await tester.tap(find.text('غذا').first);
      await settle(tester);
      expect(fit.route, 'nutrition');
      fit.goHome();
      await settle(tester);
      expect(currentStep, NowStep.done);
      expect(fit.sessions, hasLength(1));
      expect(coach.week, isNotNull);
      coach.syncPlan();
      await settle(tester);
      expect(fit.sessions, hasLength(1));
      await close(tester);
    });

    testWidgets('an open workout is still there after closing the app', (tester) async {
      await open(tester);
      await tester.tap(play);
      await settle(tester);
      fit.toggleSet(0, 0);
      fit.parkSession();
      final before = jsonEncode(fit.session!.toJson()['ex']);
      final kept = jsonDecode(jsonEncode(fit.toJson())) as Map<String, dynamic>;
      expect(kept['live'], isNotNull);
      fit.saveAndExit();
      fit.persistNow();
      await Store.instance.save(kept);
      fit.loadFromStore();
      expect(jsonEncode(fit.session!.toJson()['ex']), before);
      expect(fit.sessionOpen, isTrue);
      await close(tester);
    });

    testWidgets('the same session everywhere on a day with two', (tester) async {
      (_status['plans'] as Map)['week'] =
          _week([_day(_wd, slot: 'am', title: 'هوازی'), _day(_wd, slot: 'pm', title: 'سینه')]);
      await open(tester, size: const Size(390, 2400));
      final am = coachRoutineId(_wd, 'am'), pm = coachRoutineId(_wd, 'pm');
      final day = todayDate();
      String? at(int hour) => fit.nextUpAt(day.add(Duration(hours: hour)))?.id;
      expect((at(9), at(18)), (am, pm));
      Future<void> same() async {
        fit.goHome();
        await settle(tester);
        final next = fit.nextUpToday!;
        expect(sessionsLeft.first.id, next.id);
        expect(find.text(sessionTitle(next)), findsOneWidget);
        fit.goTraining();
        await settle(tester);
        expect(find.text(sessionTitle(next)), findsOneWidget);
        await tester.tap(play);
        await settle(tester);
        expect(fit.session!.routineId, next.id);
        fit.saveAndExit();
        await settle(tester);
      }

      await same();
      done(fit.routineById(am)!);
      expect((at(9), at(18)), (pm, pm));
      await same();
      fit.sessions.clear();
      done(fit.routineById(pm)!);
      expect((at(9), at(18)), (am, am));
      await same();
      done(fit.routineById(am)!);
      expect(currentStep, NowStep.done);
      await close(tester);
    });
  });
}

/// The phone's storage is full and the server is away.
class _FullPhone extends Fake implements SyncEngine {
  @override
  bool phoneSaveFailed = false;
  @override
  bool available = true;
  @override
  bool online = false;
  @override
  bool needsSignIn = false;
  @override
  bool refused = false;
  @override
  bool get unsent => true;
  @override
  int get unsentFiles => 0;
  @override
  bool get offline => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

final _menu = <String, dynamic>{
  'week': {
    'days': [
      {
        'weekday': _wd,
        'meals': [
          for (final (slot, time, name) in const [
            ('snack', '10:00', 'سیب'),
            ('lunch', '13:30', 'جوجه با برنج'),
            ('snack', '17:00', 'ماست'),
            ('dinner', '20:30', 'سوپ'),
          ])
            {
              'slot': slot,
              'time': time,
              'items': [
                {'name_fa': name, 'grams': 100, 'kcal': 200, 'protein': 10, 'carbs': 20, 'fat': 5},
              ],
            },
        ],
      },
    ],
  },
};
