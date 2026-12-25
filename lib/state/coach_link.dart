part of 'fit_state.dart';

const kCoachGroup = 'مربی';

/// Groups the coach used before its routines had fixed ids.
const _oldCoachGroups = {'مربی · امروز', 'مربی · این هفته'};

/// One coach session per weekday and slot (single, am or pm), so every device writes the same routine.
String coachRoutineId(int weekday, String slot) => 'coach-w$weekday-$slot';

bool isCoachRoutineId(String? id) => id != null && id.startsWith('coach-w');

/// Puts the coach's days into the app's own dated plan ([FitCore.planMoves]) as ordinary routines.
extension CoachLink on FitState {
  /// Also while the summary is on screen: it compares the workout with its routine, and can go back into it.
  bool _inOpenSession(String id) => session?.routineId == id && (sessionOpen || isSessionComplete);

  /// Without its [coachDays] entry (an older backup) a day that only holds its own coach sessions is the coach's.
  bool _changedByHand(DateTime day) {
    if (!movedOn(day)) return false;
    if (coachPlansOn(day)) return true;
    final own = coachRoutineId(_dayKey(day).weekday, '');
    final ids = planIdsFor(day);
    return ids.isEmpty || !ids.every((id) => id.startsWith(own));
  }

  /// Writes [day] as the routine [id]. Returns whether the stored routine changed.
  /// The routine of an open workout is never touched.
  bool upsertCoachDay(Map<String, dynamic> day, {required String id}) {
    if (_inOpenSession(id)) return false;
    final fresh = _coachRoutine(day, id, _coachNames([day]));
    if (fresh == null || !_putCoachRoutine(fresh)) return false;
    _planChanged();
    return true;
  }

  /// Writes the coach's sessions for these dates; a date without sessions is a rest day.
  /// A date the user changed by hand only gets sessions that are new for it, unless [force].
  /// Returns false when something had to wait for the open workout or its summary: call it again
  /// until it returns true. That is at the latest when [session] is null.
  bool writeCoachDays(Map<DateTime, List<({String id, Map<String, dynamic> day})>> days, {bool force = false}) {
    if (days.isEmpty) return true;
    var complete = true;
    var changed = false;
    final today = RoutinesState._moveKey(todayDate());
    final byHand = {for (final day in days.keys) if (_changedByHand(day)) RoutinesState._moveKey(_dayKey(day))};

    final names = _coachNames([for (final list in days.values) for (final s in list) s.day]);
    final wanted = <String, List<String>>{};
    final routinesNow = <String, Routine>{};
    for (final MapEntry(key: date, value: list) in days.entries) {
      final ids = <String>[];
      for (final s in _inOrder(list)) {
        if (ids.contains(s.id)) continue;
        final fresh = _coachRoutine(s.day, s.id, names);
        if (fresh == null) continue;
        ids.add(s.id);
        routinesNow[s.id] = fresh;
      }
      wanted[RoutinesState._moveKey(_dayKey(date))] = ids;
    }

    // Old copies leave the plan before the new days are written, because an empty date means rest.
    for (final r in [...routines]) {
      if (r.archived || !_oldCoachGroups.contains(r.group)) continue;
      if (_inOpenSession(r.id)) {
        complete = false;
        continue;
      }
      _shelve(r);
      changed = true;
    }

    for (final r in routinesNow.values) {
      if (_inOpenSession(r.id)) {
        if (_differs(r)) complete = false;
      } else if (_putCoachRoutine(r)) {
        changed = true;
      }
    }

    for (final MapEntry(:key, value: ids) in wanted.entries) {
      final now = planMoves[key];
      final before = coachDays[key] ?? const <String>[];
      final next = force || !byHand.contains(key)
          ? ids
          : [...now!, for (final id in ids) if (!before.contains(id) && !now.contains(id)) id];
      if (!listEquals(now, next)) {
        planMoves[key] = [...next];
        changed = true;
      }
      if (!listEquals(coachDays[key], ids)) {
        coachDays[key] = [...ids];
        changed = true;
      }
    }

    final kept = {
      ...routinesNow.keys,
      for (final e in planMoves.entries)
        if (e.key.compareTo(today) >= 0) ...e.value,
    };
    for (final r in [...routines]) {
      if (r.archived || !isCoachRoutineId(r.id) || kept.contains(r.id)) continue;
      if (_inOpenSession(r.id)) {
        complete = false;
        continue;
      }
      _shelve(r);
      changed = true;
    }

    if (changed) {
      _pruneMoves();
      _planChanged();
    }
    return complete;
  }

  List<({String id, Map<String, dynamic> day})> _inOrder(List<({String id, Map<String, dynamic> day})> list) {
    int rank(String id) => id.endsWith('-pm') ? 2 : (id.endsWith('-am') ? 0 : 1);
    return [
      for (var n = 0; n < 3; n++)
        for (final s in list)
          if (rank(s.id) == n) s,
    ];
  }

  /// Archives a coach routine and unplans it, but leaves the days that are over as they were.
  void _shelve(Routine r) {
    final today = RoutinesState._moveKey(todayDate());
    final past = {
      for (final e in planMoves.entries)
        if (e.key.compareTo(today) < 0) e.key: [...e.value],
    };
    r.archived = true;
    _unplanRoutine(r.id);
    planMoves.addAll(past);
  }

  bool _differs(Routine fresh) {
    final old = routineById(fresh.id);
    if (old == null) return true;
    // Colour and per-side counting are the user's own choices.
    fresh.color = old.color;
    fresh.sides
      ..clear()
      ..addAll({for (final e in old.sides.entries) if (fresh.exerciseIds.contains(e.key)) e.key: e.value});
    return jsonEncode(old.toJson()) != jsonEncode(fresh.toJson());
  }

  bool _putCoachRoutine(Routine fresh) {
    if (!_differs(fresh)) return false;
    if (!groupNames.contains(kCoachGroup) && !routines.any((r) => r.group == kCoachGroup)) {
      _syncGroupNames();
      groupNames.add(kCoachGroup);
      collapsedGroups.add(kCoachGroup);
    }
    final i = routines.indexWhere((r) => r.id == fresh.id);
    if (i < 0) {
      routines.add(fresh);
    } else {
      routines[i] = fresh;
    }
    return true;
  }

  List<PlanItem> _coachItems(Map<String, dynamic> day) =>
      coachRoutines({'days': [day]}, group: kCoachGroup).firstOrNull?.items ?? const [];

  Exercise? _coachExercise(PlanItem item, {bool create = false}) =>
      _planExercise(item) ??
      // A name without Latin letters never matches by words.
      customExercises.where((e) => e.name == item.name.trim()).firstOrNull ??
      (create ? _planExercise(item, create: true) : null);

  Map<String, String> _coachAlts(Map<String, dynamic> day) => {
        for (final e in (day['exercises'] as List?) ?? const [])
          if (e is Map && '${e['alt'] ?? ''}'.trim().isNotEmpty) '${e['name']}'.trim(): '${e['alt']}'.trim(),
      };

  /// The app's exercise for every name in these days; unknown ones are created.
  Map<String, Exercise?> _coachNames(List<Map<String, dynamic>> days) {
    final items = [for (final d in days) ..._coachItems(d)];
    final known = customExercises.length;
    final out = <String, Exercise?>{};
    for (final item in items) {
      out[item.name] ??= _coachExercise(item, create: true);
    }
    if (customExercises.length > known) {
      // A new exercise can be the better match for another name: look again, so the next sync agrees.
      out.clear();
      for (final item in items) {
        out[item.name] ??= _coachExercise(item);
      }
    }
    for (final alt in {for (final d in days) ..._coachAlts(d).values}) {
      out.putIfAbsent(alt, () => matchExerciseByName(alt));
    }
    return out;
  }

  Routine? _coachRoutine(Map<String, dynamic> day, String id, Map<String, Exercise?> names) {
    final plan = coachRoutines({'days': [day]}, group: kCoachGroup).firstOrNull;
    if (plan == null) return null;
    final alts = _coachAlts(day);
    final r = Routine(id, plan.name.trim(), [], group: plan.group);
    for (final item in plan.items) {
      final ex = names[item.name];
      if (ex == null) continue;
      final slot = r.freeSlot(ex.id);
      r.exerciseIds.add(slot);
      final sets = _plannedFrom(item, modeOf(ex.id) == 'cardio' ? 1 : kDefaultRoutineSets).take(20).toList();
      if (sets.isNotEmpty) {
        r.plan[slot] = List.unmodifiable(sets);
        r.sets[slot] = sets.where((p) => p.kind != SetKind.warmup).length.clamp(1, 20);
      }
      if (item.restSec case final rest?) r.rest[slot] = rest <= 0 ? 0 : rest.clamp(15, 600);
      final note = item.loggingNote.trim();
      if (note.isNotEmpty) r.exerciseNotes[slot] = note;
      final alt = names[alts[item.name]];
      if (alt != null && alt.id != ex.id) r.alts[slot] = [alt.id];
    }
    if (r.exerciseIds.isEmpty) return null;
    final warmup = '${day['warmup_fa'] ?? ''}'.trim();
    if (warmup.isNotEmpty) {
      final first = r.exerciseIds.first;
      r.exerciseNotes[first] = ['گرم‌کردن: $warmup', ?r.exerciseNotes[first]].join('\n');
    }
    return r;
  }
}
