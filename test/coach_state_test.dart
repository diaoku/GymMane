import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/nutrition.dart';
import 'package:gymmane/services/coach_api.dart';
import 'package:gymmane/services/coach_food.dart';
import 'package:gymmane/services/coach_menu.dart';
import 'package:gymmane/services/fa_number.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/state/coach_state.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _key(DateTime d) => d.toIso8601String().substring(0, 10);

Map<String, dynamic> _ex(String name, {double kg = 60}) => {
      'name': name,
      'name_fa': 'حرکت',
      'muscle': 'quads',
      'sets': [
        for (var i = 0; i < 3; i++) {'reps': 8, 'reps_max': 10, 'weight_kg': kg, 'rpe': 8, 'sec': 0, 'kind': 'normal'},
      ],
      'rest_sec': 120,
      'tempo': '',
      'cue_fa': '',
      'alt': '',
    };

Map<String, dynamic> _day(int weekday, {String slot = 'single', String name = 'Legs', bool rest = false, double kg = 60}) => {
      'weekday': weekday,
      'slot': slot,
      'title': name,
      'type': rest ? 'rest' : 'strength',
      'routine_name': name,
      'warmup_fa': '',
      'exercises': [if (!rest) _ex('Barbell Squat', kg: kg)],
      'cardio': const [],
    };

/// Trains every day but the day after tomorrow.
Map<String, dynamic> _week({int kcal = 2600, double kg = 60}) => {
      'summary_fa': 'هفته',
      'days': [
        for (var d = 1; d <= 7; d++) _day(d, rest: d == shiftDays(todayDate(), 2).weekday, kg: kg),
      ],
      'nutrition': {'kcal': kcal, 'protein_g': 170, 'carbs_g': 280, 'fat_g': 80, 'water_l': 3.5},
    };

Map<String, dynamic> _menu() => {
      'days': [
        for (var d = 1; d <= 7; d++)
          {
            'weekday': d,
            'meals': [
              for (final slot in ['breakfast', 'snack', 'lunch', 'pre_workout'])
                {
                  'slot': slot,
                  'items': [
                    {'name_fa': 'غذای $slot', 'grams': 200, 'kcal': 330, 'protein': 54, 'carbs': 4, 'fat': 10},
                  ],
                },
            ],
          },
      ],
    };

/// The parts of the server these tests need, with the same rules.
class _Server {
  final calls = <String>[];
  final bodies = <String, List<Object?>>{};

  /// Answers held back, by call.
  final gates = <String, Completer<void>>{};

  /// Answers that are read at once but arrive late, by call.
  final stale = <String, Completer<void>>{};

  /// Calls that fail, with their status.
  final broken = <String, int>{};

  bool onboarded = true;
  bool hasKey = true;
  Map<String, dynamic> plans = {};
  Map<String, dynamic> meals = {};
  Map<String, dynamic>? checkin;
  List<dynamic> gyms = [];
  Map<String, dynamic> habitDays = {};
  List<String> actions = [];
  List<dynamic> memory = [];
  List<dynamic> stored = [];
  double kg = 60;

  int count(String call) => calls.where((c) => c == call).length;

  Future<(int, Object?)> answer(String method, String path, Object? raw) async {
    final uri = Uri.parse(path);
    final call = '$method ${uri.path.replaceFirst('api/coach/', '')}';
    calls.add(call);
    (bodies[call] ??= []).add(raw);
    final body = raw is Map ? raw : const {};
    final gate = gates[call];
    if (gate != null) await gate.future;
    if (broken[call] case final status?) return (status, status == 0 ? null : {'error': 'x', 'message': 'نشد: $call'});
    final Object? out;
    switch (call) {
      case 'GET status':
        out = {
          'onboarded': onboarded,
          'person': 'سارا',
          'settings': {
            'provider': 'jarvis',
            'providers': {'jarvis': {'hasKey': hasKey}},
          },
          'checkin': checkin?['date'] == uri.queryParameters['date'] ? checkin : null,
          'plans': plans,
          'gyms': gyms,
          'readiness': {'score': 70},
        };
      case 'POST intake':
        onboarded = true;
        out = {'onboarded': true};
      case 'POST plan/week':
        plans = {...plans, 'week': _week(kg: kg), 'weekAt': DateTime.now().toUtc().toIso8601String()}..remove('today');
        out = {'plan': plans['week'], 'memory': memory};
      case 'POST plan/today':
        final day = DateTime.parse('${body['date']}').weekday;
        final before = plans['today'] is Map ? (plans['today'] as Map)['sessions'] as Map : const {};
        plans['today'] = {
          'date': body['date'],
          'sessions': {
            ...before,
            body['slot']: {'verdict': 'adjusted', 'day': _day(day, slot: '${body['slot']}', name: 'Adjusted ${body['slot']}')},
          },
        };
        out = {'today': plans['today'], 'memory': memory};
      case 'POST meals/week':
        meals = {'week': _menu()};
        out = {'meals': meals['week'], 'memory': memory};
      case 'GET meals':
        out = meals;
      case 'POST checkin':
        out = checkin = {...body};
      case 'GET habits':
        out = {'days': habitDays, 'methods': ['cold']};
      case 'POST habits/log':
        final day = {...(habitDays[body['date']] as Map? ?? const {})};
        for (final k in ['cig', 'caffeine']) {
          if (body[k] is num) day[k] = ((day[k] ?? 0) + body[k]).clamp(0, 200);
        }
        habitDays = {...habitDays, '${body['date']}': day};
        out = {'days': habitDays};
      case 'GET gyms':
        out = gyms;
      case 'PUT gyms':
        gyms = [
          for (final (i, g) in (raw as List).indexed)
            {'kind': 'gym', 'missing': [], 'extra': [], 'notes': '', ...(g as Map), 'id': g['id'] ?? 'new$i-${calls.length}'},
        ];
        out = gyms;
      case 'POST chat':
        out = {'reply_fa': 'باشه', 'actions': actions, 'memory': memory, 'threadId': body['threadId'] ?? 'newest', 'title': 'گفتگو'};
      case 'POST threads':
        out = {'id': 'fresh${count(call)}', 'title': 'گفتگوی جدید', 'messages': []};
      case 'GET threads/t1' || 'GET threads/fresh1':
        out = {'title': 'زانو', 'messages': [{'role': 'coach', 'text': 'قبلی'}, ...stored]};
      case 'GET threads' || 'GET stalls':
        out = const [];
      case 'POST calories/applied':
        (plans['calorieAdjust'] as Map)['applied'] = true;
        out = {'ok': true};
      default:
        out = call.startsWith('GET api/admin') ? null : const <String, dynamic>{};
    }
    // A real answer is new JSON every time.
    final text = jsonEncode(out);
    if (stale[call] case final wait?) await wait.future;
    return (out == null ? 403 : 200, jsonDecode(text));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;
  late CoachState coach;
  late DateTime today;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    Store.instance.setNote('coach_targets', '');
    Store.instance.setNote('coach_adjust', '');
    fit.resetAllData();
    fit.onboarded = true;
    fit.startCountdown = false;
    ServerLink.instance.available = true;
    today = todayDate();
    server = _Server();
    CoachApi.instance.fake = server.answer;
    coach = CoachState.fresh();
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
    CoachApi.instance.fake = null;
    fit.startCountdown = true;
    fit.resetAllData();
    ServerLink.instance.available = false;
  });

  List<String> on(DateTime d) => [for (final r in fit.routinesOn(d)) r.name];

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  /// How many times [job] changed the app's own data.
  Future<int> noise(Future<void> Function() job) async {
    var n = 0;
    void heard() => n++;
    fit.addListener(heard);
    await job();
    fit.removeListener(heard);
    return n;
  }

  group('numbers', () {
    test('typed on any keyboard', () {
      expect(parseFaNum('۸۰٫۵'), 80.5);
      expect(parseFaNum(' ٨٠,٥ '), 80.5);
      expect(parseFaNum('80.5'), 80.5);
      expect(parseFaNum('۸۰.'), 80);
      expect(parseFaNum('-۰٫۵'), -0.5);
      expect(parseFaNum('۵۰۰,۰۰۰'), 500000);
      expect(parseFaNum('۱٬۵۰۰٬۰۰۰'), 1500000);
      for (final bad in ['', '-', '.', '۸۰ کیلو', '1.2.3', 'NaN']) {
        expect(parseFaNum(bad), isNull, reason: bad);
      }
      expect(latinDigits('۱۲ ست ٣'), '12 ست 3');
    });
  });

  group('the questionnaire', () {
    const answers = {
      'answers': {'سن': '۳۱', 'وزن (کیلو)': '۸۰٫۵', 'قد (سانتی‌متر)': '۱۷۸', 'جنسیت': 'مرد'},
    };

    test('ends in a saved week, seven planned days and a menu, without any page', () async {
      server.onboarded = false;
      await coach.finishIntake(answers);
      expect(coach.error, isNull);
      expect(coach.onboarded, isTrue);
      expect(server.plans['week'], isNotNull);
      for (var i = 0; i < 7; i++) {
        expect(on(shiftDays(today, i)), i == 2 ? isEmpty : ['Legs'], reason: 'day $i');
        expect(fit.coachPlansOn(shiftDays(today, i)), isTrue);
        expect(fit.planOn(shiftDays(today, i))!.id, startsWith(NutritionState.coachPlanPrefix));
      }
      expect(fit.logRpe, isTrue);
      expect(fit.profile.age, 31);
      expect(fit.profile.heightCm, 178);
      expect(fit.latestBodyweightKg, 80.5);
      expect(fit.activeGoals.kcal, 2600, reason: 'nobody had set a goal before');
      expect(coach.buildingFirstPlan, isFalse);
      expect(coach.needsFirstPlan, isFalse);

      fit.setEffortMode('');
      await coach.load();
      expect(fit.logRpe, isFalse, reason: 'it stays off once the person switches it off');
    });

    test('an answer from before it was saved does not bring it back', () async {
      server
        ..onboarded = false
        ..gates['GET status'] = Completer();
      final old = coach.load();
      await settle();
      final done = coach.finishIntake(answers);
      await settle();
      server.gates.remove('GET status')!.complete();
      await Future.wait([old, done]);
      expect(coach.onboarded, isTrue);
      expect(server.count('POST plan/week'), 1);
      expect(server.count('POST meals/week'), 1);
    });

    test('waits for a key and goes on when there is one', () async {
      server.hasKey = false;
      await coach.finishIntake(answers);
      expect(coach.firstPlanNeedsKey, isTrue);
      expect(server.count('POST plan/week'), 0);
      server.hasKey = true;
      await coach.load();
      expect(coach.firstPlanNeedsKey, isFalse);
      expect(coach.needsFirstPlan, isTrue);
      await coach.buildFirstPlan();
      expect(coach.needsFirstPlan, isFalse);
      expect(coach.hasMenu, isTrue);
    });

    test('a failed week keeps its error, and a second try pays only for what is missing', () async {
      server.broken['POST plan/week'] = 502;
      await coach.finishIntake(answers);
      expect(coach.error, contains('plan/week'));
      expect(server.count('POST meals/week'), 0);
      expect(coach.needsFirstPlan, isTrue);
      server.broken.clear();
      server.broken['POST meals/week'] = 502;
      await coach.buildFirstPlan();
      expect(coach.error, contains('meals/week'));
      server.broken.clear();
      await coach.buildFirstPlan();
      expect(server.count('POST plan/week'), 2);
      expect(server.count('POST meals/week'), 2);
      expect(coach.hasMenu, isTrue);
    });

    test('a week finished while the phone was offline is not ordered again', () async {
      server.broken['POST plan/week'] = 0;
      await coach.finishIntake(answers);
      expect(coach.needsFirstPlan, isTrue);
      server
        ..broken.clear()
        ..plans = {'week': _week(), 'weekAt': DateTime.now().toUtc().toIso8601String()};
      await coach.buildFirstPlan();
      expect(server.count('POST plan/week'), 1);
      expect(on(today), ['Legs']);
      expect(coach.hasMenu, isTrue);
    });

    test('the weight the form was filled with is not a new one', () async {
      fit.setBodyweightOn(shiftDays(today, -30), 80.25);
      await coach.finishIntake({
        'answers': {'وزن (کیلو)': '80.3'},
      });
      expect(fit.bodyweight.map((e) => e.kg), [80.25]);
    });

    test('another job that fails meanwhile does not stop the first plan', () async {
      server
        ..broken['GET board'] = 500
        ..gates['GET status'] = Completer();
      final done = coach.finishIntake(answers);
      await settle();
      await coach.loadBoard();
      expect(coach.error, isNotNull);
      server.gates.remove('GET status')!.complete();
      await done;
      expect(coach.week, isNotNull);
    });

    test('answers that could not be saved build nothing', () async {
      server
        ..onboarded = false
        ..broken['POST intake'] = 500;
      await coach.finishIntake(answers);
      expect(coach.error, contains('intake'));
      expect(server.calls, ['POST intake']);
      expect(fit.logRpe, isFalse);
    });
  });

  group('loading', () {
    setUp(() {
      server
        ..plans = {'week': _week(), 'weekAt': '2026-01-01T00:00:00Z'}
        ..meals = {'week': _menu()}
        ..gyms = [
          {'id': 'g1', 'name': 'باشگاه', 'kind': 'gym', 'missing': ['هک اسکات'], 'extra': [], 'notes': 'شلوغ'},
        ];
    });

    test('twice in a row saves the app only once', () async {
      fit.addPlace('Home', equipment: {'Bodyweight', 'Dumbbell'});
      await coach.load();
      expect(on(today), ['Legs']);
      expect(fit.planOn(today), isNotNull);
      final before = jsonEncode(fit.toJson());
      expect(await noise(coach.load), 0);
      expect(jsonEncode(fit.toJson()), before);
      expect(server.count('PUT gyms'), 1);
    });

    test('one part that fails does not stop the others', () async {
      server.broken['GET meals'] = 500;
      server.broken['GET stalls'] = 0;
      await coach.load();
      expect(coach.loaded, isTrue);
      expect(coach.error, isNull);
      expect(on(today), ['Legs']);
      expect(fit.places, hasLength(1));
    });

    test('only when it is old or the day changed', () async {
      await coach.refresh();
      await coach.refresh();
      expect(server.count('GET status'), 1);
      coach.loadedAt = DateTime.now().subtract(const Duration(minutes: 11));
      await coach.refresh();
      expect(server.count('GET status'), 2);
      coach.loadedDay = _key(shiftDays(today, -1));
      await coach.refresh();
      expect(server.count('GET status'), 3);
      coach.loadedAt = DateTime.now().subtract(const Duration(hours: 1));
      server.broken['GET status'] = 0;
      await coach.refresh();
      expect(coach.error, isNull, reason: 'a silent refresh does not complain');
    });

    test('a menu that arrives while something else is saved is kept', () async {
      server.stale['GET meals'] = Completer();
      final done = coach.load();
      await settle();
      await coach.saveCheckin({'energy': 5});
      server.stale.remove('GET meals')!.complete();
      await done;
      expect(coach.hasMenu, isTrue);
    });

    test('after midnight it is still the evening of the same day', () {
      final before = dayCutoffHour;
      addTearDown(() => dayCutoffHour = before);
      dayCutoffHour = 4;
      expect(CoachState.slotAt(DateTime(2026, 1, 1, 1)), 'pm');
      expect(CoachState.slotAt(DateTime(2026, 1, 1, 5)), 'am');
      expect(CoachState.slotAt(DateTime(2026, 1, 1, 15)), 'pm');
      dayCutoffHour = 0;
      expect(CoachState.slotAt(DateTime(2026, 1, 1, 1)), 'am');
    });

    test('nothing planned leaves the own week alone', () async {
      server.plans = {};
      final id = fit.createRoutine('Mine');
      fit.toggleRoutineExercise(id, fit.allExercises.first.id);
      fit.setDayRoutines(today, [id]);
      await coach.load();
      expect(on(today), ['Mine']);
      expect(fit.coachDays, isEmpty);
    });
  });

  group("today's sessions", () {
    test('adjusting the first one after adding an evening one keeps two sessions', () async {
      server.plans = {'week': _week()};
      await coach.load();
      await coach.adjustToday(forceSlot: 'pm');
      expect(on(today), ['Legs', 'Adjusted pm (عصر)']);
      coach.pickSlot('am');
      expect(coach.plannedToday!['title'], 'Legs');
      await coach.adjustToday();
      expect((server.bodies['POST plan/today']!.last as Map)['slot'], 'single');
      expect((server.bodies['POST plan/today']!.last as Map)['date'], _key(today));
      expect(on(today), ['Adjusted single', 'Adjusted pm (عصر)']);
      expect((coach.today!['day'] as Map)['title'], 'Adjusted single');
    });

    test('a check-in changed while the session is being adjusted counts', () async {
      server.plans = {'week': _week()};
      await coach.load();
      server.gates['POST plan/today'] = Completer();
      await coach.saveCheckin({'energy': 5});
      final first = coach.adjustToday();
      await settle();
      final again = coach.adjustToday();
      await coach.saveCheckin({'energy': 5, 'pain': [{'area': 'knee_l', 'level': 6}]});
      final second = coach.adjustToday(note: 'زانوم');
      await settle();
      expect(server.count('POST plan/today'), 1);
      server.gates.remove('POST plan/today')!.complete();
      await Future.wait([first, again, second]);
      await settle();
      expect(server.count('POST plan/today'), 2, reason: 'once more for the pain, not for the double tap');
      expect((server.bodies['POST plan/today']!.last as Map)['note'], 'زانوم');
      expect(coach.busy, isEmpty);
    });

    test('words of the adjustment that is running still count in the next one', () async {
      server.plans = {'week': _week()};
      await coach.load();
      server.gates['POST plan/today'] = Completer();
      final first = coach.adjustToday(note: 'فقط ۲۰ دقیقه');
      await settle();
      await coach.saveCheckin({'energy': 3});
      await coach.adjustToday();
      server.gates.remove('POST plan/today')!.complete();
      await first;
      expect((server.bodies['POST plan/today']!.last as Map)['note'], 'فقط ۲۰ دقیقه');
    });

    test('a verdict of rest takes the session away', () async {
      server.plans = {
        'week': _week(),
        'today': {
          'date': _key(today),
          'sessions': {
            'single': {'verdict': 'rest', 'day': _day(today.weekday)},
          },
        },
      };
      await coach.load();
      expect(on(today), isEmpty);
      expect(on(shiftDays(today, 1)), ['Legs']);
    });

    test("yesterday's decision does not count today", () async {
      server.plans = {
        'week': _week(),
        'today': {
          'date': _key(shiftDays(today, -1)),
          'sessions': {
            'single': {'verdict': 'adjusted', 'day': _day(today.weekday, name: 'Old')},
          },
        },
      };
      await coach.load();
      expect(on(today), ['Legs']);
    });

    test('a new week waits for the open workout and its summary, then replaces moved days too', () async {
      server.plans = {'week': _week()};
      await coach.load();
      final tomorrow = shiftDays(today, 1);
      fit.setDayRoutines(tomorrow, const []);
      await coach.load();
      expect(on(tomorrow), isEmpty, reason: 'moved by hand');
      fit.startRoutine(fit.todayRoutine!);
      server.kg = 90;
      await coach.newWeek();
      expect(on(tomorrow), ['Legs']);
      fit.setDayRoutines(tomorrow, const []);
      double planned() => fit.routineById(coachRoutineId(today.weekday, 'single'))!.plan.values.first.first.weightKg!;
      expect(planned(), 60, reason: 'the workout is open');
      fit.finishSession();
      await settle();
      expect(planned(), 60, reason: 'the summary compares with it');
      fit.saveAndExit();
      await settle();
      expect(planned(), 90);
      expect(on(tomorrow), isEmpty, reason: 'moved after the new week, so it stays');
    });
  });

  group('check-in', () {
    test("yesterday's is not today's", () async {
      coach.checkin = {'date': _key(shiftDays(today, -1)), 'gymId': 'g1'};
      expect(coach.checkedInToday, isFalse);
      expect(coach.checkin, isNull);
      expect(coach.todayGymId, isNull);
      coach.checkin = {'date': _key(today)};
      expect(coach.checkedInToday, isTrue);
    });

    test('a second one the same day leaves one body weight', () async {
      await coach.saveCheckin({'weight': 80.4, 'energy': 6});
      await coach.saveCheckin({'weight': 80.1, 'energy': 7});
      expect(fit.bodyweight.map((e) => e.kg), [80.1]);
      await coach.saveCheckin({'energy': 8});
      expect(server.checkin!['weight'], 80.1, reason: 'the server replaces the whole entry');
      expect(server.checkin!['date'], _key(today));
      expect(coach.readiness['score'], 70);
      expect(coach.error, isNull);
    });

    test('the weight the form was filled with is not a new one', () async {
      fit.setBodyweightOn(shiftDays(today, -3), 80.25);
      await coach.saveCheckin({'weight': 80.3});
      expect(server.checkin!.containsKey('weight'), isFalse);
      expect(fit.bodyweight, hasLength(1));
      await coach.saveCheckin({'weight': 80.3}, weighed: true);
      expect(server.checkin!['weight'], 80.3);
      expect(fit.bodyweight, hasLength(2));
      await coach.saveCheckin({'weight': 80.35}, weighed: true);
      expect(server.checkin!['weight'], 80.35, reason: 'a small correction');
      expect(fit.bodyweight.last.kg, 80.35);
    });
  });

  test('a failure elsewhere does not make a saved check-in look failed', () async {
    server
      ..broken['GET board'] = 500
      ..gates['GET status'] = Completer();
    final saved = coach.saveCheckin({'energy': 5});
    await settle();
    await coach.loadBoard();
    server.gates.remove('GET status')!.complete();
    expect(await saved, isTrue);
    server.broken['POST checkin'] = 500;
    expect(await coach.saveCheckin({'energy': 6}), isFalse);
  });

  group('habits', () {
    num cig() => ((coach.habits['days'] as Map?)?[_key(todayDate())] as Map?)?['cig'] as num? ?? 0;

    test('two fast taps count two', () async {
      await coach.loadHabits();
      server.gates['POST habits/log'] = Completer();
      final a = coach.logHabit({'cig': 1});
      expect(cig(), 1, reason: 'at once');
      final b = coach.logHabit({'cig': 1});
      expect(cig(), 2);
      await settle();
      expect(server.count('POST habits/log'), 1, reason: 'one after another');
      await coach.loadHabits();
      expect(cig(), 2, reason: 'an answer without the taps does not drop them');
      server.gates.remove('POST habits/log')!.complete();
      await Future.wait([a, b]);
      expect(cig(), 2);
      expect((server.habitDays[_key(today)] as Map)['cig'], 2);
      expect(coach.habits['methods'], ['cold']);
      await coach.logHabit({'cig': -1});
      expect(cig(), 1);
    });

    test('a count that was read before a tap does not undo it', () async {
      server.stale['GET habits'] = Completer();
      final read = coach.loadHabits();
      await settle();
      await coach.logHabit({'cig': 1});
      server.stale.remove('GET habits')!.complete();
      await read;
      expect(cig(), 1);
    });

    test('a tap that could not be saved is taken back and reported', () async {
      server.broken['POST habits/log'] = 500;
      await coach.logHabit({'cig': 1});
      expect(cig(), 0);
      expect(coach.error, contains('habits/log'));
    });
  });

  group('calories', () {
    Map<String, dynamic> corrected() => {
          'week': _week(kcal: 2400),
          'weekAt': '2026-12-01T00:00:00Z',
          'calorieAdjust': {
            'at': '2026-12-10T00:00:00Z',
            'rate': 0.3,
            'wanted': -0.5,
            'from': 2600,
            'to': 2400,
            'carbs': 245,
            'fat': 73,
            'reason_fa': 'x',
          },
        };

    test('a correction asks first and stays as it was after a no', () async {
      fit.setNutritionGoals(const NutritionGoals(kcal: 2600));
      server
        ..plans = corrected()
        ..meals = {'week': _menu()};
      await coach.load();
      expect(fit.activeGoals.kcal, 2600);
      expect(coach.calorieNote, isNull);
      final p = coach.goalProposal!;
      expect((p.from.kcal, p.to.kcal, p.to.carbs, p.to.fat), (2600, 2400, 245, 73));
      expect(p.reason, contains('۰٫۳ کیلو افزایش'));
      expect(p.reason, contains('۰٫۵ کیلو کاهش'));
      await coach.declineGoals();
      expect(coach.goalProposal, isNull);
      await coach.load();
      expect(coach.goalProposal, isNull);
      expect(fit.activeGoals.kcal, 2600);
      expect(coach.menuOutdated, isFalse);
    });

    test('it is not slipped in for someone without goals either', () async {
      server.plans = corrected();
      await coach.load();
      expect(fit.nutritionGoalsSet, isFalse);
      await coach.declineGoals();
      await coach.load();
      expect(fit.nutritionGoalsSet, isFalse);
    });

    test('a yes sets the goals and offers a new menu without writing one', () async {
      fit.setNutritionGoals(const NutritionGoals(kcal: 2600));
      server
        ..plans = corrected()
        ..meals = {'week': _menu()};
      await coach.load();
      await coach.acceptGoals();
      expect(fit.activeGoals.kcal, 2400);
      expect(server.count('POST calories/applied'), 1);
      expect(coach.menuOutdated, isTrue);
      expect(server.count('POST meals/week'), 0);
      await coach.newMeals();
      expect(coach.menuOutdated, isFalse);
    });

    test('a correction moves the own goal in its direction', () async {
      fit.setNutritionGoals(const NutritionGoals(kcal: 2000, carbs: 200, fat: 60));
      server.plans = corrected();
      await coach.load();
      final to = coach.goalProposal!.to;
      expect((to.kcal, to.carbs, to.fat), (1800, 165, 53));
    });

    test('an answer given without a connection is not asked again and reaches the server later', () async {
      fit.setNutritionGoals(const NutritionGoals(kcal: 2000));
      server
        ..plans = corrected()
        ..broken['POST calories/applied'] = 0;
      await coach.load();
      await coach.acceptGoals();
      expect(fit.activeGoals.kcal, 1800);
      await coach.load();
      expect(coach.goalProposal, isNull);
      server.broken.clear();
      await coach.load();
      await settle();
      expect((server.plans['calorieAdjust'] as Map)['applied'], isTrue);
      expect(fit.activeGoals.kcal, 1800);
    });

    test('the targets of a new week also ask when the person has goals', () async {
      fit.setNutritionGoals(const NutritionGoals(kcal: 2000));
      await coach.newWeek();
      expect(fit.activeGoals.kcal, 2000);
      expect(coach.goalProposal!.to.kcal, 2600);
      expect(coach.goalProposal!.to.waterMl, 3500);

      final reopened = CoachState.fresh();
      await reopened.load();
      expect(reopened.goalProposal!.to.kcal, 2600, reason: 'the question outlives a reload');
      await reopened.acceptGoals();
      expect(fit.activeGoals.kcal, 2600);
      fit.setNutritionGoals(const NutritionGoals(kcal: 2300));
      await reopened.load();
      expect(reopened.goalProposal, isNull, reason: 'answered; the later goal is the own choice');
    });

    test('a no to the targets of a week is asked only once', () async {
      fit.setNutritionGoals(const NutritionGoals(kcal: 2000));
      await coach.newWeek();
      await coach.declineGoals();
      final reopened = CoachState.fresh();
      await reopened.load();
      expect(reopened.goalProposal, isNull);
      expect(fit.activeGoals.kcal, 2000);
    });

    test('targets that were set by themselves are not asked about after an own change', () async {
      await coach.newWeek();
      expect(fit.activeGoals.kcal, 2600);
      fit.setNutritionGoals(const NutritionGoals(kcal: 2300));
      await coach.load();
      expect(coach.goalProposal, isNull);
    });
  });

  group('chat', () {
    test('the reply is there before the plans, and a new week comes before today', () async {
      server
        ..plans = {'week': _week()}
        ..actions = ['update_today', 'new_week', 'new_meals']
        ..gates['POST plan/week'] = Completer();
      await coach.load();
      final sent = coach.send('هفته را عوض کن');
      await settle();
      expect(coach.chat.map((m) => m['role']), ['me', 'coach']);
      expect(coach.busy, isNot(contains('chat')));
      expect(coach.chat.last['changed'], isNull);
      server.gates.remove('POST plan/week')!.complete();
      await sent;
      final order = server.calls.where((c) => c.startsWith('POST plan/') || c == 'POST meals/week');
      expect(order, ['POST plan/week', 'POST plan/today', 'POST meals/week']);
      expect(coach.chat.last['changed'], ['week', 'today', 'meals']);
      expect(on(today), ['Adjusted single']);
      expect(fit.planOn(today), isNotNull);
    });

    test('a plan that fails is not a failed message', () async {
      server
        ..actions = ['new_week', 'new_meals']
        ..broken['GET threads'] = 500
        ..broken['POST plan/week'] = 502;
      expect(await coach.send('سلام'), isNotNull);
      expect(coach.chat.first['failed'], isNull);
      expect(coach.chat.last['changed'], ['meals']);
      expect(coach.error, contains('plan/week'));
    });

    test('a failed message is sent again in place', () async {
      server.broken['POST chat'] = 0;
      expect(await coach.send('سلام', photos: ['a.jpg'], consent: true), isNull);
      expect(coach.chat.single['failed'], isTrue);
      server.broken.clear();
      await coach.resend(coach.chat.single);
      expect(coach.chat.map((m) => m['text']), ['سلام', 'باشه']);
      expect(coach.chat.first['failed'], isNull);
      expect((server.bodies['POST chat']!.last as Map)['photos'], ['a.jpg']);
      expect((server.bodies['POST chat']!.last as Map)['consent'], isTrue);
    });

    test('an answer does not land in another conversation', () async {
      server.gates['POST chat'] = Completer();
      final sent = coach.send('سلام');
      await settle();
      await coach.openThread(null);
      server.gates.remove('POST chat')!.complete();
      await sent;
      expect(coach.chat, isEmpty);
      expect(coach.threadId, isNull);
    });

    test('a new conversation does not continue an old one', () async {
      server.broken['POST chat'] = 0;
      await coach.send('سلام');
      expect((server.bodies['POST chat']!.single as Map)['threadId'], 'fresh1');
      server.broken.clear();
      await coach.resend(coach.chat.single);
      expect(coach.threadId, 'fresh1');
      expect(server.count('POST threads'), 1);
    });

    test('a conversation that could not be opened is not written into', () async {
      server.broken['GET threads/t1'] = 0;
      await coach.openThread('t1');
      expect(coach.threadId, isNull);
      server.broken.clear();
      await coach.openThread('t1');
      expect((coach.threadId, coach.threadTitle, coach.chat.length), ('t1', 'زانو', 1));
    });

    test('a message that failed after its conversation was left is still there', () async {
      await coach.openThread('t1');
      server
        ..broken['POST chat'] = 0
        ..gates['POST chat'] = Completer();
      final sent = coach.send('متن بلند');
      await settle();
      await coach.openThread(null);
      server.gates.remove('POST chat')!.complete();
      await sent;
      expect(coach.chat, isEmpty);
      for (var i = 0; i < 2; i++) {
        await coach.openThread('t1');
        expect(coach.chat.map((m) => m['text']), ['قبلی', 'متن بلند']);
        await coach.openThread(null);
      }
      await coach.openThread('t1');
      server.broken.clear();
      await coach.resend(coach.chat.last);
      expect(coach.chat.last['text'], 'باشه');
      await coach.openThread('t1');
      expect(coach.chat, hasLength(1));
    });

    test('a message the server stored before the connection broke is not shown as unsent', () async {
      await coach.openThread('t1');
      server.broken['POST chat'] = 0;
      await coach.send('متن بلند ');
      server.stored = [
        {'role': 'me', 'text': 'متن بلند'},
        {'role': 'coach', 'text': 'جواب'},
      ];
      await coach.openThread(null);
      await coach.openThread('t1');
      expect(coach.chat.map((m) => (m['text'], m['failed'])), [('قبلی', null), ('متن بلند', null), ('جواب', null)]);
    });

    test('a message written without any connection waits for the next conversation', () async {
      server
        ..broken['POST threads'] = 0
        ..broken['POST chat'] = 0;
      await coach.send('متن بلند');
      await coach.openThread(null);
      expect(coach.chat, isEmpty, reason: 'the list of conversations is shown');
      server.broken.clear();
      await coach.newThread();
      expect(coach.chat.single['text'], 'متن بلند');
      await coach.resend(coach.chat.single);
      expect(coach.chat.last['text'], 'باشه');
    });

    test('ask only fills the field', () async {
      coach.ask('این تمرین چطور بود؟');
      await settle();
      expect(coach.draft, 'این تمرین چطور بود؟');
      expect(fit.route, 'coach/chat');
      expect(server.calls, isEmpty);
    });
  });

  group('places', () {
    test('match by name, keep their gear and take what the coach knows', () async {
      final id = fit.addPlace('باشگاه', equipment: {'Machine', 'Barbell'});
      fit.setPlatePairs(id, 20, 2);
      fit.setActivePlace(id);
      server.gyms = [
        {'id': 'g1', 'name': 'باشگاه', 'kind': 'gym', 'missing': ['هک اسکات'], 'extra': ['سورتمه'], 'notes': 'شلوغ'},
        {'id': 'g2', 'name': 'خانه', 'kind': 'home', 'missing': [], 'extra': ['دمبل تا ۲۰ کیلو', 'کش'], 'notes': ''},
      ];
      await coach.load();
      expect(fit.places.map((p) => p.id), ['g1', 'g2']);
      expect(fit.activePlaceId, 'g1');
      expect(fit.places.first.equipment, {'Machine', 'Barbell'});
      expect(fit.places.first.plates, {20.0: 2});
      expect(fit.places.first.missing, ['هک اسکات']);
      expect(fit.places.first.notes, 'شلوغ');
      expect(fit.places.last.equipment, {'Bodyweight', 'Dumbbell', 'Band'});
      expect(server.count('PUT gyms'), 0);
    });

    test('an app place goes to the server once, and not as a full gym', () async {
      fit.addPlace('Home', equipment: {'Bodyweight', 'Dumbbell'});
      await coach.load();
      final sent = server.gyms.single as Map;
      expect((sent['id'], sent['kind'], '${sent['extra']}'), (fit.places.single.id, 'home', '[Dumbbell]'));
      // Removed on the server: it stays in the app but is not sent back.
      server.gyms = [];
      await coach.load();
      expect(server.gyms, isEmpty);
      expect(fit.places, hasLength(1));
    });

    test('gym news in an answer reach the places', () async {
      await coach.load();
      server
        ..memory = [
          {'kind': 'gym', 'text': 'نو'},
        ]
        ..gyms = [
          {'id': 'g9', 'name': 'نو', 'kind': 'gym', 'missing': [], 'extra': [], 'notes': ''},
        ];
      await coach.send('باشگاه نو پیدا کردم');
      await settle();
      expect(coach.gyms.single['id'], 'g9');
      expect(fit.places.single.id, 'g9');
    });

    test('saving an old list keeps ids and the gyms added meanwhile', () async {
      await coach.load();
      final page = <Map<String, Object?>>[
        {'name': 'باشگاه', 'kind': 'gym'},
      ];
      await coach.saveGyms(page);
      final id = coach.gyms.single['id'];
      server.gyms.add({'id': 'g9', 'name': 'نو', 'kind': 'gym', 'missing': [], 'extra': [], 'notes': ''});
      await coach.saveGyms(page);
      expect(coach.gyms.map((g) => g['id']), [id, 'g9']);
      await coach.saveGyms([coach.gyms.first]);
      expect(coach.gyms.map((g) => g['id']), [id], reason: 'a gym the page knew and left out is removed');
    });
  });

  group('places, stale lists', () {
    Map<String, dynamic> gym(String id, String name) =>
        {'id': id, 'name': name, 'kind': 'gym', 'missing': [], 'extra': [], 'notes': ''};

    test('a new app place does not push an old list over the server', () async {
      server.gyms = [gym('g1', 'یک')];
      await coach.load();
      server.gyms.add(gym('g2', 'دو'));
      fit.addPlace('Home', equipment: {'Bodyweight'});
      await coach.mergePlaces();
      expect(server.gyms.map((g) => (g as Map)['id']), containsAll(['g1', 'g2']));
      expect(server.gyms, hasLength(3));
    });

    test('a gym that arrived while the page was open is not deleted by saving it', () async {
      server.gyms = [gym('g1', 'یک')];
      await coach.load();
      final page = [...coach.gyms];
      server.gyms.add(gym('g2', 'دو'));
      await coach.load();
      expect(await coach.saveGyms(page, known: {'g1'}), isTrue);
      expect(server.gyms.map((g) => (g as Map)['id']), ['g1', 'g2']);
    });

    test('a status read before the save does not bring the old list back', () async {
      server.gyms = [gym('g1', 'یک')];
      await coach.load();
      server.stale['GET status'] = Completer();
      final load = coach.load();
      await settle();
      await coach.saveGyms([gym('g1', 'یک'), gym('g3', 'سه')]);
      server.stale.remove('GET status')!.complete();
      await load;
      expect(coach.gyms.map((g) => g['id']), ['g1', 'g3']);
    });
  });

  group('the menu', () {
    test('has the slots of the app and is the same every time', () {
      final plans = coachMealPlans(_menu());
      expect(plans, hasLength(7));
      expect(plans.first.items.map((e) => e.meal.id), ['breakfast', 'snacks', 'lunch', 'pre_workout']);
      expect(plans.first.items.first.total.kcal, 330);
      expect(jsonEncode(coachMealPlans(_menu())), jsonEncode(plans));
      expect(coachMealPlans({'days': [1, {'weekday': 9}, {'weekday': 1, 'meals': [{'items': [{}]}]}]}), isEmpty);
    });

    test('a plate from a photo goes to today, also when another day is open', () async {
      fit.setNutritionDay(shiftDays(today, -1));
      final n = await logCoachFood({
        'items': [
          {'name': 'خوراک ناشناخته', 'grams': 200, 'kcal': 330, 'protein': 54, 'carbs': 4, 'fat': 10},
        ],
      });
      expect(n, 1);
      expect(fit.entriesOn(today), hasLength(1));
      expect(fit.entriesOn(shiftDays(today, -1)), isEmpty);
    });

    test('leaves the own meal plan of a day unless told to replace it', () async {
      fit.mealWeek[today.weekday] = fit.createMealPlan(name: 'Own').id;
      await coach.newMeals();
      expect(fit.planOn(today)!.name, 'Own');
      await coach.newMeals(replaceOwn: true);
      expect(fit.planOn(today)!.id, startsWith(NutritionState.coachPlanPrefix));
    });
  });
}
