import 'dart:convert';

import 'plan_share.dart';

/// Turns the coach's week plan (or one day of it) into routines the app can import with [parsePlan].
List<PlanRoutine> coachRoutines(Map<String, dynamic> week, {int? onlyWeekday, String? onlySlot, String group = 'مربی'}) {
  final routines = <Map<String, Object?>>[];
  for (final d in (week['days'] as List?) ?? const []) {
    if (d is! Map) continue;
    final day = (d['weekday'] as num?)?.toInt();
    if (onlyWeekday != null && day != onlyWeekday) continue;
    if (onlySlot != null && (d['slot'] ?? 'single') != onlySlot) continue;
    if (d['type'] == 'rest') continue;
    final items = <Map<String, Object?>>[
      for (final e in (d['exercises'] as List?) ?? const [])
        if (e is Map) _exercise(e),
      for (final c in (d['cardio'] as List?) ?? const [])
        if (c is Map) _cardio(c),
    ];
    if (items.isEmpty) continue;
    final title = '${d['routine_name'] ?? ''}'.trim();
    final slot = switch (d['slot']) { 'am' => ' (صبح)', 'pm' => ' (عصر)', _ => '' };
    routines.add({
      'name': '${title.isNotEmpty ? title : '${d['title'] ?? 'Coach'}'}$slot',
      if (day != null) 'days': [day],
      'exercises': items,
    });
  }
  return parsePlan(jsonEncode({'program': group, 'routines': routines}));
}

/// Every working set is a hold: seconds and no reps.
bool _timed(Map e) {
  final working = [
    for (final s in (e['sets'] as List?) ?? const [])
      if (s is Map && s['kind'] != 'warmup') s,
  ];
  return working.isNotEmpty &&
      working.every((s) => ((s['sec'] as num?) ?? 0) > 0 && ((s['reps'] as num?) ?? 0) == 0);
}

Map<String, Object?> _exercise(Map e) {
  final sets = [
    for (final s in (e['sets'] as List?) ?? const [])
      if (s is Map)
        {
          'reps': (s['reps'] as num?)?.toInt() ?? 0,
          if (((s['reps_max'] as num?) ?? 0) > ((s['reps'] as num?) ?? 0)) 'repsMax': s['reps_max'],
          if (((s['weight_kg'] as num?) ?? 0) > 0) 'weight': s['weight_kg'],
          if (((s['sec'] as num?) ?? 0) > 0) 'time': s['sec'],
          'type': '${s['kind'] ?? 'normal'}',
        },
  ];
  final note = [
    '${e['name_fa'] ?? ''}',
    if ('${e['tempo'] ?? ''}'.isNotEmpty) 'tempo ${e['tempo']}',
    if (_rpe(e) != null) 'RPE ${_rpe(e)}',
    '${e['cue_fa'] ?? ''}',
    if ('${e['alt'] ?? ''}'.isNotEmpty) 'جایگزین: ${e['alt']}',
  ].where((x) => x.trim().isNotEmpty).join(' · ');
  return {
    'name': '${e['name']}',
    'sets': sets,
    if (((e['rest_sec'] as num?) ?? 0) > 0) 'rest': e['rest_sec'],
    'custom': {
      'muscle': '${e['muscle'] ?? 'abdomen'}',
      'equipment': 'Other',
      'level': 'Intermediate',
      if (_timed(e)) 'track': 'time',
    },
    if (note.isNotEmpty) 'loggingNote': note,
  };
}

num? _rpe(Map e) {
  for (final s in (e['sets'] as List?) ?? const []) {
    if (s is Map && ((s['rpe'] as num?) ?? 0) > 0) return s['rpe'] as num;
  }
  return null;
}

Map<String, Object?> _cardio(Map c) {
  final minutes = (c['minutes'] as num?)?.toInt() ?? 0;
  final km = (c['km'] as num?)?.toDouble() ?? 0;
  final note = [
    '${c['name_fa'] ?? ''}',
    '${c['intensity_fa'] ?? ''}',
    if (((c['hr_zone'] as num?) ?? 0) > 0) 'زون ضربان ${c['hr_zone']}',
    '${c['intervals_fa'] ?? ''}',
  ].where((x) => x.trim().isNotEmpty).join(' · ');
  return {
    'name': '${c['name']}',
    'sets': [
      {
        'reps': 0,
        if (minutes > 0) 'time': minutes * 60,
        if (km > 0) 'distance': km,
      },
    ],
    'custom': {'muscle': 'quads', 'equipment': 'Other', 'level': 'Intermediate', 'track': 'cardio'},
    if (note.isNotEmpty) 'loggingNote': note,
  };
}

/// Instant, offline advice for the next set from the set just done (double progression with RPE).
class SetAdvice {
  const SetAdvice(this.weightKg, this.reps, this.message);

  final double weightKg;
  final int reps;
  final String message;
}

SetAdvice? adviseNextSet({
  required double weightKg,
  required int reps,
  required double? rpe,
  int? targetReps,
  int? targetRepsMax,
  double? targetRpe,
  bool lower = false,
  double step = 2.5,
}) {
  if (reps <= 0) return null;
  final goal = targetRpe ?? 8;
  final top = targetRepsMax ?? targetReps ?? reps;
  final low = targetReps ?? reps;
  final inc = lower ? step * 2 : step;
  if (rpe == null) {
    if (reps >= top) return SetAdvice(weightKg, reps, 'RPE را هم بزن تا پیشنهاد دقیق‌تر شود. فعلاً همین وزن.');
    return null;
  }
  final diff = rpe - goal;
  if (rpe >= 10 || diff >= 1.5) {
    final w = _round(weightKg * 0.92, step);
    return SetAdvice(w, low, 'خیلی سنگین بود: وزن را به ${_fmt(w)} کم کن و فرم را حفظ کن.');
  }
  if (diff >= 0.5) {
    return SetAdvice(weightKg, (reps - 1).clamp(low, top), 'نزدیک حدت بودی؛ همین وزن، یکی کمتر یا همان تکرار.');
  }
  if (diff <= -1.5 && reps >= top) {
    final w = _round(weightKg + inc, step);
    return SetAdvice(w, low, 'سبک بود: ست بعد ${_fmt(w)} کیلو با $low تکرار.');
  }
  if (diff <= -1 && reps < top) {
    return SetAdvice(weightKg, (reps + 1).clamp(low, top), 'جا داری: همین وزن، یک تکرار بیشتر.');
  }
  if (reps >= top && diff <= -0.5) {
    final w = _round(weightKg + inc, step);
    return SetAdvice(w, low, 'بالای رنج زدی: ${_fmt(w)} کیلو را امتحان کن.');
  }
  return SetAdvice(weightKg, reps, 'عالی بود؛ همین را تکرار کن.');
}

double _round(double v, double step) => (v / step).round() * step;

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
