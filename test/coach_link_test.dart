import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/models/exercise.dart';
import 'package:gymmane/models/place.dart';
import 'package:gymmane/models/progression.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/services/coach_plan.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Sessions = List<({String id, Map<String, dynamic> day})>;

Map<String, dynamic> _set({int reps = 0, int max = 0, double kg = 0, int sec = 0, String kind = 'normal'}) =>
    {'reps': reps, 'reps_max': max, 'weight_kg': kg, 'rpe': 8, 'sec': sec, 'kind': kind};

Map<String, dynamic> _ex(String name, List<Map<String, dynamic>> sets, {String alt = '', String muscle = 'quads'}) => {
      'name': name,
      'name_fa': 'حرکت',
      'muscle': muscle,
      'sets': sets,
      'rest_sec': 150,
      'tempo': '3-1-1',
      'cue_fa': 'آرام',
      'alt': alt,
    };

Map<String, dynamic> _day(DateTime d, String slot, List<Map<String, dynamic>> exercises, {String name = 'Legs'}) => {
      'weekday': d.weekday,
      'slot': slot,
      'title': name,
      'type': exercises.isEmpty ? 'rest' : 'strength',
      'routine_name': name,
      'warmup_fa': '۱۰ دقیقه دوچرخه',
      'exercises': exercises,
      'cardio': const [],
    };

({String id, Map<String, dynamic> day}) _session(DateTime d, String slot, List<Map<String, dynamic>> exercises,
        {String name = 'Legs'}) =>
    (id: coachRoutineId(d.weekday, slot), day: _day(d, slot, exercises, name: name));

List<Map<String, dynamic>> _squat([double kg = 60]) => [
      _ex('Barbell Squat', [
        _set(reps: 5, kind: 'warmup'),
        for (var i = 0; i < 3; i++) _set(reps: 8, max: 10, kg: kg),
      ], alt: 'Leg Press'),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DateTime today, tomorrow, after;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    fit.onboarded = true;
    fit.startCountdown = false;
    today = todayDate();
    tomorrow = shiftDays(today, 1);
    after = shiftDays(today, 2);
  });

  tearDown(() {
    if (fit.session != null) fit.saveAndExit();
    fit.setDeloadEvery(0);
    fit.startCountdown = true;
    fit.resetAllData();
  });

  List<String> on(DateTime d) => [for (final r in fit.routinesOn(d)) r.id];

  String own(String name) {
    final id = fit.createRoutine(name);
    fit.toggleRoutineExercise(id, fit.allExercises.first.id);
    return id;
  }

  /// Runs [job] and returns how many times it told the screens or the home widgets.
  int noise(void Function() job) {
    var n = 0;
    void heard() => n++;
    fit.addListener(heard);
    fit.onWidgetsShouldUpdate = heard;
    job();
    fit.removeListener(heard);
    fit.onWidgetsShouldUpdate = null;
    return n;
  }

  Map<DateTime, _Sessions> week([double kg = 60]) => {
        today: [
          _session(today, 'am', [
            ..._squat(kg),
            _ex('Plank Hold Zzz', [_set(sec: 40), _set(sec: 40)], muscle: 'shoulders'),
            _ex('حرکت ناشناخته', [_set(reps: 12)], muscle: 'abdomen'),
          ]),
          _session(today, 'pm', [_ex('Qigong Drill', [_set(reps: 12)], muscle: 'shoulders')], name: 'Easy'),
        ],
        tomorrow: const [],
        after: [_session(after, 'single', _squat(kg))],
      };

  group('the dated plan', () {
    test('writing the same week twice changes nothing and saves nothing', () {
      expect(fit.writeCoachDays(week(), force: true), isTrue);
      final before = jsonEncode(fit.toJson());
      expect(noise(() => expect(fit.writeCoachDays(week()), isTrue)), 0);
      expect(noise(() => fit.writeCoachDays(week(), force: true)), 0);
      expect(jsonEncode(fit.toJson()), before);
      expect(fit.customExercises, hasLength(3), reason: 'the unknown exercises are made once');
    });

    test('it is still the same after a restart', () {
      fit.writeCoachDays(week(), force: true);
      fit.setRoutineColor(coachRoutineId(today.weekday, 'am'), 3);
      fit.persistNow();
      fit.loadFromStore();
      expect(noise(() => fit.writeCoachDays(week())), 0);
      expect(fit.routineById(coachRoutineId(today.weekday, 'am'))!.color, 3);
    });

    test('two sessions on a day come in the order am, pm', () {
      final s = week()[today]!;
      fit.writeCoachDays({today: s.reversed.toList()});
      expect(on(today), [coachRoutineId(today.weekday, 'am'), coachRoutineId(today.weekday, 'pm')]);
      expect(fit.todayRoutine!.id, coachRoutineId(today.weekday, 'am'));
    });

    test('adding an evening session keeps the first one', () {
      final first = _session(today, 'single', _squat());
      fit.writeCoachDays({today: [first]});
      fit.writeCoachDays({
        today: [first, _session(today, 'pm', _squat(40))],
      });
      expect(on(today), [first.id, coachRoutineId(today.weekday, 'pm')]);
      expect(fit.routineById(first.id)!.plan.values.first.last.weightKg, 60);
      expect(fit.routineById(coachRoutineId(today.weekday, 'pm'))!.plan.values.first.last.weightKg, 40);
    });

    test('a rest day is an empty list, also over the own week and with nothing planned after it', () {
      fit.assignRoutineToDay(today.weekday, own('Mine'));
      fit.writeCoachDays({today: const []});
      expect(fit.planMoves.values.single, isEmpty);
      expect(on(today), isEmpty);
      expect(fit.restingToday, isTrue);
      expect(fit.nextUpToday, isNull);
      fit.writeCoachDays({
        today: [_session(today, 'single', const [])],
      });
      expect(on(today), isEmpty, reason: 'a session without exercises is not planned');
    });

    test('a coach day wins over a rotation, other days stay in it', () {
      final mine = own('Mine');
      fit.toggleRotationRoutine(mine);
      fit.setRotation(true);
      fit.writeCoachDays({today: const [], tomorrow: [_session(tomorrow, 'single', _squat())]});
      expect(on(today), isEmpty);
      expect(fit.restOn(today), isTrue);
      expect(on(tomorrow), [coachRoutineId(tomorrow.weekday, 'single')]);
      expect(fit.restOn(tomorrow), isFalse);
      expect(on(after), [mine]);
    });

    test('a day moved by hand survives a sync and is replaced by a new week', () {
      final id = coachRoutineId(today.weekday, 'single');
      final days = {
        today: [_session(today, 'single', _squat())],
        tomorrow: <({String id, Map<String, dynamic> day})>[],
      };
      fit.writeCoachDays(days);
      expect(fit.movedOn(today), isFalse, reason: 'the coach itself moved nothing');
      fit.moveRoutineDay(id, today, tomorrow);
      expect((fit.movedOn(today), fit.movedOn(tomorrow)), (true, true));
      expect(noise(() => fit.writeCoachDays(days)), 0);
      expect([on(today), on(tomorrow)], [<String>[], [id]]);

      final evening = _session(today, 'pm', _squat(40));
      fit.writeCoachDays({
        ...days,
        today: [...days[today]!, evening],
      });
      expect(on(today), [evening.id], reason: 'only what is new for the day is added');

      fit.writeCoachDays(days, force: true);
      expect([on(today), on(tomorrow)], [[id], <String>[]]);
      expect(fit.movedOn(today), isFalse);
      expect(fit.routineById(evening.id)!.archived, isTrue);
      fit.writeCoachDays({
        ...days,
        today: [...days[today]!, evening],
      });
      expect(fit.routineById(evening.id)!.archived, isFalse);
      expect(on(today), [id, evening.id]);
    });

    test('going back to the plan gives the coach day back', () {
      final id = coachRoutineId(today.weekday, 'single');
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
      });
      final mine = own('Mine');
      fit.setDayRoutines(today, [mine, 'gone', mine]);
      expect([on(today), fit.movedOn(today)], [[mine], true]);
      fit.undoMoves(today);
      expect([on(today), fit.movedOn(today)], [[id], false]);
      expect(noise(() => fit.undoMoves(today)), 0);

      fit.setDayRoutines(tomorrow, [mine]);
      fit.undoMoves(tomorrow);
      expect(fit.planMoves.keys, hasLength(1), reason: 'a day without a coach goes back to the week');
    });

    test('a day the user planned before the coach came is kept', () {
      final mine = own('Mine');
      fit.setDayRoutines(today, [mine]);
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
      });
      expect(on(today), [mine, coachRoutineId(today.weekday, 'single')]);
    });

    test('the old copies are archived and leave the week', () {
      final old = own('Old');
      fit.setRoutineGroup(old, 'مربی · این هفته');
      fit.assignRoutineToDay(today.weekday, old);
      fit.setDayRoutines(today, [old]);
      fit.setDayRoutines(shiftDays(today, -1), [old]);
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
      });
      expect(fit.routineById(old)!.archived, isTrue);
      expect(fit.weeklyPlan, isEmpty);
      expect(on(today), [coachRoutineId(today.weekday, 'single')]);
      expect(on(shiftDays(today, -1)), [old], reason: 'days that are over stay as they were');
    });

    test('sessions that left the week are archived, copies the user made are not', () {
      fit.writeCoachDays(week(), force: true);
      final am = coachRoutineId(today.weekday, 'am');
      final copy = fit.duplicateRoutine(am);
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
        tomorrow: const [],
        after: const [],
      }, force: true);
      expect(fit.routineById(am)!.archived, isTrue);
      expect(fit.routineById(copy)!.archived, isFalse);
      expect([for (final r in fit.activeRoutines) r.id], unorderedEquals([copy, coachRoutineId(today.weekday, 'single')]));
    });

    test('coach days older than two weeks are dropped', () {
      fit.coachDays['2001-01-01'] = ['x'];
      fit.planMoves['2001-01-01'] = ['x'];
      fit.writeCoachDays({today: const []});
      expect([fit.coachDays.length, fit.planMoves.length], [1, 1]);
    });

    test('the group starts collapsed and stays the way the user leaves it', () {
      fit.writeCoachDays(week(), force: true);
      expect(fit.collapsedGroups, {kCoachGroup});
      fit.toggleGroupCollapsed(kCoachGroup);
      fit.writeCoachDays(week(80));
      expect(fit.collapsedGroups, isEmpty);
    });

    test('a backup keeps the coach days, and one without them still loads', () {
      fit.writeCoachDays(week(), force: true);
      final days = jsonEncode(fit.coachDays);
      final raw = fit.exportJson();
      fit.resetAllData();
      expect(fit.coachDays, isEmpty);
      expect(fit.importJson(raw), isTrue);
      expect(jsonEncode(fit.coachDays), days);
      expect(noise(() => fit.writeCoachDays(week())), 0);

      final older = (jsonDecode(raw) as Map<String, dynamic>)..remove('coachDays');
      (older['data'] as Map?)?.remove('coachDays');
      expect(fit.importJson(jsonEncode(older)), isTrue);
      expect(fit.coachDays, isEmpty);
      expect(on(today), hasLength(2));
      fit.writeCoachDays(week());
      expect(on(today), hasLength(2));
    });

    test('nothing to write leaves the own week alone', () {
      final old = own('Old');
      fit.setRoutineGroup(old, 'مربی · این هفته');
      fit.assignRoutineToDay(today.weekday, old);
      expect(noise(() => expect(fit.writeCoachDays(const {}), isTrue)), 0);
      expect(fit.routineById(old)!.archived, isFalse);
      expect(fit.weeklyPlan, {today.weekday: old});
    });

    test('after a backup without the coach days a changed plan still replaces the old one', () {
      final single = coachRoutineId(today.weekday, 'single'), other = coachRoutineId(tomorrow.weekday, 'single');
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
        tomorrow: [_session(tomorrow, 'single', _squat())],
      });
      final raw = jsonDecode(fit.exportJson()) as Map<String, dynamic>..remove('coachDays');
      (raw['data'] as Map?)?.remove('coachDays');
      expect(fit.importJson(jsonEncode(raw)), isTrue);
      expect(on(today), [single]);
      fit.planMoves[fit.planMoves.keys.last] = [single];
      fit.writeCoachDays({
        today: const [],
        tomorrow: [_session(tomorrow, 'single', _squat())],
      });
      expect(on(today), isEmpty);
      expect(on(tomorrow), [single, other], reason: 'a session of another weekday was put there by hand');
    });

    test('taking a move back after the coach wrote the day shows the coach day', () {
      final mine = own('Mine');
      fit.assignRoutineToDay(today.weekday, mine);
      final undo = fit.moveRoutineDay(mine, today, tomorrow)!;
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
        tomorrow: const [],
      }, force: true);
      undo();
      expect(on(today), [coachRoutineId(today.weekday, 'single')]);
      expect(on(tomorrow), isEmpty);
    });

    test('before the day start hour it is still the day before', () {
      dayCutoffHour = 4;
      addTearDown(() => dayCutoffHour = 0);
      final night = DateTime(2030, 5, 15, 1), day = DateTime(2030, 5, 14);
      fit.writeCoachDays({
        night: [
          _session(day, 'am', _squat()),
          _session(day, 'pm', _squat(40)),
        ],
      });
      expect(fit.coachDays.keys, ['2030-05-14']);
      expect((fit.coachPlansOn(night), fit.coachPlansOn(DateTime(2030, 5, 15, 9))), (true, false));
      expect(fit.nextUpAt(night)!.id, coachRoutineId(day.weekday, 'pm'));
      expect(fit.nextUpAt(DateTime(2030, 5, 14, 9))!.id, coachRoutineId(day.weekday, 'am'));
    });

    test('the streak outlives the two weeks of coach days that are kept', () {
      // Three sessions and four rest days in a row, for five weeks.
      final days = <DateTime, _Sessions>{};
      for (var ago = 35; ago > 0; ago--) {
        final d = shiftDays(today, -ago);
        final trains = ago % 7 >= 1 && ago % 7 <= 3;
        if (trains) fit.checkins.add(fit.dayIdOf(d));
        if (ago <= 14) days[d] = trains ? [_session(d, 'single', _squat())] : const [];
      }
      fit.writeCoachDays(days);
      expect(fit.currentStreak, 15);
    });

    test('a missed coach day is not a rest day because the own week leaves it out', () {
      for (final ago in [1, 5]) {
        fit.checkins.add(fit.dayIdOf(shiftDays(today, -ago)));
      }
      fit.assignRoutineToDay(shiftDays(today, -1).weekday, own('Mine'));
      expect(fit.currentStreak, 2);
      fit.writeCoachDays({
        for (final ago in [2, 3, 4])
          shiftDays(today, -ago): [_session(shiftDays(today, -ago), 'single', _squat())],
      });
      expect(fit.currentStreak, 1);
    });

    test('coach rest days do not break the streak', () {
      for (final ago in [1, 3, 5]) {
        fit.checkins.add(fit.dayIdOf(shiftDays(today, -ago)));
      }
      expect(fit.currentStreak, 1);
      fit.writeCoachDays(week(), force: true);
      expect(fit.currentStreak, 3);
    });

    test('the training reminder is not limited to the days of the own week', () {
      fit.assignRoutineToDay(today.weekday, own('Mine'));
      expect(fit.reminderWeekdays, {today.weekday});
      fit.writeCoachDays(week(), force: true);
      expect(fit.reminderWeekdays, isEmpty, reason: 'empty means every day, the rest days are left out by date');
    });
  });

  group('one coach session as a routine', () {
    test('keeps sets, rest, notes and the other exercise', () {
      final id = coachRoutineId(today.weekday, 'am');
      expect(fit.upsertCoachDay(_day(today, 'am', _squat()), id: id), isTrue);
      expect(fit.upsertCoachDay(_day(today, 'am', _squat()), id: id), isFalse);
      final r = fit.routineById(id)!;
      final slot = r.exerciseIds.single;
      expect((r.name, r.group), ('Legs (صبح)', kCoachGroup));
      expect(fit.routineSets(r, slot), 3);
      expect(r.rest[slot], 150);
      expect(r.alts[slot], [fit.matchExerciseByName('Leg Press')!.id]);
      expect(r.exerciseNotes[slot], startsWith('گرم‌کردن: ۱۰ دقیقه دوچرخه\n'));
      expect(r.exerciseNotes[slot], contains('RPE 8'));
      final json = jsonEncode(r.toJson());
      expect(jsonEncode(Routine.fromJson(jsonDecode(json) as Map<String, dynamic>).toJson()), json);
    });

    test('an unknown hold is made as a timed exercise', () {
      final plan = coachRoutines({
        'days': [
          _day(today, 'single', [
            _ex('Plank Hold Zzz', [_set(reps: 5, kind: 'warmup'), _set(sec: 40)]),
            _ex('Qigong Drill', [_set(reps: 12)]),
            _ex('Loaded Carry Zzz', [_set(reps: 1, sec: 30)]),
          ]),
        ],
      }).single;
      expect([for (final i in plan.items) i.mode], ['time', '', '']);
      fit.writeCoachDays(week(), force: true);
      final hold = fit.customExercises.firstWhere((Exercise e) => e.name == 'Plank Hold Zzz');
      expect(fit.modeOf(hold.id), 'time');
      fit.startRoutine(fit.nextUpAt(today.add(const Duration(hours: 9)))!);
      final sets = fit.session!.exercises.firstWhere((e) => e.id == hold.id).sets;
      expect([for (final s in sets) s.sec], [40, 40]);
    });

    test('the next one up skips what is done, and the evening one comes first after 14', () {
      fit.writeCoachDays(week(), force: true);
      final am = coachRoutineId(today.weekday, 'am'), pm = coachRoutineId(today.weekday, 'pm');
      expect(fit.nextUpAt(today.add(const Duration(hours: 13)))!.id, am);
      expect(fit.nextUpAt(today.add(const Duration(hours: 14)))!.id, pm);
      LoggedSession done(String id) => LoggedSession(DateTime.now(), 60, [
            LoggedExercise('0025', 'Bench', 'chest', [LoggedSet(5, 50)]),
          ], routineId: id);
      fit.sessions.add(done(am));
      expect(fit.nextUpAt(today.add(const Duration(hours: 9)))!.id, pm);
      fit.sessions.add(done(pm));
      expect(fit.nextUpToday, isNull, reason: 'a finished workout is not offered again');
      expect(fit.todayRoutine, isNotNull);
    });
  });

  group('the coach weights', () {
    late String squat;

    setUp(() {
      squat = fit.matchExerciseByName('Barbell Squat')!.id;
      for (final ago in [9, 6, 3]) {
        fit.sessions.add(LoggedSession(DateTime.now().subtract(Duration(days: ago)), 3000, [
          LoggedExercise(squat, 'Barbell Squat', 'quads', [for (var i = 0; i < 5; i++) LoggedSet(10, 100)]),
        ]));
      }
    });

    List<(int, double, SetKind)> opened() {
      fit.startRoutine(fit.routineById(coachRoutineId(today.weekday, 'single'))!);
      return [for (final s in fit.session!.exercises.single.sets) (s.reps, s.weight, s.kind)];
    }

    final asWritten = [
      (5, 20.0, SetKind.warmup),
      for (var i = 0; i < 3; i++) (8, 40.0, SetKind.normal),
    ];

    void write([double kg = 40]) => fit.writeCoachDays({
          today: [_session(today, 'single', _squat(kg))],
        });

    test('a lighter session opens as written', () {
      write();
      expect(opened(), asWritten);
      expect(fit.session!.exercises.single.sets.last.goal, '8-10');
    });

    test('also when the app raises weights by itself', () {
      for (final mode in ['weight', 'reps']) {
        fit.autoProgress = mode;
        expect(fit.hasProgress(squat), isTrue);
        write();
        expect(opened(), asWritten, reason: mode);
        fit.saveAndExit();
      }
      for (final kind in ProgressKind.values) {
        fit.autoProgress = 'weight';
        fit.progressRules[squat] = ProgressRule(kind: kind);
        fit.progressStep[squat] = 2.5;
        write();
        expect(opened(), asWritten, reason: '$kind');
        fit.saveAndExit();
      }
    });

    test('also in a deload week', () {
      fit.deloadEvery = 4;
      fit.deloadFrom = shiftDays(today, -21);
      expect(fit.deloadWeek, isTrue);
      write();
      expect(opened(), asWritten);
      expect(fit.session!.deload, isFalse);
    });

    test('also after changing the exercise and going back to it', () {
      fit.autoProgress = 'weight';
      write();
      final press = fit.matchExerciseByName('Leg Press')!.id;
      opened();
      fit.swapSessionExercise(0, press);
      expect(fit.sessionAltsFor(0).first.id, squat);
      fit.swapSessionExercise(0, squat);
      List<(int, double, SetKind)> now() =>
          [for (final s in fit.session!.exercises.last.sets) (s.reps, s.weight, s.kind)];
      expect(now(), asWritten);

      fit.swapSessionExercise(0, press);
      final sets = fit.session!.exercises.single.sets;
      sets.first.done = true;
      final left = sets.where((s) => !s.done && s.counts).length;
      fit.swapSessionExercise(0, squat);
      expect(now(), asWritten.skip(asWritten.length - left), reason: 'only the sets that are left, without the warm-up');
    });

    test('a weight the coach left open comes from the last workout', () {
      write(0);
      expect(opened().skip(1), [for (var i = 0; i < 3; i++) (8, 100.0, SetKind.normal)]);
      fit.saveAndExit();
      fit.sessions.clear();
      expect(opened().skip(1), [for (var i = 0; i < 3; i++) (8, 0.0, SetKind.normal)],
          reason: 'no made-up weight');
    });

    test('the own routines still follow the app', () {
      final id = fit.createRoutine('Mine');
      fit.toggleRoutineExercise(id, squat);
      fit.setPlannedSets(id, squat, const [PlannedSet(reps: 8, weightKg: 40)]);
      fit.startRoutine(fit.routineById(id)!);
      expect(fit.session!.exercises.single.sets.single.weight, 100);
    });
  });

  group('an open workout', () {
    test('its routine is left alone until it is over', () {
      final id = coachRoutineId(today.weekday, 'single');
      Map<DateTime, _Sessions> plan(double kg) => {
            today: [_session(today, 'single', _squat(kg))],
          };
      fit.writeCoachDays(plan(60));
      fit.startRoutine(fit.routineById(id)!);
      final before = fit.routineById(id);
      expect(fit.writeCoachDays(plan(60)), isTrue, reason: 'nothing to wait for');
      expect(fit.writeCoachDays(plan(80)), isFalse);
      expect(fit.upsertCoachDay(plan(80)[today]!.single.day, id: id), isFalse);
      expect(fit.writeCoachDays({today: const []}, force: true), isFalse);
      expect(identical(fit.routineById(id), before), isTrue);
      expect(before!.archived, isFalse);
      expect(before.plan.values.single.last.weightKg, 60);

      fit.saveAndExit();
      expect(fit.writeCoachDays(plan(80)), isTrue);
      expect(fit.routineById(id)!.plan.values.single.last.weightKg, 80);
    });

    test('its routine also stays while the summary is open', () {
      final id = coachRoutineId(today.weekday, 'single');
      Map<DateTime, _Sessions> plan(double kg, String name) => {
            today: [_session(today, 'single', _squat(kg), name: name)],
          };
      fit.writeCoachDays(plan(60, 'Legs'));
      fit.startRoutine(fit.routineById(id)!);
      for (final s in fit.session!.exercises.single.sets) {
        s.done = true;
      }
      fit.finishSession();
      expect(fit.sessionEditedRoutine, isFalse);
      expect(fit.writeCoachDays(plan(80, 'Push')), isFalse);
      expect(fit.sessionEditedRoutine, isFalse, reason: 'the athlete changed nothing');
      fit.continueSession();
      fit.finishSession();
      fit.saveAndExit();
      expect(fit.sessionTitle(fit.sessions.single), 'Legs');
      expect(fit.writeCoachDays(plan(80, 'Push')), isTrue);
      expect(fit.routineById(id)!.name, 'Push');
    });

    test('a finished workout keeps its name when the coach writes a new week', () {
      final id = coachRoutineId(today.weekday, 'single');
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat())],
      });
      fit.startRoutine(fit.routineById(id)!);
      fit.session!.exercises.single.sets.last.done = true;
      fit.finishSession();
      fit.saveAndExit();
      fit.writeCoachDays({
        today: [_session(today, 'single', _squat(), name: 'Push')],
      });
      expect(fit.routineById(id)!.name, 'Push');
      expect(fit.sessionTitle(fit.sessions.single), 'Legs');
    });
  });

  group('places', () {
    const gym = GymPlace(
        id: 'g1', name: 'Gym', equipment: {'Barbell'}, kind: 'travel', missing: ['Smith'], extra: ['Rope'], notes: 'x');

    test('what the coach knows is saved, and an old place loads without it', () {
      final back = GymPlace.fromJson(gym.toJson());
      expect([back.kind, back.missing, back.extra, back.notes], ['travel', ['Smith'], ['Rope'], 'x']);
      expect(gym.copyWith(name: 'Other').notes, 'x');
      const plain = GymPlace(id: 'p', name: 'P', equipment: {});
      expect(plain.toJson().keys, ['id', 'n', 'e']);
      expect(GymPlace.fromJson(plain.toJson()).kind, '');
    });

    test('a place is added once and can take over an old id', () {
      final id = fit.addPlace('Gym');
      fit.setActivePlace(id);
      fit.togglePinFilter('place:$id');
      fit.upsertPlace(gym, replacing: id);
      expect(fit.places.single.id, 'g1');
      expect(fit.activePlaceId, 'g1');
      expect(fit.exPins, ['place:g1']);
      expect(noise(() => fit.upsertPlace(gym)), 0);
      fit.upsertPlace(const GymPlace(id: 'g2', name: 'Home', equipment: {}));
      expect(fit.places, hasLength(2));
    });
  });

  group('body weight of a day', () {
    test('a second value the same day replaces the first', () {
      fit.setBodyweightOn(today, 81);
      fit.setBodyweightOn(today, 80.5);
      expect([for (final b in fit.bodyweight) b.kg], [80.5]);
      expect(fit.profile.weightKg, 80.5);
      expect(noise(() => fit.setBodyweightOn(today, 80.5)), 0);
      fit.setBodyweightOn(shiftDays(today, -3), 83);
      expect(fit.bodyweight, hasLength(2));
      expect(fit.profile.weightKg, 80.5, reason: 'the newest one counts');
      fit.addBodyweight(80);
      expect(fit.bodyweight, hasLength(3));
    });
  });
}
