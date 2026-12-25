import 'dart:math' as math;

import 'day_rules.dart';
import 'exercise_table.dart';
import 'injury_rules.dart';
import 'numbers.dart';
import 'set_text.dart';

/// One exercise of a session with its sets.
class SessionMove {
  const SessionMove(this.exercise, this.sets, {this.rest, this.tempo = '', this.group = '', this.note = ''});

  final ExerciseRow exercise;
  final List<SetSpec> sets;

  /// Seconds of rest after a set, null for the app's own.
  final int? rest;
  final String tempo;

  /// Neighbours with the same letter are one superset.
  final String group;
  final String note;

  Iterable<SetSpec> get working => sets.where((s) => !s.isWarmup);

  SessionMove copyWith({ExerciseRow? exercise, List<SetSpec>? sets, String? group}) =>
      SessionMove(exercise ?? this.exercise, sets ?? this.sets, rest: rest, tempo: tempo, group: group ?? this.group, note: note);

  Map<String, Object?> toJson() => {
        'id': exercise.id,
        if (sets.isNotEmpty) 'sets': writeSets(sets),
        'rest': ?rest,
        if (tempo.isNotEmpty) 'tempo': tempo,
        if (group.isNotEmpty) 'grp': group,
        if (note.isNotEmpty) 'note': note,
      };
}

const defaultRest = 90;
const _perRep = 4, _changeOver = 60, _warmupRest = 45, _perKm = 360;
const _lbPerKg = 2.2046226218;

/// The numbers of the app's own light week: half of the working sets, rounded up, at 90 percent. The only fixed
/// share of a load in this package. It is used for the light version and, until the AI has decided, for the
/// temporary comeback session.
const lightSets = 0.5, lightLoad = 0.9;

double lighterLoad(num kg, {bool lb = false}) {
  final unit = lb ? _lbPerKg : 1.0, step = lb ? 5.0 : 2.5;
  final shown = (kg * lightLoad * unit / step).round() * step / unit;
  // Rounding must neither raise a small dumbbell nor turn it into nothing.
  return shown <= 0 || shown > kg ? kg.toDouble() : shown;
}

/// The light version of a session. Times, distances and moves without weight keep their amount.
List<SessionMove> lightSession(List<SessionMove> moves, {bool lb = false}) => [
      for (final m in moves)
        () {
          final keep = (m.working.length * lightSets).ceil();
          var n = 0;
          return m.copyWith(sets: [
            for (final s in m.sets)
              if (s.isWarmup)
                s
              else if (n++ < keep)
                m.exercise.mode.isEmpty && (s.weight ?? 0) > 0
                    ? s.withWeight(lighterLoad(s.weight!, lb: lb), keepRpe: false)
                    : s,
          ]);
        }(),
    ];

/// Shown until the AI has decided about the return after a break: the light version, and never heavier than the
/// last load before the gap ([lastLoads] by exercise id).
List<SessionMove> temporaryComeback(List<SessionMove> moves, {Map<String, num> lastLoads = const {}, bool lb = false}) => [
      for (final m in lightSession(moves, lb: lb))
        m.copyWith(sets: [
          for (final s in m.sets)
            switch (lastLoads[m.exercise.id]) {
              final num last when (s.weight ?? 0) > last => s.withWeight(last, keepRpe: false),
              _ => s,
            },
        ]),
    ];

int _setSeconds(SessionMove m, SetSpec s) {
  final tempo = RegExp(r'\d+').allMatches(m.tempo.contains('-') ? latinDigits(m.tempo) : latinDigits(m.tempo).split('').join(' '));
  final perRep = tempo.isEmpty ? _perRep : math.max(2, tempo.fold(0, (a, t) => a + int.parse(t[0]!)));
  final reps = s.rightReps != null ? s.reps! + s.rightReps! : ((s.reps ?? 0) + (s.repsMax ?? s.reps ?? 0)) / 2;
  final time = s.sec ?? (s.km != null ? (s.km! * _perKm).round() : ((s.reps == null ? 10 : reps) * perRep).round());
  return s.perSide ? time * 2 : time;
}

/// Rough length of a session in seconds. In a superset the rest comes once per round, after a drop none.
int sessionSeconds(List<SessionMove> moves) {
  var total = 0;
  for (var i = 0; i < moves.length; i++) {
    final m = moves[i];
    final last = i == moves.length - 1 || m.group.isEmpty || moves[i + 1].group != m.group;
    total += last ? _changeOver : _changeOver ~/ 2;
    for (var n = 0; n < m.sets.length; n++) {
      final s = m.sets[n];
      total += _setSeconds(m, s);
      final followed = n + 1 < m.sets.length;
      final chained = followed && const {SetType.drop, SetType.restPause, SetType.cluster}.contains(m.sets[n + 1].type);
      if (!followed || chained || m.exercise.mode == 'cardio') continue;
      total += s.isWarmup ? _warmupRest : (last ? m.rest ?? defaultRest : 0);
    }
  }
  return math.max(0, total - (moves.isEmpty ? 0 : _changeOver));
}

/// Fits a session into [minutes]: first neighbours become supersets, only then work is removed, from the end. The
/// order and the loads stay.
List<SessionMove> minutesSession(List<SessionMove> moves, int minutes) {
  final budget = minutes * 60;
  var out = [...moves];
  bool fits() => sessionSeconds(out) <= budget;

  final letters = {for (final m in out) m.group};
  String freeLetter() {
    for (var c = 97; c < 123; c++) {
      final l = String.fromCharCode(c);
      if (letters.add(l)) return l;
    }
    return '';
  }

  for (var i = 0; i + 1 < out.length && !fits(); i++) {
    final a = out[i], b = out[i + 1];
    final pair = a.group.isEmpty &&
        b.group.isEmpty &&
        a.exercise.mode.isEmpty &&
        b.exercise.mode.isEmpty &&
        !(a.exercise.needsWarmup && b.exercise.needsWarmup) &&
        a.exercise.muscle != b.exercise.muscle;
    if (!pair) continue;
    final l = freeLetter();
    if (l.isEmpty) break;
    out[i] = a.copyWith(group: l);
    out[i + 1] = b.copyWith(group: l);
  }

  bool cut(bool Function(SessionMove) may) {
    for (var i = out.length - 1; i >= 0; i--) {
      if (!may(out[i])) continue;
      final at = out[i].sets.lastIndexWhere((s) => !s.isWarmup);
      out[i] = out[i].copyWith(sets: [...out[i].sets]..removeAt(at));
      return true;
    }
    return false;
  }

  while (!fits() &&
      cut((m) =>
          m.working.length > 1 && const {SetType.drop, SetType.restPause, SetType.cluster}.contains(m.working.last.type))) {}
  for (final least in const [3, 2]) {
    while (!fits() && cut((m) => m.working.length > least)) {}
  }
  while (!fits() && out.length > 1) {
    out.removeLast();
  }
  while (!fits() && cut((m) => m.working.length > 1)) {}
  if (!fits() && out.length == 1) {
    final m = out.single;
    if (m.sets.length > 1) out = [m.copyWith(sets: m.working.toList())];
    final s = out.single.sets.firstOrNull;
    if (!fits() && s != null && (s.sec != null || s.km != null)) {
      final sec = s.perSide ? budget ~/ 2 : budget;
      out = [
        out.single.copyWith(sets: [
          SetSpec(
              type: s.type,
              sec: s.sec == null ? null : sec,
              // Without a time the pace is not known; the same rough one as in [sessionSeconds].
              km: s.sec == null ? (sec / _perKm * 10).floor() / 10 : null,
              weight: s.weight,
              rpe: s.rpe,
              perSide: s.perSide),
        ]),
      ];
    }
  }
  return _tidyGroups(out);
}

List<SessionMove> _tidyGroups(List<SessionMove> moves) => [
      for (var i = 0; i < moves.length; i++)
        moves[i].group.isEmpty ||
                (i > 0 && moves[i - 1].group == moves[i].group) ||
                (i + 1 < moves.length && moves[i + 1].group == moves[i].group)
            ? moves[i]
            : moves[i].copyWith(group: ''),
    ];

/// "Only 10 minutes": warm-up only for the first move. It counts as a done day, but not for records; mark the
/// session as small.
List<SessionMove> tenMinutes(List<SessionMove> moves) => minutesSession([
      for (final (i, m) in moves.indexed) i == 0 ? m : m.copyWith(sets: m.working.toList()),
    ], 10);

/// Swaps what [injuries] block, or what [available] rules out, and leaves out what has no replacement. A swapped
/// move has no weight, because the old one says nothing about it.
List<SessionMove> safeSession(List<SessionMove> moves, Iterable<Injury> injuries, {bool Function(ExerciseRow)? available}) {
  final list = injuries.toList();
  final used = {for (final m in moves) m.exercise.id};
  final out = <SessionMove>[];
  for (final m in moves) {
    if (!isBlocked(m.exercise, list) && (available == null || available(m.exercise))) {
      out.add(m);
      continue;
    }
    final other = replacementsFor(m.exercise, list, available: available, count: 1, skip: used).firstOrNull;
    if (other == null) continue;
    used.add(other.id);
    final timed = other.mode.isNotEmpty;
    final fits = timed == m.exercise.mode.isNotEmpty;
    out.add(SessionMove(
      other,
      [
        for (final s in m.working)
          fits
              ? s.withWeight(null, keepRpe: false)
              : timed
                  ? SetSpec(sec: other.mode == 'cardio' ? 600 : 30)
                  : const SetSpec(reps: 10),
      ],
      rest: m.rest,
      group: m.group,
    ));
  }
  return _tidyGroups(out);
}

/// The session of a day under its status and the open injuries, without any AI. Empty means no training.
List<SessionMove> sessionForDay(List<SessionMove> moves, DayStatus status, Iterable<Injury> injuries,
        {bool lb = false, bool Function(ExerciseRow)? available}) =>
    switch (dayRules[status]!.training) {
      TrainingRule.none => const [],
      TrainingRule.asPlanned || TrainingRule.safeOnly => safeSession(moves, injuries, available: available),
      TrainingRule.light => lightSession(safeSession(moves, injuries, available: available), lb: lb),
      TrainingRule.noMachines => safeSession(moves, injuries, available: available ?? fitsTravel),
    };

// ---------- hard limits for sessions written by the AI ----------

enum SessionFault { noTraining, blocked, tooHeavy, noRepetitions }

typedef SessionProblem = ({SessionFault fault, String exercise, num? weight, num? limit});

/// What is known of an exercise before today: the heaviest working set and the best estimated 1RM. Weight 0 means it
/// was done without weight; leave out an exercise nothing is known about.
typedef LastLoad = ({num weight, num oneRm});

/// How far a load may rise over everything lifted before: ten percent, or five kilograms for small weights. A
/// border against mistakes; how much is wise is the AI's decision below it.
const maxJump = 1.10, maxJumpKg = 5;

/// Checks a session of the AI against the limits it may never pass. During a comeback nothing may be heavier than
/// before the gap. Under normal training a load is refused when it is above both the allowed step and what the
/// best set would allow for these repetitions.
List<SessionProblem> checkSession(List<SessionMove> moves,
    {DayStatus status = DayStatus.normal,
    Iterable<Injury> injuries = const [],
    Map<String, LastLoad> last = const {},
    bool comeback = false}) {
  final out = <SessionProblem>[];
  if (dayRules[status]!.training == TrainingRule.none && moves.isNotEmpty) {
    out.add((fault: SessionFault.noTraining, exercise: '', weight: null, limit: null));
  }
  final open = injuries.toList();
  for (final m in moves) {
    final id = m.exercise.id;
    if (isBlocked(m.exercise, open)) out.add((fault: SessionFault.blocked, exercise: id, weight: null, limit: null));
    if (m.sets.any((s) => s.reps == 0 && (s.rightReps ?? 0) == 0)) out.add((fault: SessionFault.noRepetitions, exercise: id, weight: null, limit: null));
    final known = last[id];
    if (known == null || (known.weight <= 0 && !comeback)) continue;
    for (final s in m.sets) {
      final w = s.weight ?? 0;
      if (w <= known.weight) continue;
      final step = math.max(known.weight * maxJump, known.weight + maxJumpKg);
      final byReps = s.reps == null ? 0 : known.oneRm * maxJump / (1 + s.reps! / 30);
      final limit = comeback ? known.weight : math.max(step, byReps);
      // A tiny margin, because pounds become odd kilograms.
      if (w > limit + 0.01) {
        out.add((fault: SessionFault.tooHeavy, exercise: id, weight: w, limit: limit));
        break;
      }
    }
  }
  return out;
}

/// Working sets per main muscle of a list of sessions.
Map<String, int> muscleSets(Iterable<List<SessionMove>> sessions) {
  final out = <String, int>{};
  for (final s in sessions) {
    for (final m in s) {
      if (m.exercise.mode == 'cardio' || m.exercise.stretch) continue;
      out[m.exercise.muscle] = (out[m.exercise.muscle] ?? 0) + m.working.length;
    }
  }
  return out;
}

/// Whether a changed week keeps the goal: per muscle at most one working set less or more than planned.
bool keepsGoal(Map<String, int> planned, Map<String, int> changed) =>
    {...planned.keys, ...changed.keys}.every((m) => ((planned[m] ?? 0) - (changed[m] ?? 0)).abs() <= 1);
