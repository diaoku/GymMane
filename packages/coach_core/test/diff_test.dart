import 'dart:convert';
import 'dart:math';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// What a stored patch or state looks like after a trip through a file.
Map<String, Object?> trip(Object? v) => (jsonDecode(jsonEncode(v)) as Map).cast<String, Object?>();

class RandomState {
  RandomState(int seed) : r = Random(seed);

  final Random r;

  T pick<T>(List<T> l) => l[r.nextInt(l.length)];
  num number() => pick<num>([0, 1, 5, 5.0, 2.5, 82.4, -3, 1200]);
  Object? scalar() => pick<Object?>([number(), 'x', 'پا', '', true, false, null, number()]);
  String day() => '2026-12-${'${1 + r.nextInt(28)}'.padLeft(2, '0')}';

  Map<String, Object?> record(String id) => {
        if (r.nextBool()) 'id': id else 'at': '2026-12-01T10:0${r.nextInt(3)}:00',
        for (var i = 0; i < r.nextInt(4); i++) pick(['n', 'v', 'k', 'm']): r.nextInt(5) == 0 ? {'a': scalar()} : scalar(),
        if (r.nextInt(3) == 0) 's': [for (var i = 0; i < r.nextInt(3); i++) {'r': number(), 'w': number()}],
      };

  List<Object?> records() => [for (var i = 0; i < r.nextInt(6); i++) record('r$i')]..shuffle(r);
  List<Object?> names() => {for (var i = 0; i < r.nextInt(5); i++) 'n${r.nextInt(6)}'}.toList();

  Map<String, Object?> state() => {
        for (final k in ['theme', 'units', 'rest', 'dark', 'lengthUnits', 'later'])
          if (r.nextBool()) k: scalar(),
        for (final k in ['sessions', 'routines', 'coachLog', 'injuries'])
          if (r.nextInt(3) > 0) k: records(),
        for (final k in ['archived', 'homeOrder', 'checkins'])
          if (r.nextInt(3) > 0) k: names(),
        for (final k in ['planMoves', 'coachDays'])
          if (r.nextInt(3) > 0) k: {for (var i = 0; i < r.nextInt(4); i++) day(): names()},
        if (r.nextBool()) 'daysOff': {for (var i = 0; i < r.nextInt(3); i++) day(): 'sick'},
        if (r.nextBool()) 'goals': {for (var i = 0; i < r.nextInt(3); i++) 'e$i': {'t': number(), 'd': scalar()}},
        if (r.nextInt(4) > 0)
          'nutrition': {
            if (r.nextBool()) 'log': records(),
            if (r.nextBool()) 'water': records(),
            if (r.nextBool()) 'goals': {'k': number(), 'p': number()},
            if (r.nextBool()) 'trackers': names(),
            if (r.nextBool()) 'taken': {for (var i = 0; i < r.nextInt(3); i++) day(): names()},
          },
      };

  /// A state that grew out of [s]: mostly the same records.
  Map<String, Object?> next(Map<String, Object?> s) {
    if (r.nextInt(5) == 0) return state();
    final other = state(), out = trip(s);
    for (final k in {...out.keys, ...other.keys}.toList()) {
      final choice = r.nextInt(6);
      if (choice == 0) out.remove(k);
      if (choice == 1 && other.containsKey(k)) out[k] = other[k];
      if (choice > 1 && out[k] is List) {
        final l = [...out[k] as List];
        if (l.isNotEmpty && r.nextBool()) l.removeAt(r.nextInt(l.length));
        if (r.nextBool() && other[k] is List) l.addAll((other[k] as List).take(2));
        if (r.nextInt(3) == 0) l.shuffle(r);
        out[k] = l;
      }
    }
    return out;
  }
}

void main() {
  group('canonical', () {
    test('numbers and empty fields', () {
      expect(canonicalJson({'b': 5.0, 'a': 1}), '{"a":1,"b":5}');
      expect(sameContent({'a': 60}, {'a': 60.0, 'b': '', 'c': null, 'd': <Object?>[], 'e': {'f': null}}), isTrue);
      expect(sameContent({'a': false}, {}), isFalse);
      expect(sameContent({'a': 0}, {}), isFalse);
      expect(canonicalJson(-0.0), '0');
      expect(numText(1e21), '1e+21');
      expect(numText(1700000000000000), '1700000000000000');
      expect(numText(0.1 + 0.2), '0.30000000000000004');
      expect(() => canonicalJson(double.nan), throwsArgumentError);
      expect(() => canonicalJson(double.infinity), throwsArgumentError);
      expect(() => canonicalJson(DateTime(2026)), throwsArgumentError);
    });

    test('an empty day of the plan is a rest day, a missing one is the normal week', () {
      expect(sameContent({'planMoves': {'2026-12-22': <Object?>[]}}, {'planMoves': {}}), isFalse);
      expect(sameContent({'coachDays': {'2026-12-22': <Object?>[]}}, {}), isFalse);
      expect(sameContent({'nutrition': {'trackers': <Object?>[]}}, {'nutrition': {}}), isFalse);
      expect(sameContent({'planMoves': {}}, {}), isTrue);
    });

    test('a list keeps its positions', () {
      expect(sameContent({'l': [null, 1]}, {'l': [1]}), isFalse);
      expect(sameContent({'l': [<String, Object?>{}, 1]}, {'l': [1]}), isFalse);
    });

    test('the fingerprint is fixed: app and server must compute this very value', () {
      expect(contentHash({'b': [1, 2.5, 'پا'], 'a': true}), contentHash({'a': true, 'b': [1.0, 2.5, 'پا'], 'c': ''}));
      expect(contentHash({'a': 1}), '015abd7f5cc57a2dd94b');
    });
  });

  test('500 random states: there and back gives the same content, also through JSON', () {
    for (var seed = 0; seed < 500; seed++) {
      final r = RandomState(seed);
      final a = trip(r.state()), b = trip(r.next(a));
      final ca = canonicalJson(a), cb = canonicalJson(b);
      final patch = Patch.fromJson(trip(diffStates(a, b).toJson()));
      final there = applyPatch(a, patch);
      expect(there.conflicts, isEmpty, reason: 'seed $seed');
      expect(canonicalJson(there.state), cb, reason: 'seed $seed');
      final back = applyPatch(there.state, patch.reversed);
      expect(back.conflicts, isEmpty, reason: 'seed $seed');
      expect(canonicalJson(back.state), ca, reason: 'seed $seed');
      expect(canonicalJson(a), ca, reason: 'the given state was changed, seed $seed');
      expect(canonicalJson(applyPatch(back.state, patch.reversed).state), ca, reason: 'undo twice, seed $seed');
    }
  });

  test('undo removes keys that were not there before', () {
    final a = <String, Object?>{'theme': 'dark'};
    final b = {
      'theme': 'dark',
      'lengthUnits': 'cm',
      'circuits': [{'id': 'c1'}],
      'nutrition': {'log': [{'id': 'f1'}]},
    };
    final p = diffStates(a, b);
    expect(jsonEncode(applyPatch(applyPatch(a, p).state, p.reversed).state), jsonEncode(a));
  });

  test('undo of a new rest day gives back the normal week, and of a normal week the rest day', () {
    final rest = {'planMoves': {'2026-12-24': <Object?>[]}}, normal = {'planMoves': <String, Object?>{}};
    for (final (a, b) in [(rest, normal), (normal, rest)]) {
      final p = Patch.fromJson(trip(diffStates(a, b).toJson()));
      expect(p.isEmpty, isFalse);
      expect(canonicalJson(applyPatch(b, p.reversed).state), canonicalJson(a));
    }
  });

  test('a value changed later stays, the rest goes back, and force overrides', () {
    final a = trip({'rest': 90, 'theme': 'dark', 'routines': [{'id': 'r1', 'n': 'پا'}]});
    final b = trip({'rest': 120, 'theme': 'light', 'routines': [{'id': 'r1', 'n': 'پا'}, {'id': 'r2', 'n': 'تازه'}]});
    final p = diffStates(a, b);
    final later = trip(b)
      ..['rest'] = 60
      ..['units'] = 'kg';
    (later['routines'] as List).add({'id': 'r3'});
    final back = applyPatch(later, p.reversed);
    expect(back.state['rest'], 60);
    expect(back.state['theme'], 'dark');
    expect(back.state['units'], 'kg');
    expect([for (final r in back.state['routines'] as List) (r as Map)['id']], ['r1', 'r3']);
    expect(back.conflicts.single.change.key, 'rest');
    final forced = applyPatch(later, p.reversed, force: {back.conflicts.single.index});
    expect(forced.state['rest'], 90);
  });

  test('a record deleted later is reported and not brought back changed', () {
    final a = trip({'bodyweight': [{'d': '2026-12-20T08:00:00', 'kg': 82}]});
    final b = trip({'bodyweight': [{'d': '2026-12-20T08:00:00', 'kg': 81}]});
    final p = diffStates(a, b);
    final back = applyPatch({'bodyweight': <Object?>[]}, p.reversed);
    expect(back.conflicts, hasLength(1));
    expect(back.state['bodyweight'], isEmpty);
  });

  test('two equal sips of one minute are two records', () {
    final sip = {'at': '2026-12-22T10:00:00', 'ml': 250};
    final a = trip({'nutrition': {'water': [sip, sip]}}), b = trip({'nutrition': {'water': <Object?>[]}});
    final p = diffStates(a, b);
    expect(p.changes, hasLength(2));
    expect(canonicalJson(applyPatch(a, p).state), canonicalJson(b));
    expect(canonicalJson(applyPatch(b, p.reversed).state), canonicalJson(a));
  });

  test('order comes back', () {
    Map<String, Object?> of(String s) => {'routines': [for (final c in s.split('')) {'id': c}]};
    String order(Map<String, Object?> s) => [for (final r in s['routines'] as List) (r as Map)['id']].join();
    final p = diffStates(of('abcd'), of('dxba'));
    expect(order(applyPatch(of('abcd'), p).state), 'dxba');
    expect(order(applyPatch(of('dxba'), p.reversed).state), 'abcd');
  });

  test('only the named keys are compared', () {
    final p = diffStates({'a': 1, 'b': 1}, {'a': 2, 'b': 2}, only: {'a'});
    expect(p.topKeys, {'a'});
  });

  test('guards see a changed, a missing and an unchanged record', () {
    final s = {'routines': [{'id': 'r1', 'n': 'a'}], 'planMoves': {'2026-12-24': ['r1']}};
    final h = recordHash(s, ['routines'], 'id:r1');
    expect(recordHash({'routines': [{'n': 'a', 'id': 'r1', 'a': null}]}, ['routines'], 'id:r1'), h);
    expect(recordHash({'routines': [{'id': 'r1', 'n': 'b'}]}, ['routines'], 'id:r1'), isNot(h));
    expect(recordHash(s, ['planMoves'], '2026-12-25'), '-');
    expect(recordHash({'planMoves': {'2026-12-25': <Object?>[]}}, ['planMoves'], '2026-12-25'), isNot('-'));
  });

  test('days', () {
    expect(addDays('2026-12-31', 1), '2027-01-01');
    expect(addDays('2026-03-21', 366), '2027-03-22');
    expect(daysBetween('2026-10-24', '2026-10-26'), 2);
    expect(looseDay('2026-02-03'), '2026-2-3');
    expect(strictDay('2026-2-3'), '2026-02-03');
    expect(strictDay('2026-2-30'), isNull);
    expect(parseDay('2026-02-30'), isNull);
    expect(minuteOf('۷:۰۵'), 425);
    expect(minuteOf('24:00'), isNull);
    expect(faNum(2300), '۲٬۳۰۰');
    expect(faNum(82.4), '۸۲٫۴');
    expect(faNum(-0.5), '−۰٫۵');
    expect(wholeOf(5.0), 5);
    expect(wholeOf(5.5), isNull);
    expect(wholeOf('5'), isNull);
  });
}
