import 'dart:math';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

SetSpec randomSet(Random r) {
  final sided = r.nextInt(8) == 0, time = r.nextInt(4) == 0, far = r.nextInt(6) == 0;
  final reps = sided || (!time && !far) || r.nextInt(5) == 0 ? 1 + r.nextInt(30) : null;
  final blank = reps != null && !sided && r.nextInt(10) == 0;
  final shown = blank ? null : reps;
  final side = !sided && (shown != null || time || far) && r.nextInt(4) == 0;
  return SetSpec(
    type: SetType.values[r.nextInt(6)],
    reps: shown,
    repsMax: shown != null && !sided && r.nextInt(3) == 0 ? shown + 1 + r.nextInt(5) : null,
    rightReps: sided ? r.nextInt(30) : null,
    weight: r.nextInt(4) == 0 ? null : [0, 2.5, 40, 82.5, 61.23496995, 135 / 2.2046226218, 100.0][r.nextInt(7)],
    rpe: r.nextBool() ? null : 6 + r.nextInt(9) / 2,
    sec: time ? 1 + r.nextInt(3600) : null,
    km: far ? (1 + r.nextInt(400)) / 10 : null,
    perSide: side,
  );
}

void main() {
  test('the example of the protocol', () {
    final sets = parseSets('w:10x40 | 8-10x80@8 | 8x82.5@9 | d:10x60 | d:12x40');
    expect(sets, const [
      SetSpec(type: SetType.warmup, reps: 10, weight: 40),
      SetSpec(reps: 8, repsMax: 10, weight: 80, rpe: 8),
      SetSpec(reps: 8, weight: 82.5, rpe: 9),
      SetSpec(type: SetType.drop, reps: 10, weight: 60),
      SetSpec(type: SetType.drop, reps: 12, weight: 40),
    ]);
    expect(writeSets(sets), 'w:10x40 | 8-10x80@8 | 8x82.5@9 | d:10x60 | d:12x40');
  });

  test('written and read again is equal: 500 random lists of all kinds', () {
    final r = Random(7);
    final kinds = <SetType>{};
    for (var i = 0; i < 500; i++) {
      final sets = [for (var n = 0; n <= r.nextInt(5); n++) randomSet(r)];
      kinds.addAll(sets.map((s) => s.type));
      final text = writeSets(sets);
      expect(parseSets(text), sets, reason: text);
      expect(writeSets(parseSets(text)), text);
    }
    expect(kinds, SetType.values.toSet());
  });

  test('spellings that mean the same', () {
    expect(parseSets('۱۰×۴۰٫۵ @ ۸'), parseSets('10x40.5@8'));
    expect(parseSets('RP: 3X100kg'), parseSets('rp:3x100'));
    expect(parseSets('12/side x 20'), parseSets('12x20/side'));
    expect(parseSets('45s/side'), const [SetSpec(sec: 45, perSide: true)]);
    expect(parseSets('5km+1800s@6'), const [SetSpec(km: 5, sec: 1800, rpe: 6)]);
    expect(parseSets('10/8x20'), const [SetSpec(reps: 10, rightReps: 8, weight: 20)]);
  });

  test('no weight said is not weight zero', () {
    expect(parseSets('10').single.weight, isNull);
    expect(parseSets('10x0').single.weight, 0);
  });

  test('unreadable text is an error, not a guess', () {
    for (final s in [
      '', ' ', '|', '10x40 |', 'ten', '3x10x40', '10x', 'x40', '10@', '10x40@11', '10x40@0', 'z:10x40', '10-8x40', '8-8', //
      '1 0x40', '10x40lb', '10x4 0', '10,5x40', '45m', '1:30', '5 km 3', '-5x40', '10x-5', '10x1001', '0s', '0km', '10+12', '10/8/side',
      '10x40 40', '*/side', '45s+30s', '10x40@8@9', 'w10x40', 'wd:10', '1000x5', '10x40;8x50', '10xNaN', 'warmup 10x40',
    ]) {
      expect(() => parseSets(s), throwsA(isA<SetTextError>()), reason: '"$s"');
    }
    expect(() => parseSets(List.filled(31, '10').join('|')), throwsA(isA<SetTextError>()));
  });

  test('what has no text is refused when writing', () {
    for (final s in const [
      SetSpec(reps: -1),
      SetSpec(reps: 10, weight: double.nan),
      SetSpec(reps: 10, weight: -5),
      SetSpec(reps: 10, repsMax: 8),
      SetSpec(repsMax: 8),
      SetSpec(rightReps: 8),
      SetSpec(reps: 10, weight: 1e-9),
      SetSpec(perSide: true),
    ]) {
      expect(() => writeSets([s]), throwsA(isA<SetTextError>()), reason: '$s');
    }
    expect(() => writeSets(const []), throwsA(isA<SetTextError>()));
  });

  test('the app JSON of planned and finished sets', () {
    expect(SetSpec.fromJson({'r': 8, 'rm': 10, 'w': 80.0, 'k': 2}), const SetSpec(type: SetType.drop, reps: 8, repsMax: 10, weight: 80));
    expect(SetSpec.fromJson({'r': 0, 'w': 0.0, 't': 45}), const SetSpec(sec: 45, weight: 0));
    expect(writeSets([SetSpec.fromJson({'r': 10, 'rl': 10, 'rr': 8, 'w': 20})]), '10/8x20');
    expect(const SetSpec(type: SetType.restPause, reps: 3, weight: 100, rpe: 9).toPlanJson(), {'r': 3, 'w': 100, 'k': 4, 'e': 9});
    for (final s in ['w:10x40', '8-10x80@8', 'f:12', 'rp:3x100', 'c:2x90', '45s', '5km+1800s']) {
      expect(SetSpec.fromJson(parseSets(s).single.toPlanJson()), parseSets(s).single);
    }
  });

  test('tempo', () {
    for (final s in ['3-1-1-0', '31x0', '4010', '3-0-X-1', '۳-۱-۱-۰']) {
      expect(isTempo(s), isTrue, reason: s);
    }
    for (final s in ['', 'slow', '3-1', '3-1-1-0-0', 'x']) {
      expect(isTempo(s), isFalse, reason: s);
    }
  });
}
