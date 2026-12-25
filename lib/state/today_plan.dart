import '../l10n/jalali.dart' show faDigits;
import '../l10n/l10n.dart';
import '../models/exercise.dart';
import '../models/live_session.dart';
import '../models/nutrition.dart';
import '../models/workout.dart';
import '../services/coach_menu.dart';
import 'coach_state.dart';
import 'fit_state.dart';

// ---------- what now ----------

/// The one thing the page «امروز» puts first.
enum NowStep {
  /// A workout is open: go on with it.
  resume,

  /// The coach does not know this person yet.
  intake,

  /// A planned session is waiting.
  session,

  /// The first week plan is being written.
  building,

  /// Everything planned for today is done.
  done,

  /// The person said that today is off (ill, travelling...).
  off,

  /// The questionnaire is done, but there is no week plan.
  needsPlan,

  /// The plan has no session today.
  rest,

  /// Nothing is planned anywhere.
  free,
}

/// Only needs local facts for a session, a rest day and a finished day, so it also works while the coach
/// is loading or cannot be reached. The check-in is no step: it never stands before a workout.
NowStep nowStep({
  required bool sessionOpen,
  required bool coachLoaded,
  required bool intakeDone,
  required bool building,
  required bool needsPlan,
  required int pending,
  required bool doneToday,
  required bool dayOff,
  required bool restToday,
}) {
  if (sessionOpen) return NowStep.resume;
  if (coachLoaded && !intakeDone && !building) return NowStep.intake;
  if (doneToday && pending == 0) return NowStep.done;
  if (dayOff) return NowStep.off;
  if (pending > 0) return NowStep.session;
  if (building) return NowStep.building;
  if (coachLoaded && needsPlan) return NowStep.needsPlan;
  return restToday ? NowStep.rest : NowStep.free;
}

NowStep get currentStep {
  final today = todayDate();
  return nowStep(
    sessionOpen: fit.sessionOpen,
    coachLoaded: coach.loaded,
    intakeDone: coach.onboarded,
    building: coach.buildingFirstPlan,
    needsPlan: coach.needsFirstPlan && !fit.hasPlanOn(today) && fit.nextPlannedAfter(today) == null,
    // Marked as trained without a log: nothing is left to start.
    pending: fit.isCheckedIn(today) ? 0 : sessionsLeft.length,
    doneToday: fit.isDayDone(fit.todayIndex),
    dayOff: fit.dayOffOn(today) != null,
    restToday: fit.restingToday,
  );
}

/// What the training button starts: nothing on a day the person marked as off or as trained, so it asks there.
Routine? get startNow =>
    fit.dayOffOn(todayDate()) != null || fit.isCheckedIn(todayDate()) ? null : fit.nextUpToday;

/// In a rotation of the person's own routines the order decides, not a date.
bool canMoveOn(DateTime day) => !fit.rotating || fit.coachPlansOn(day);

/// Today's sessions that are not done, the one to start now first.
List<Routine> get sessionsLeft {
  final next = fit.nextUpToday;
  return [
    ?next,
    for (final r in fit.pendingRoutinesOn(todayDate()))
      if (r.exerciseIds.isNotEmpty && r.id != next?.id) r,
  ];
}

// ---------- one session ----------

/// A number with its word. Without a number the word stands alone («وزن بدن»).
typedef Amount = ({String value, String word});

final _part = RegExp(r' \((صبح|عصر)\)$');

/// What a session is called; the time of day is in [sessionPart].
String sessionTitle(Routine r) {
  final title = isCoachRoutineId(r.id) ? coach.sessionFacts(r.id).title : '';
  return title.isNotEmpty ? title : fit.routineTitle(r).replaceFirst(_part, '');
}

/// «صبح» or «عصر» on a day with two sessions, else empty.
String sessionPart(Routine r) => switch (r.id) {
      final id when isCoachRoutineId(id) && id.endsWith('-am') => 'صبح',
      final id when isCoachRoutineId(id) && id.endsWith('-pm') => 'عصر',
      _ => '',
    };

/// The slot the coach's server knows a session of today by. Null for the person's own routines, and for one moved
/// here from another day: under that name the server has the session it planned for today itself.
String? sessionSlot(Routine? r) {
  final slot = r?.id.split('-').last ?? '';
  return r?.id == coachRoutineId(todayDate().weekday, slot) ? slot : null;
}

/// The planned minutes, else how long it took last time, else null.
int? sessionMinutes(Routine r) {
  final planned = isCoachRoutineId(r.id) ? coach.sessionFacts(r.id).minutes : 0;
  if (planned > 0) return planned;
  final last = fit.sessions.where((s) => s.routineId == r.id && s.durationSec >= 60).fold<LoggedSession?>(
      null, (a, b) => a == null || b.date.isAfter(a.date) ? b : a);
  return last == null ? null : (last.durationSec / 60).round();
}

/// The same three numbers everywhere, in the same order: exercises, sets, minutes.
List<Amount> sessionStats(Routine r) {
  final slots = fit.routineSlots(r);
  return _stats(slots.length, slots.fold(0, (n, s) => n + fit.routineSets(r, s.slot)), sessionMinutes(r));
}

/// [sessionStats] of what was logged today.
List<Amount> get doneStats {
  final today = todayDate();
  final done = [for (final s in fit.sessions) if (s.dayKey == today) s];
  if (done.isEmpty) return const [];
  return _stats(
    done.fold(0, (n, s) => n + s.exercises.length),
    done.fold(0, (n, s) => n + s.shownSetCount),
    (done.fold(0, (n, s) => n + s.durationSec) / 60).round(),
  );
}

/// [sessionStats] of the workout that is open now: sets are the ones already done.
List<Amount> get openStats {
  final s = fit.session;
  if (s == null) return const [];
  final sets = [
    for (final e in s.exercises)
      for (final x in e.sets)
        if (x.kind != SetKind.warmup) x,
  ];
  return [
    (value: _fa(s.exercises.length), word: 'حرکت'),
    (value: '${_fa(sets.where((x) => x.done).length)} از ${_fa(sets.length)}', word: 'ست'),
    (value: _fa(fit.sessionElapsed ~/ 60), word: 'دقیقه'),
  ];
}

List<Amount> _stats(int exercises, int sets, int? minutes) => [
      (value: _fa(exercises), word: 'حرکت'),
      (value: _fa(sets), word: 'ست'),
      (value: minutes == null ? '—' : _fa(minutes), word: 'دقیقه'),
    ];

/// One exercise of a plan, ready to show in fixed columns: sets, reps, weight.
class PlanLine {
  const PlanLine({
    required this.exercise,
    required this.name,
    required this.columns,
    required this.sets,
    required this.note,
    required this.superset,
  });

  final Exercise exercise;
  final String name;
  final List<Amount> columns;

  /// Every planned set, warm-ups included: what kind, then its columns. Empty when nothing is written down.
  final List<({SetKind kind, List<Amount> columns})> sets;
  final String note;

  /// Goes on to the next exercise without rest.
  final bool superset;
}

List<PlanLine> planLines(Routine r) {
  final coached = isCoachRoutineId(r.id);
  final names = coached ? coach.sessionFacts(r.id).names.toSet() : const <String>{};
  final nth = <String, int>{};
  return [
    for (final (:slot, :ex) in fit.routineSlots(r))
      _line(r, slot, ex, coached, names, nth.update(ex.id, (n) => n + 1, ifAbsent: () => 0)),
  ];
}

PlanLine _line(Routine r, String slot, Exercise ex, bool coached, Set<String> names, int nth) {
  final id = ex.id;
  final planned = fit.plannedSets(r, slot);
  var work = [for (final p in planned) if (p.kind != SetKind.warmup) p];
  if (work.isEmpty) work = planned;
  // Drops have lower weights of their own; the row shows the main sets.
  final main = [for (final p in work) if (p.kind != SetKind.drop) p];
  if (main.isNotEmpty) work = main;
  // Without written numbers a session opens with the ones of the last time.
  final last = coached
      ? const <LoggedSet>[]
      : [for (final s in fit.lastSetsFor(id, nth)) if (s.counts && s.kind != SetKind.drop) s];

  List<num> of(num? Function(PlannedSet) plan, num Function(LoggedSet) logged) {
    final written = [for (final p in work) ?plan(p)];
    return [for (final v in written.isNotEmpty ? written : last.map(logged)) if (v > 0) v];
  }

  final note = (fit.routineExerciseNote(r.id, slot) ?? '').trim();
  return PlanLine(
    exercise: ex,
    name: _name(ex, note, names),
    columns: [
      (value: _fa(fit.routineSets(r, slot)), word: 'ست'),
      ..._amounts(
        id,
        reps: [...of((p) => p.reps, (s) => s.reps), ...of((p) => p.repsMax, (s) => s.reps)],
        sec: of((p) => p.sec, (s) => s.sec ?? 0),
        km: of((p) => p.km, (s) => s.km ?? 0),
        kg: of((p) => p.weightKg, (s) => s.weight),
      ),
    ],
    sets: [
      for (final p in planned)
        (
          kind: p.kind,
          columns: _amounts(id,
              reps: [?p.reps, ?p.repsMax], sec: [?p.sec], km: [?p.km], kg: [?p.weightKg]),
        ),
    ],
    note: note,
    superset: fit.chainsToNext(r, slot),
  );
}

/// Two columns: reps (or time) and weight (or distance).
List<Amount> _amounts(String id,
    {required List<num> reps, required List<num> sec, required List<num> km, required List<num> kg}) {
  final mode = fit.modeOf(id);
  String span(List<num> list, String Function(num) text) {
    final low = text(list.reduce((a, b) => a < b ? a : b)), high = text(list.reduce((a, b) => a > b ? a : b));
    return low == high ? low : '$low تا $high';
  }

  Amount effort() {
    if (mode.isEmpty || sec.isEmpty) return (value: reps.isEmpty ? '—' : span(reps, _fa), word: 'تکرار');
    final minutes = sec.every((s) => s >= 60 && s % 60 == 0);
    return minutes
        ? (value: span([for (final s in sec) s ~/ 60], _fa), word: 'دقیقه')
        : (value: span(sec, _fa), word: 'ثانیه');
  }

  Amount load() {
    if (mode == 'cardio') {
      return km.isEmpty
          ? (value: '', word: '')
          : (value: span(km, (v) => _shown(fit.distanceValueFor(id, v.toDouble()))), word: fit.isMiFor(id) ? 'مایل' : 'کیلومتر');
    }
    if (kg.any((v) => v > 0)) {
      return (
        value: span(kg, (v) => _shown(fit.weightValueFor(id, v.toDouble()))),
        word: fit.isLbFor(id) ? 'پوند' : 'کیلو',
      );
    }
    final bare = fit.isRepsOnly(id) || fit.exerciseById(id)?.equipment == 'Bodyweight';
    return bare ? (value: '', word: 'وزن بدن') : (value: '—', word: fit.isLbFor(id) ? 'پوند' : 'کیلو');
  }

  return [effort(), load()];
}

/// The coach's Persian name starts a line of the note written with the exercise. Only [names] of this session
/// count, so a warm-up or a cue is never taken for one.
String _name(Exercise ex, String note, Set<String> names) =>
    note.split('\n').map((l) => l.split(' · ').first.trim()).where(names.contains).firstOrNull ?? exerciseName(ex);

/// What an exercise of the open workout is called: the coach's name for it, or the one of the catalogue.
String sessionExerciseName(WorkoutSession s, SessionExercise e) {
  final ex = fit.exerciseById(e.id);
  final id = s.routineId;
  if (ex == null || id == null || e.swappedFrom != null || !isCoachRoutineId(id)) return t.catalogName(e.id, e.name);
  final note = (fit.routineExerciseNote(id, e.routineSlot) ?? '').trim();
  return _name(ex, note, coach.sessionFacts(id).names.toSet());
}

String _fa(num v) => _shown(fmt(v));

String _shown(String number) => faDigits(number.replaceAll('.', '٫'));

// ---------- food ----------

/// The planned meal to log next today. [exact] is false when [items] may be more than one meal.
typedef NextMeal = ({Meal meal, String title, List<FoodEntry> items, bool exact});

const _mealNames = {
  'breakfast': 'صبحانه',
  'snack': 'میان‌وعده',
  'lunch': 'ناهار',
  'pre_workout': 'قبل تمرین',
  'post_workout': 'بعد تمرین',
  'dinner': 'شام',
  'before_bed': 'قبل خواب',
};

NextMeal? nextMeal([DateTime? at]) {
  final today = todayDate(), plan = fit.planOn(today);
  if (plan == null) return null;
  final coached = plan.id == 'coach-meal-${today.weekday}';
  final menu = coached ? _menuOf(today.weekday) : const <Map<String, dynamic>>[];
  if (menu.isEmpty) {
    final next = fit.nextPlannedMeal(today);
    if (next == null) return null;
    // In the app's copy of the menu two snacks of a day are one meal.
    return (meal: next.meal, title: fit.mealLabel(next.meal), items: next.items, exact: !coached || next.meal != Meal.snacks);
  }

  final eaten = fit.entriesOn(today);
  final snacks = menu.where((m) => coachMeal(m['slot']) == Meal.snacks).length;
  final meals = <({Map<String, dynamic> m, Meal meal, List<FoodEntry> items, int minute, bool eaten})>[];
  for (final m in menu) {
    final items = coachMealPlans({
      'days': [
        {'weekday': today.weekday, 'meals': [m]},
      ],
    }).firstOrNull?.items;
    if (items == null) continue;
    final meal = coachMeal(m['slot']);
    meals.add((
      m: m,
      meal: meal,
      items: items,
      minute: _minute(m['time']) ?? (meals.lastOrNull?.minute ?? 0),
      eaten: snacks > 1 && meal == Meal.snacks ? false : eaten.any((e) => e.meal == meal),
    ));
  }
  // With two snacks a day, one logged snack says nothing about the other. The same food twice counts for the one
  // planned nearest to the time it was eaten.
  if (snacks > 1) {
    final logged = [for (final e in eaten) if (e.meal == Meal.snacks) e];
    final names = {for (final e in logged) e.name};
    for (final e in logged) {
      final at = _minuteOf(e.at, today);
      int? best;
      for (final (i, x) in meals.indexed) {
        if (x.eaten || x.meal != Meal.snacks || x.items.first.name != e.name) continue;
        if (!x.items.every((y) => names.contains(y.name))) continue;
        if (best == null || (x.minute - at).abs() < (meals[best].minute - at).abs()) best = i;
      }
      if (best != null) {
        final x = meals[best];
        meals[best] = (m: x.m, meal: x.meal, items: x.items, minute: x.minute, eaten: true);
      }
    }
  }
  final minute = _minuteOf(at ?? DateTime.now(), today);
  final open = [for (final x in meals) if (!x.eaten) x];
  if (open.isEmpty) return null;
  final from = meals.where((x) => x.minute <= minute).fold(0, (a, x) => x.minute > a ? x.minute : a);
  final next = open.where((x) => x.minute >= from).firstOrNull ?? open.last;
  return (
    meal: next.meal,
    title: _mealNames[next.m['slot']] ?? fit.mealLabel(next.meal),
    items: next.items,
    exact: true,
  );
}

List<Map<String, dynamic>> _menuOf(int weekday) {
  for (final d in ((coach.meals['week'] as Map?)?['days'] as List?) ?? const []) {
    if (d is Map && d['weekday'] == weekday) {
      return [for (final m in (d['meals'] as List?) ?? const []) if (m is Map<String, dynamic>) m];
    }
  }
  return const [];
}

/// Minutes since the start of [day]. The hours after midnight still belong to its evening.
int _minuteOf(DateTime at, DateTime day) => at.hour * 60 + at.minute + (at.day == day.day ? 0 : 24 * 60);

int? _minute(Object? time) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('$time'.trim());
  return m == null ? null : int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

/// Today's next supplement that was not taken. One with a later time waits for it.
Supplement? nextSupplement([DateTime? at]) {
  final today = todayDate(), taken = fit.takenOn(today), minute = _minuteOf(at ?? DateTime.now(), today);
  final due = [
    for (final s in fit.supplementsDueOn(today))
      if (!taken.contains(s.id) && (s.at ?? 0) <= minute + 30) s,
  ]..sort((a, b) => (a.at ?? 24 * 60).compareTo(b.at ?? 24 * 60));
  return due.firstOrNull;
}
