import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/l10n/l10n.dart';
import 'package:gymmane/models/workout.dart';
import 'package:gymmane/screens/session_screen.dart';
import 'package:gymmane/services/local_store.dart';
import 'package:gymmane/services/server/server_link.dart';
import 'package:gymmane/state/fit_state.dart';
import 'package:gymmane/theme/app_theme.dart';
import 'package:gymmane/widgets/look.dart';
import 'package:gymmane/widgets/ui_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bench = 'EIeI8Vf';

/// The live page with a server: everything the original page can do has to be reachable here too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> ids;

  setUpAll(() async {
    for (final family in const ['Nunito', 'Vazirmatn']) {
      final loader = FontLoader(family);
      for (final w in const ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']) {
        loader.addFont(rootBundle.load('assets/fonts/$family-$w.ttf'));
      }
      await loader.load();
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Store.instance.init();
    fit.resetAllData();
    setAppLanguage('fa');
    fit
      ..onboarded = true
      ..startCountdown = false;
    ServerLink.instance.available = true;
    ids = [
      _bench,
      ...fit.allExercises
          .where((e) => e.id != _bench && fit.modeOf(e.id).isEmpty && !fit.isRepsOnly(e.id) && e.equipment == 'Dumbbell')
          .take(2)
          .map((e) => e.id),
    ];
    final r = fit.createRoutine('پا');
    for (final id in ids) {
      fit.toggleRoutineExercise(r, id);
      fit.routineById(r)!.sets[id] = 4;
    }
    fit.startRoutine(fit.routineById(r)!);
    for (final e in fit.session!.exercises) {
      for (final (n, x) in e.sets.indexed) {
        x
          ..weight = 40.0 + n
          ..reps = 8 + n;
      }
    }
  });

  tearDown(() {
    if (fit.session != null) fit.discardSession();
    ServerLink.instance.available = false;
    fit.resetAllData();
    fit.resetRoute('home');
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester, {Size size = const Size(390, 1500), double text = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    AppTheme.useLanguage('fa');
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: AnimatedBuilder(animation: fit, builder: (_, _) => SessionScreen())),
      ),
    ));
    await settle(tester);
  }

  Future<void> close(WidgetTester tester) async {
    if (fit.session != null) fit.discardSession();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
  }

  Finder row(int n) => find.bySemanticsLabel(RegExp('^ست ${'۰۱۲۳۴۵۶'[n]},'));

  testWidgets('says exercise and set, logs a set and goes to the next one', (tester) async {
    await open(tester);
    expect(find.text('حرکت ۱ از ۳'), findsOneWidget);
    expect(find.text('ست ۱ از ۴'), findsOneWidget);
    expect(find.textContaining('بعدی: '), findsOneWidget);
    await tester.tap(find.text('ثبت ست ۱'));
    await settle(tester);
    expect(fit.session!.exercises[0].sets[0].done, isTrue);
    expect(find.text('ست ۲ از ۴'), findsOneWidget);
    expect(find.text('ثبت ست ۲'), findsOneWidget);
    expect(fit.session!.restRemaining, isNotNull);
    await tester.tap(find.text(t.skipShort));
    await settle(tester);
    expect(fit.session!.restRemaining, isNull);
    await close(tester);
  });

  testWidgets('a tapped set comes into the big numbers, done or not', (tester) async {
    await open(tester);
    fit.toggleSet(0, 0);
    await settle(tester);
    await tester.tap(row(3));
    await settle(tester);
    expect(find.text('ست ۳ از ۴'), findsOneWidget);
    final reps = find.byWidgetPredicate((w) => w is NumberStepper && w.label == 'تکرار');
    await tester.tap(find.descendant(of: reps, matching: find.byType(StepButton)).last);
    await tester.tap(find.descendant(of: reps, matching: find.byType(StepButton)).last);
    await tester.pump();
    expect(fit.session!.exercises[0].sets[2].reps, 12);
    await tester.tap(row(1));
    await settle(tester);
    await tester.tap(find.descendant(of: reps, matching: find.byType(StepButton)).first);
    await tester.pump();
    expect(fit.session!.exercises[0].sets[0].reps, 7);
    await tester.tap(find.text('برداشتن تیک ست ۱'));
    await settle(tester);
    expect(fit.session!.exercises[0].sets[0].done, isFalse);
    expect(find.text('ثبت ست ۱'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a tap on the tick takes it back, a long press opens kind, rest and note', (tester) async {
    await open(tester);
    fit.toggleSet(0, 0);
    await settle(tester);
    await tester.tapAt(tester.getRect(row(1)).centerLeft + const Offset(20, 0));
    await settle(tester);
    expect(fit.session!.exercises[0].sets[0].done, isFalse);
    await tester.longPress(row(2));
    await settle(tester);
    expect(find.text(t.restAfterThisSet), findsOneWidget);
    await tester.tap(find.text(t.setTypeWarmup).last);
    await settle(tester);
    expect(fit.session!.exercises[0].sets[1].kind, SetKind.warmup);
    await tester.tap(find.text(t.done));
    await settle(tester);
    expect(find.text('ست ۱ از ۳'), findsOneWidget, reason: 'a warm-up has no number');
    await close(tester);
  });

  testWidgets('a tapped set is let go when it is ticked by something else', (tester) async {
    await open(tester);
    await tester.tap(row(3));
    await settle(tester);
    expect(find.text('ثبت ست ۳'), findsOneWidget);
    // The voice, a clock and the watch tick a set like this.
    fit.toggleSet(0, 2);
    await settle(tester);
    expect(find.text('ثبت ست ۱'), findsOneWidget);
    await tester.tap(row(3));
    await settle(tester);
    expect(find.text('برداشتن تیک ست ۳'), findsOneWidget);
    fit.toggleSessionLock();
    await settle(tester);
    expect(find.text('ثبت ست ۱'), findsOneWidget, reason: 'locked, the next set can always be logged');
    await close(tester);
  });

  testWidgets('a set per side stays in the big numbers until both sides are done', (tester) async {
    await open(tester);
    for (final x in fit.session!.exercises[0].sets) {
      x.repsR = x.reps;
    }
    fit.sideRestSeconds = 20;
    if (!fit.sidedRepsIn(fit.session!.exercises[0])) fit.toggleEachSide(_bench);
    expect(fit.sidedRepsIn(fit.session!.exercises[0]), isTrue);
    fit.skipRest();
    await settle(tester);
    await tester.tap(row(3));
    await settle(tester);
    await tester.tap(find.text('ثبت ست ۳'));
    await settle(tester);
    expect(fit.session!.exercises[0].sets[2].half, isTrue);
    expect(find.text('ثبت ست ۳'), findsOneWidget);
    await tester.tap(find.text('ثبت ست ۳'));
    await settle(tester);
    expect(fit.session!.exercises[0].sets[2].done, isTrue);
    expect(find.text('ثبت ست ۱'), findsOneWidget);
    await close(tester);
  });

  testWidgets('cardio, sets per side and a workout logged later fit a narrow phone', (tester) async {
    final run = fit.allExercises.firstWhere((e) => fit.modeOf(e.id) == 'cardio');
    final bare = fit.allExercises.firstWhere((e) => e.equipment == 'Bodyweight' && fit.modeOf(e.id).isEmpty);
    fit
      ..addExerciseToSession(run.id)
      ..addExerciseToSession(bare.id);
    for (final x in fit.session!.exercises[0].sets) {
      x.repsR = x.reps;
    }
    await open(tester, size: const Size(320, 700), text: 2);
    for (var i = 0; i < fit.session!.exercises.length; i++) {
      fit.goToExercise(i);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: fit.session!.exercises[i].name);
    }
    fit.session!
      ..manual = true
      ..loggedAt = DateTime.now();
    fit.goToExercise(0);
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'logged later');
    await close(tester);
  });

  testWidgets('swiping deletes or copies a set', (tester) async {
    await open(tester);
    final sets = fit.session!.exercises[0].sets;
    await tester.drag(row(4), const Offset(320, 0));
    await settle(tester);
    expect(sets, hasLength(3));
    await tester.drag(row(1), const Offset(-320, 0));
    await settle(tester);
    expect(sets, hasLength(4));
    await close(tester);
  });

  testWidgets('a superset is tied together and leads to its partner', (tester) async {
    await open(tester);
    fit.toggleSessionLink(0);
    await settle(tester);
    expect(find.byType(SupersetGroup), findsOneWidget);
    expect(find.text('دور ۱ از ۴'), findsOneWidget);
    await tester.tap(find.text('ثبت ست ۱'));
    await settle(tester);
    expect(fit.session!.currentIndex, 1);
    expect(find.text('حرکت ۲ از ۳'), findsOneWidget);
    await tester.tap(find.byType(PlanRow));
    await settle(tester);
    expect(fit.session!.currentIndex, 0);
    await close(tester);
  });

  testWidgets('a drop is named by its kind', (tester) async {
    await open(tester);
    fit.setSetKind(0, 0, SetKind.drop);
    await settle(tester);
    expect(find.text('ثبت ${t.setTypeDrop}'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the three dots hold every option of the original page', (tester) async {
    fit.sessions.add(LoggedSession(DateTime.now().subtract(const Duration(days: 2)), 1800, [
      LoggedExercise(_bench, 'Barbell Bench Press', 'chest', [LoggedSet(8, 40), LoggedSet(8, 40)]),
    ]));
    await open(tester);
    expect(find.text('۲ ست، ۸ تکرار، ۴۰ کیلو', skipOffstage: false), findsOneWidget);
    fit.goToExercise(1);
    await settle(tester);
    await tester.tap(find.bySemanticsLabel(t.moreOptions));
    await settle(tester);
    final labels = [
      for (final g in tester.widgetList<OptionGroup>(find.byType(OptionGroup)))
        for (final OptionItem o in g.items) o.label,
    ];
    expect(
        labels,
        containsAll([
          t.pauseWorkout, t.lockWorkout, t.stepOutOfWorkout, t.workoutOverview, t.sessionMuscles, t.swapExercise,
          t.stopwatch, t.addNote, t.moveUp, t.moveDown, t.supersetLink, t.lightSession, t.dropExerciseAction,
          sentenceCase(t.addWarmup),
        ]));
    await tester.tap(find.text(t.pauseWorkout));
    await settle(tester);
    expect(fit.sessionPaused, isTrue);
    await tester.tap(find.text(t.resumeWorkout));
    await settle(tester);
    expect(fit.sessionPaused, isFalse);
    await close(tester);
  });

  testWidgets('locked it still logs, but nothing else', (tester) async {
    await open(tester);
    fit.toggleSessionLock();
    await settle(tester);
    await tester.tap(row(3), warnIfMissed: false);
    await tester.tap(find.text(t.addSet), warnIfMissed: false);
    await settle(tester);
    expect(find.text('ست ۱ از ۴'), findsOneWidget);
    expect(fit.session!.exercises[0].sets, hasLength(4));
    await tester.tap(find.text('ثبت ست ۱'));
    await settle(tester);
    expect(fit.session!.exercises[0].sets[0].done, isTrue);
    expect(find.text(t.holdToUnlock), findsOneWidget);
    await close(tester);
  });

  testWidgets('goes on after the last set and ends the workout', (tester) async {
    await open(tester);
    fit.autoAdvance = false;
    for (var k = 0; k < 4; k++) {
      fit.toggleSet(0, k);
    }
    await settle(tester);
    expect(find.text('همه‌ی ست‌ها انجام شد'), findsOneWidget);
    await tester.tap(find.text(t.nextExercise));
    await settle(tester);
    expect(fit.session!.currentIndex, 1);
    await tester.tap(find.byTooltip('حرکت قبلی'));
    await settle(tester);
    expect(fit.session!.currentIndex, 0);
    await tester.tap(find.text('پایان'));
    await settle(tester);
    expect(fit.isSessionComplete, isTrue);
    await close(tester);
  });

  testWidgets('asks for the effort when it is switched on', (tester) async {
    fit.setEffortMode('rpe');
    await open(tester);
    fit.toggleSet(0, 0);
    await settle(tester);
    expect(find.text('سختی ست ۱ (RPE)'), findsOneWidget);
    await close(tester);
  });

  testWidgets('timed sets start a clock and can be ticked without it', (tester) async {
    final hold = fit.allExercises.firstWhere((e) => fit.runsClock(e.id) && fit.modeOf(e.id) == 'time');
    fit.addExerciseToSession(hold.id);
    final at = fit.session!.exercises.indexWhere((e) => e.id == hold.id);
    fit.goToExercise(at);
    final set = fit.session!.exercises[at].sets.first..sec = 40;
    await open(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.bySemanticsLabel(t.markSet(1)));
    await settle(tester);
    expect(set.done, isTrue);
    fit.toggleSet(at, 0);
    await settle(tester);
    fit.startHold(at, 0);
    await settle(tester);
    expect(find.byKey(const ValueKey('hold')), findsOneWidget);
    fit.stopHold();
    await settle(tester);
    await close(tester);
  });

  for (final (width, text) in const [(320.0, 1.0), (320.0, 2.0), (390.0, 2.0), (900.0, 1.0)]) {
    testWidgets('fits $width wide with text times $text', (tester) async {
      fit.setEffortMode('rpe');
      await open(tester, size: Size(width, 700), text: text);
      expect(tester.takeException(), isNull);
      fit.toggleSessionLink(0);
      fit.setSetKind(0, 1, SetKind.warmup);
      fit.setSetKind(0, 3, SetKind.drop);
      fit.toggleSet(0, 0);
      await settle(tester);
      expect(tester.takeException(), isNull);
      fit.toggleSessionPause();
      await settle(tester);
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  }
}
