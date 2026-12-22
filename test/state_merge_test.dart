import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/services/server/state_merge.dart';

Map<String, dynamic> copy(Map<String, dynamic> s) => jsonDecode(jsonEncode(s)) as Map<String, dynamic>;

void main() {
  final base = <String, dynamic>{
    'units': 'kg',
    'rest': 90,
    'profile': {'name': 'Ali', 'w': 80, 'h': 180},
    'sessions': [
      {'d': '2026-12-01T10:00:00.000', 'dur': 60, 'ex': []},
      {'d': '2026-12-03T10:00:00.000', 'dur': 50, 'ex': []},
    ],
    'bodyweight': [
      {'d': '2026-12-01T08:00:00.000', 'kg': 80},
    ],
    'notes': [
      {'id': 'n1', 't': 'one'},
      {'id': 'n2', 't': 'two'},
    ],
    'routines': [
      {'id': 'r1', 'n': 'Push', 'ex': ['a', 'b']},
      {'id': 'r2', 'n': 'Pull', 'ex': ['c']},
    ],
    'weeklyPlan': {'1': 'r1', '3': 'r2'},
    'checkins': ['2026-12-01'],
    'nutrition': {
      'log': [
        {'id': 'f1', 'at': '2026-12-01T12:00:00.000', 'n': 'rice', 'x': 1},
      ],
      'water': [
        {'at': '2026-12-01T12:00:00.000', 'ml': 250},
      ],
      'taken': {
        '2026-12-01': ['s1'],
      },
      'goals': {'k': 2000, 'p': 100},
    },
  };

  Map<String, dynamic> merge(void Function(Map<String, dynamic>) mine, void Function(Map<String, dynamic>) theirs,
      {bool twoWay = false, bool? preferMine}) {
    final m = copy(base), t = copy(base);
    mine(m);
    theirs(t);
    final before = (jsonEncode(m), jsonEncode(t));
    final out = mergeState(twoWay ? null : copy(base), m, t, preferMine: preferMine);
    expect((jsonEncode(m), jsonEncode(t)), before, reason: 'the inputs stay as they were');
    return out;
  }

  List<Object?> field(Object? list, String key) => [for (final x in list as List) (x as Map)[key]];

  test('nothing changed gives the same state', () {
    expect(merge((_) {}, (_) {}), base);
  });

  test('new records of both sides are united and stay in time order', () {
    final out = merge((m) {
      (m['sessions'] as List).add({'d': '2026-12-05T10:00:00.000', 'dur': 1, 'ex': []});
      (m['bodyweight'] as List).add({'d': '2026-12-06T08:00:00.000', 'kg': 79});
      (m['nutrition']['log'] as List).add({'id': 'f3', 'at': '2026-12-03T12:00:00.000', 'n': 'egg'});
      (m['nutrition']['water'] as List).add({'at': '2026-12-02T09:00:00.000', 'ml': 300});
    }, (t) {
      (t['sessions'] as List).add({'d': '2026-12-04T10:00:00.000', 'dur': 2, 'ex': []});
      (t['bodyweight'] as List).add({'d': '2026-12-05T08:00:00.000', 'kg': 78});
      (t['nutrition']['log'] as List).add({'id': 'f2', 'at': '2026-12-02T12:00:00.000', 'n': 'milk'});
      (t['nutrition']['water'] as List).add({'at': '2026-12-02T10:00:00.000', 'ml': 500});
    });
    expect(field(out['sessions'], 'dur'), [60, 50, 2, 1]);
    expect(field(out['bodyweight'], 'kg'), [80, 78, 79]);
    expect(field(out['nutrition']['log'], 'id'), ['f1', 'f2', 'f3']);
    expect(field(out['nutrition']['water'], 'ml'), [250, 300, 500]);
  });

  test('a deletion on either side stays', () {
    final out = merge((m) {
      (m['notes'] as List).removeAt(0);
      (m['nutrition']['water'] as List).clear();
    }, (t) {
      (t['notes'] as List).removeAt(1);
      (t['sessions'] as List).removeAt(0);
      t['units'] = 'lb';
    });
    expect(out['notes'], isEmpty);
    expect(out['nutrition']['water'], isEmpty);
    expect(field(out['sessions'], 'dur'), [50]);
    expect(out['units'], 'lb');
  });

  test('a change beats an untouched copy and a deletion', () {
    final out = merge((m) {
      m['notes'][0]['t'] = 'changed here';
      (m['routines'] as List).removeAt(1);
      m['weeklyPlan'] = {'1': 'r1'};
    }, (t) {
      t['notes'][1]['t'] = 'changed there';
      (t['notes'] as List).removeAt(0);
      t['routines'][1]['n'] = 'Pull day';
    });
    expect(field(out['notes'], 't'), unorderedEquals(['changed here', 'changed there']));
    expect(field(out['routines'], 'n'), ['Push', 'Pull day']);
  });

  test('an empty field written by another app version is not a change that brings a deleted record back', () {
    final out = merge((m) => (m['notes'] as List).removeAt(0), (t) {
      t['notes'][0]['p'] = false;
      t['notes'][0]['m'] = [];
    });
    expect(field(out['notes'], 'id'), ['n2']);
  });

  test('both changed the same record: the phone in hand wins', () {
    final out = merge((m) => m['notes'][0]['t'] = 'mine', (t) => t['notes'][0]['t'] = 'theirs');
    expect(out['notes'][0]['t'], 'mine');
  });

  test('both changed the same record: a time of change decides', () {
    final out = merge((m) {
      m['notes'][0].addAll({'t': 'mine', 'updatedAt': '2026-12-01T10:00:00Z'});
      m['notes'][1].addAll({'t': 'mine', 'updatedAt': 1796000000001});
    }, (t) {
      t['notes'][0].addAll({'t': 'theirs', 'updatedAt': '2026-12-01T11:00:00Z'});
      t['notes'][1].addAll({'t': 'theirs', 'updatedAt': 1796000000000});
    });
    expect(field(out['notes'], 't'), ['theirs', 'mine']);
  });

  test('settings are merged one by one, body data too', () {
    final out = merge((m) {
      m['rest'] = 120;
      m['units'] = 'lb';
      m['profile']['w'] = 79;
    }, (t) {
      t['rest'] = 60;
      t['language'] = 'fa';
      t['profile']['name'] = 'Ali R';
    });
    expect([out['rest'], out['units'], out['language']], [120, 'lb', 'fa']);
    expect(out['profile'], {'name': 'Ali R', 'w': 79, 'h': 180});
  });

  test('nutrition goals are one choice', () {
    final out = merge((m) => m['nutrition']['goals'] = {'k': 1800, 'p': 100},
        (t) => t['nutrition']['goals'] = {'k': 2000, 'p': 150});
    expect(out['nutrition']['goals'], {'k': 1800, 'p': 100});
  });

  test('supplements taken on the same day are united, unticked ones stay unticked', () {
    final out = merge((m) => m['nutrition']['taken'] = {'2026-12-01': ['s2'], '2026-12-02': ['s1']},
        (t) => t['nutrition']['taken']['2026-12-01'] = ['s1', 's3']);
    expect(out['nutrition']['taken'], {
      '2026-12-01': unorderedEquals(['s2', 's3']),
      '2026-12-02': ['s1'],
    });
  });

  test('days marked as trained are united', () {
    final out = merge((m) => (m['checkins'] as List).add('2026-12-02'), (t) => t['checkins'] = ['2026-12-03']);
    expect(out['checkins'], unorderedEquals(['2026-12-02', '2026-12-03']));
  });

  group('plan', () {
    test('moves of different days are united, the same day goes to the phone in hand', () {
      final out = merge((m) => m['planMoves'] = {'2026-12-10': ['r1'], '2026-12-11': <String>[]},
          (t) => t['planMoves'] = {'2026-12-11': ['r2'], '2026-12-12': ['r2']});
      expect(out['planMoves'], {
        '2026-12-10': ['r1'],
        '2026-12-11': [],
        '2026-12-12': ['r2'],
      });
    });

    test('a routine planned here and deleted there comes back', () {
      final out = merge((m) => m['planMoves'] = {'2026-12-10': ['r2']}, (t) {
        (t['routines'] as List).removeAt(1);
        t['weeklyPlan'] = {'1': 'r1'};
      });
      expect(field(out['routines'], 'id'), ['r1', 'r2']);
      expect(out['weeklyPlan'], {'1': 'r1'});
    });

    test('an old mention of a deleted routine is dropped', () {
      final b = {
        ...copy(base),
        'planMoves': {
          '2026-12-10': ['r2'],
        },
      };
      final m = copy(b), t = copy(b);
      m['planMoves']['2026-12-10'] = ['r2', 'r1'];
      (t['routines'] as List).removeAt(1);
      t['weeklyPlan'] = {'1': 'r1'};
      t['planMoves'] = {'2026-12-10': <String>[]};
      final out = mergeState(b, m, t);
      expect(field(out['routines'], 'id'), ['r1']);
      expect(out['planMoves']['2026-12-10'], ['r1']);
    });

    test('the order of routines follows the side that moved them', () {
      List<Object?> ids(Map<String, dynamic> s) => field(s['routines'], 'id');
      void turn(Map<String, dynamic> s) => s['routines'] = (s['routines'] as List).reversed.toList();
      void add(Map<String, dynamic> s) => (s['routines'] as List).add({'id': 'r3', 'n': 'Legs'});
      expect(ids(merge(turn, add)), ['r2', 'r3', 'r1']);
      expect(ids(merge(add, turn)), ['r2', 'r3', 'r1']);
    });

    test('an ordered list is taken whole', () {
      final b = {'homeOrder': ['a', 'b', 'c']};
      final out = mergeState(b, {'homeOrder': ['c', 'a', 'b']}, {'homeOrder': ['a', 'c']});
      expect(out['homeOrder'], ['c', 'a', 'b']);
    });
  });

  group('collections the app leaves out when they are empty', () {
    final b = <String, dynamic>{
      'circuits': [
        {'id': 'c1', 'n': 'A'},
        {'id': 'c2', 'n': 'B'},
      ],
      'daysOff': {'2026-12-01': 'ill', '2026-12-02': 'ill'},
      'progressRules': {
        'bench': {'k': 1, 'lo': 6, 'hi': 8},
      },
    };

    test('all deleted here, one changed there', () {
      final t = copy(b);
      t['circuits'][1]['n'] = 'B2';
      t['daysOff']['2026-12-02'] = 'travel';
      t['progressRules']['bench']['hi'] = 10;
      final out = mergeState(b, {}, t);
      expect(field(out['circuits'], 'n'), ['B2']);
      expect(out['daysOff'], {'2026-12-02': 'travel'});
      expect(out['progressRules'], {'bench': {'k': 1, 'lo': 6, 'hi': 10}});
    });

    test('all deleted here, nothing changed there', () {
      expect(mergeState(b, {'x': 1}, copy(b)), {'x': 1});
    });

    test('first ones on both sides', () {
      final out = mergeState({}, {'passes': [{'id': 'a'}]}, {'passes': [{'id': 'b'}]});
      expect(field(out['passes'], 'id'), unorderedEquals(['a', 'b']));
    });
  });

  test('two records of the same moment are two records', () {
    final b = {
      'sessions': [
        {'d': '2026-01-01T00:00:00.000', 'n': 'run'},
        {'d': '2026-01-01T00:00:00.000', 'n': 'lift'},
      ],
    };
    final m = copy(b), t = copy(b);
    m['sessions'][1]['n'] = 'lift 2';
    (t['sessions'] as List).add({'d': '2026-01-02T00:00:00.000', 'n': 'swim'});
    expect(field(mergeState(b, m, t)['sessions'], 'n'), ['run', 'lift 2', 'swim']);
  });

  test('measures of one moment are told apart by what was measured', () {
    final out = mergeState({}, {
      'measures': [
        {'d': '2026-01-01T00:00:00.000', 'k': 'waist', 'v': 80},
      ],
    }, {
      'measures': [
        {'d': '2026-01-01T00:00:00.000', 'k': 'hip', 'v': 95},
      ],
    });
    expect(field(out['measures'], 'k'), unorderedEquals(['waist', 'hip']));
  });

  test('photos added to one workout on two devices are both kept', () {
    Map<String, dynamic> state(List<String> files) => {
          'moments': [
            for (final f in files) {'d': '2026-01-01T10:00:00.000', 'f': f},
          ],
        };
    final out = mergeState(state(['a']), state(['a', 'b']), state(['a', 'c']));
    expect(field(out['moments'], 'f'), unorderedEquals(['a', 'b', 'c']));
    expect(field(mergeState(state(['a', 'b']), state(['b']), state(['a', 'b', 'c']))['moments'], 'f'), ['b', 'c']);
  });

  test('water of a past day always has the same time, still both are kept', () {
    Map<String, dynamic> state(List<int> ml) => {
          'nutrition': {
            'water': [
              for (final x in ml) {'at': '2026-01-01T12:00:00.000', 'ml': x},
            ],
          },
        };
    final out = mergeState(state([250]), state([250, 300]), state([250, 500]));
    expect(field(out['nutrition']['water'], 'ml'), unorderedEquals([250, 300, 500]));
  });

  test('a routine reordered here and chained there is not mixed, its new name is kept', () {
    Map<String, dynamic> r(List<String> ex, {List<String>? c, String n = 'A'}) => {
          'routines': [
            {'id': 'r1', 'n': n, 'ex': ex, 'c': ?c},
          ],
        };
    final out = mergeState(r(['a', 'b', 'c']), r(['a', 'c', 'b']), r(['a', 'b', 'c'], c: ['a'], n: 'B'));
    expect(out, r(['a', 'c', 'b'], n: 'B'));
  });

  test('an edited weight or drink is not doubled, also without a common copy', () {
    Map<String, dynamic> s(num kg, int ml) => {
          'bodyweight': [
            {'d': '2026-12-01T08:13:22.123', 'kg': kg},
          ],
          'nutrition': {
            'water': [
              {'at': '2026-12-01T08:13:22.123', 'ml': ml},
            ],
          },
        };
    expect(mergeState(null, s(81, 250), s(80, 300)), s(80, 300));
    expect(mergeState(null, s(81, 250), s(80, 300), preferMine: true), s(81, 250));
  });

  test('two different workouts entered for the same moment are both kept, one edited workout is not doubled', () {
    Map<String, dynamic> s(String ex, int reps) => {
          'd': '2026-01-01T12:00:00.000',
          'dur': 3600,
          'ex': [
            {'id': ex, 's': [{'r': reps}]},
          ],
        };
    final out = mergeState({'sessions': []}, {'sessions': [s('squat', 5)]}, {'sessions': [s('bench', 5)]});
    expect(out['sessions'], hasLength(2));
    final one = mergeState({'sessions': []}, {'sessions': [s('squat', 6)]}, {'sessions': [s('squat', 5)]});
    expect(one['sessions'], [s('squat', 6)]);
  });

  test('two devices changing different things of one record keep both changes', () {
    final b = {
      'sessions': [
        {
          'd': '2026-01-01T12:00:00.000',
          'dur': 60,
          'ex': [
            {'id': 'squat', 's': [1]},
            {'id': 'bench', 's': [1]},
          ],
        },
      ],
    };
    final m = copy(b), t = copy(b);
    m['sessions'][0]['stars'] = 5;
    m['sessions'][0]['ex'][0]['s'] = [1, 2];
    t['sessions'][0]['dur'] = 70;
    t['sessions'][0]['ex'][1]['s'] = [3];
    expect(mergeState(b, m, t)['sessions'], [
      {
        'd': '2026-01-01T12:00:00.000',
        'dur': 70,
        'ex': [
          {'id': 'squat', 's': [1, 2]},
          {'id': 'bench', 's': [3]},
        ],
        'stars': 5,
      },
    ]);
  });

  test('fasts are united by their start', () {
    Map<String, dynamic> state(List<Map<String, dynamic>> log) => {
          'nutrition': {
            'fast': {'h': 16, 'log': log},
          },
        };
    final a = {'s': '2026-01-01T20:00:00.000', 'e': '2026-01-02T12:00:00.000', 'g': 16};
    final b = {'s': '2026-01-02T20:00:00.000', 'e': '2026-01-03T12:00:00.000', 'g': 16};
    final c = {'s': '2026-01-03T20:00:00.000', 'e': '2026-01-04T12:00:00.000', 'g': 16};
    final out = mergeState(state([a]), state([a, c]), state([a, b]));
    expect(out['nutrition']['fast']['log'], [a, b, c]);
  });

  group('unknown keys', () {
    test('of any shape follow the same rules', () {
      final b = <String, dynamic>{
        'future': 1,
        'futureMap': {'a': 1, 'b': {'x': 1, 'y': 1}},
        'futureList': [
          {'id': '1', 'v': 1},
        ],
        'futureLog': [
          {'what': 'a'},
        ],
        'numbers': [1, 2],
        'profile': {'name': 'A', 'new': 1},
      };
      final m = copy(b), t = copy(b);
      m['futureMap']['a'] = 2;
      m['futureList'].add({'id': '2'});
      m['futureLog'].add({'what': 'b'});
      m['numbers'] = [1, 2, 3];
      m['profile']['name'] = 'B';
      t['future'] = 2;
      t['futureMap']['b'] = {'x': 1, 'y': 2};
      t['futureList'].add({'id': '3'});
      t['futureLog'].add({'what': 'c'});
      t['numbers'] = [1];
      t['profile']['new'] = 2;
      t['only there'] = {'deep': [true, null]};
      final out = mergeState(b, m, t);
      expect(out['future'], 2);
      expect(out['futureMap'], {'a': 2, 'b': {'x': 1, 'y': 2}});
      expect(field(out['futureList'], 'id'), unorderedEquals(['1', '2', '3']));
      expect(field(out['futureLog'], 'what'), unorderedEquals(['a', 'b', 'c']));
      expect(out['numbers'], [1, 2, 3]);
      expect(out['profile'], {'name': 'B', 'new': 2});
      expect(out['only there'], {'deep': [true, null]});
    });

    test('one record inside an unknown map is never put together from halves', () {
      final b = {'x': {'a': 1, 'b': 1}};
      expect(mergeState(b, {}, {'x': {'a': 1, 'b': 2}}), {'x': {'a': 1, 'b': 2}});
    });

    test('a value that changes its type does not break anything', () {
      final b = {'x': [1], 'y': {'a': 1}, 'z': 1};
      final out = mergeState(b, {'x': {'k': 1}, 'y': 5, 'z': null}, {'x': [1, 2], 'y': {'a': 2}, 'z': [1]});
      expect(out, {'x': {'k': 1}, 'y': 5, 'z': null});
    });
  });

  group('open workout', () {
    Map<String, dynamic> live(String ex, int done) => {
          'live': {
            'ex': [
              {'id': ex, 's': done},
            ],
            'r': 'r1',
          },
          'liveElapsed': done,
          'livePaused': false,
        };

    test('of this phone is never replaced', () {
      for (final b in [null, copy(base), {...copy(base), ...live('a', 1)}]) {
        for (final other in [live('b', 9), <String, dynamic>{}]) {
          final out = mergeState(b, {...copy(base), ...live('a', 3)}, {...copy(base), ...other, 'units': 'lb'});
          expect(out['live'], live('a', 3)['live']);
          expect(out['liveElapsed'], 3);
        }
      }
    });

    test('finished here stays finished', () {
      final b = {...copy(base), ...live('a', 1)};
      final out = mergeState(b, copy(base), {...copy(base), ...live('a', 1), 'units': 'lb'});
      expect(out.keys.where(liveKeys.contains), isEmpty);
    });

    test('of another device is kept', () {
      final out = mergeState(copy(base), copy(base)..['rest'] = 1, {...copy(base), ...live('b', 2)});
      expect(out['live'], live('b', 2)['live']);
    });
  });

  test('a sauna ended on another device stays ended, one of this phone goes on', () {
    final b = {'recoveryLive': {'k': 'sauna', 'c': 1}};
    expect(mergeState(b, {...copy(b), 'rest': 1}, {}), {'rest': 1});
    expect(mergeState(b, {'recoveryLive': {'k': 'sauna', 'c': 2}}, {'recoveryLive': {'k': 'sauna', 'c': 3}}),
        {'recoveryLive': {'k': 'sauna', 'c': 2}});
  });

  group('without a common copy', () {
    test('nothing is lost and the server decides about settings', () {
      final out = merge((m) {
        m['units'] = 'lb';
        m['onboarded'] = false;
        m['sessions'] = [
          {'d': '2026-12-09T10:00:00.000', 'dur': 9},
        ];
      }, (t) => t['onboarded'] = true, twoWay: true);
      expect(out['units'], 'kg');
      expect(out['onboarded'], isTrue);
      expect(field(out['sessions'], 'dur'), [60, 50, 9]);
    });

    test('or the phone, when asked', () {
      expect(merge((m) => m['units'] = 'lb', (_) {}, twoWay: true, preferMine: true)['units'], 'lb');
    });
  });

  test('merging again changes nothing', () {
    final m = copy(base)..['rest'] = 1;
    (m['notes'] as List).add({'id': 'n9'});
    final t = copy(base)..['units'] = 'lb';
    (t['notes'] as List).add({'id': 'n8'});
    final once = mergeState(base, m, t);
    expect(sameJson(mergeState(base, once, t), once), isTrue);
    expect(sameJson(mergeState(t, once, t), once), isTrue);
  });

  test('60 and 60.0 are the same number', () {
    expect(sameJson({'a': 60, 'b': [1]}, {'b': [1.0], 'a': 60.0}), isTrue);
    expect(sameJson({'a': null}, {'b': null}), isFalse);
  });

  test('a large state is merged in reasonable time', () {
    Map<String, dynamic> many(int from, int to) => {
          'nutrition': {
            'log': [
              for (var i = from; i < to; i++) {'id': 'f$i', 'at': DateTime(2020).add(Duration(hours: i)).toIso8601String()},
            ],
          },
        };
    final watch = Stopwatch()..start();
    final out = mergeState(null, many(0, 20000), many(10000, 30000));
    expect((out['nutrition']['log'] as List).length, 30000);
    expect(field(out['nutrition']['log'], 'id').last, 'f29999');
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
