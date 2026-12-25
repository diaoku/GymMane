/// The same small set of inputs for the tests of the app and of the server. Both compare [runGolden] with
/// [goldenHashes], so an action, a rule or a text that behaves differently on one side fails there.
library;

import 'coach_core.dart';

const goldenToday = '2026-12-22';

const goldenActions = <Map<String, Object?>>[
  {'op': 'set_day_status', 'date': '2026-12-22', 'to': '2026-12-24', 'f': [{'k': 'status', 'v': 'sick'}], 'said': 'مریضم', 'items': [], 'ref': '', 'scope': '', 'why_fa': ''},
  {'op': 'set_plan_day', 'date': '2026-12-24', 'items': [{'ref': '[s1]', 'n': '', 'amt': 0}]},
  {'op': 'set_plan_day', 'date': '2026-12-22', 'f': [{'k': 'rest', 'v': 'yes'}]},
  {'op': 'set_plan_day', 'date': '2026-12-22', 'items': []},
  {
    'op': 'set_session',
    'date': '2026-12-23',
    'items': [
      {'n': 'Leg Press', 'sets': 'w:10x60 | 10-12x140@8 | d:12x90', 'rest': 120, 'grp': 'A'},
      {'ref': 'C5jncD2', 'sets': '۱۲x۴۰.۵', 'grp': 'a', 'tempo': '3-1-1-0'},
    ],
  },
  {'op': 'set_session', 'date': '2026-12-23', 'items': [{'n': 'Leg Press', 'sets': '3x10x140'}]},
  {'op': 'log_entry', 'date': '2026-12-22', 'f': [{'k': 'kind', 'v': 'weight'}, {'k': 'value', 'v': '82.4 kg'}]},
  {'op': 'log_entry', 'date': '2026-12-22', 'f': [{'k': 'kind', 'v': 'weight'}, {'k': 'value', 'v': '181 lb'}]},
  {'op': 'log_entry', 'date': '2026-12-22', 'f': [{'k': 'kind', 'v': 'food'}, {'k': 'meal', 'v': 'lunch'}], 'items': [{'n': 'برنج', 'amt': 200.0, 'unit': 'g', 'kcal': 260}]},
  {'op': 'set_targets', 'f': [{'k': 'kcal', 'v': '900'}]},
  {'op': 'set_targets', 'f': [{'k': 'kcal', 'v': 2150.0}, {'k': 'muscle_sets:quads', 'v': '12'}]},
  {'op': 'set_training_rules', 'f': [{'k': 'rest_seconds', 'v': '0'}, {'k': 'warmup_steps', 'v': '50x8,70x5'}]},
  {'op': 'quick_session', 'date': '2026-12-22', 'f': [{'k': 'mode', 'v': 'light'}]},
  {'op': 'wipe_everything'},
];

/// Runs the rules over fixed inputs and returns a fingerprint of each part.
Map<String, String> runGolden() {
  final actions = [
    for (final a in goldenActions)
      switch (checkAction(a, today: goldenToday)) {
        ActionCheck(action: final x?) => {'ok': x.toJson(), 'mode': x.mode.name, 'touches': x.row.touches.toList()..sort()},
        ActionCheck(:final problems) => {'no': [for (final p in problems) '${p.fault.name} ${p.where}']},
      },
  ];
  final before = {
    'routines': [{'id': 'r1', 'n': 'پا'}],
    'planMoves': {'2026-12-24': ['r1']},
    'nutrition': {'water': [{'at': '2026-12-22T10:00:00', 'ml': 250}, {'at': '2026-12-22T10:00:00', 'ml': 250.0}]},
    'rest': 90.0,
  };
  final after = {
    'routines': [{'id': 'r2', 'n': 'سینه'}, {'id': 'r1', 'n': 'پا و شکم'}],
    'planMoves': {'2026-12-22': <Object?>[]},
    'nutrition': {'water': [{'at': '2026-12-22T10:00:00', 'ml': 250}]},
    'rest': 60,
    'lengthUnits': 'cm',
  };
  final patch = diffStates(before, after);
  final injuries = [const Injury(id: 'i', area: 'knee', side: 'left', since: '2026-12-01', level: InjuryLevel.medium)];
  final session = [
    SessionMove(exerciseTable['qXTaZnJ']!, parseSets('w:10x40 | 8x102.5@8 | 8x102.5@8 | 8x102.5@8'), rest: 150),
    SessionMove(exerciseTable['wQ2c4XD']!, parseSets('10x80 | 10x80 | 10x80')),
    SessionMove(exerciseTable['leg-extension']!, parseSets('12x50 | 12x50 | d:12x35')),
    SessionMove(exerciseTable['plank-hold']!, parseSets('45s | 45s')),
  ];
  List<Object?> shown(List<SessionMove> s) => [for (final m in s) m.toJson()];
  final parts = <String, Object?>{
    'actions': actions,
    'schema': [for (final t in Topic.values) actionSchema(topics: {t})],
    'patch': patch.toJson(),
    'there': applyPatch(before, patch).state,
    'back': applyPatch(after, patch.reversed).state,
    'sessions': [
      for (final s in DayStatus.values) shown(sessionForDay(session, s, injuries)),
      for (final m in [10, 25, 40]) shown(minutesSession(session, m)),
      shown(temporaryComeback(session, lastLoads: {'qXTaZnJ': 77.5}, lb: true)),
      for (final m in session) sessionSeconds([m]),
    ],
    'injuries': injuryTableVersion,
    'orders': [
      for (final s in const ['پا را ببر پنجشنبه', 'امروز حال ندارم پا بزنم', 'پا را نبر پنجشنبه', 'ببرم پنجشنبه؟']) isOrder(s, 'set_plan_day'),
    ],
    'texts': [
      for (final t in Tone.values) say('week.adherence', t, {'done': 3, 'all': 4, 'next': 'سینه'}),
      for (final t in coachTexts.entries) [t.key, for (final x in Tone.values) t.value.of(x)],
    ],
  };
  return {for (final e in parts.entries) e.key: contentHash(e.value)};
}

/// Change these only together with a wanted change of the rules: run `dart run bin/golden.dart`.
const goldenHashes = <String, String>{
  'actions': '1c1849419b18f57f0ce4',
  'schema': 'b71fab0b01cc7517b3bf',
  'patch': 'a7a800f5e569ba853e0d',
  'there': '4a3900744837614f81b6',
  'back': '3207392d0f097aa5426f',
  'sessions': '664c357c642b099df2f6',
  'injuries': 'e2d1792d681612fbe559',
  'orders': '604e75a2fc72b884ab3d',
  'texts': '50077ed16d0b3460ca8f',
};
