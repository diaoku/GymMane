import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

SessionMove move(String id, String sets, {String group = '', int? rest}) =>
    SessionMove(exerciseTable[id]!, parseSets(sets), group: group, rest: rest);

final legs = [
  move('qXTaZnJ', 'w:10x40 | 8x100@8 | 8x100@8 | 8x100@8 | 8x100@8', rest: 150),
  move('wQ2c4XD', '10x80 | 10x80 | 10x80'),
  move('leg-extension', '12x50 | 12x50 | 12x50 | d:12x35'),
  move('C5jncD2', '12x40 | 12x40 | 12x40'),
  move('ykUOVze', '15x60 | 15x60 | 15x60'),
  move('plank-hold', '45s | 45s'),
];

num top(SessionMove m) => m.working.fold<num>(0, (a, s) => (s.weight ?? 0) > a ? s.weight! : a);

void main() {
  test('light uses the numbers of the light week', () {
    final l = lightSession(legs);
    expect(writeSets(l[0].sets), 'w:10x40 | 8x90 | 8x90');
    expect(writeSets(l[1].sets), '10x72.5 | 10x72.5');
    expect(writeSets(l[5].sets), '45s');
    expect(lighterLoad(1.5), 1.5);
    expect(lighterLoad(1), 1);
    expect(lighterLoad(100 / 2.2046226218, lb: true), closeTo(90 / 2.2046226218, 1e-9));
    for (var kg = 0.5; kg < 200; kg += 0.5) {
      expect(lighterLoad(kg), lessThanOrEqualTo(kg));
      expect(lighterLoad(kg), greaterThan(0));
    }
  });

  test('the temporary comeback is never heavier than before the gap', () {
    final c = temporaryComeback(legs, lastLoads: {'qXTaZnJ': 80, 'wQ2c4XD': 200});
    expect(top(c[0]), 80);
    expect(top(c[1]), 72.5);
    expect(checkSession(c, comeback: true, last: {'qXTaZnJ': (weight: 80, oneRm: 100)}), isEmpty);
  });

  test('minutes: supersets first, then less work, always inside the time and never heavier', () {
    final full = sessionSeconds(legs);
    final close = minutesSession(legs, (full / 60).floor() - 3);
    expect(close.any((m) => m.group.isNotEmpty), isTrue);
    expect([for (final m in close) m.working.length], [for (final m in legs) m.working.length]);
    for (var min = 5; min < 90; min += 5) {
      final s = minutesSession(legs, min);
      expect(s, isNotEmpty);
      expect(sessionSeconds(s), lessThanOrEqualTo(min * 60), reason: '$min');
      expect(s.first.exercise.id, legs.first.exercise.id);
      for (final m in s) {
        final before = legs.firstWhere((x) => x.exercise.id == m.exercise.id);
        expect(top(m), lessThanOrEqualTo(top(before)));
        if (m.group.isNotEmpty) expect(s.where((x) => x.group == m.group).length, greaterThan(1));
      }
    }
    expect(minutesSession(legs, 300), legs);
  });

  test('ten minutes, also for a single long run', () {
    expect(sessionSeconds(tenMinutes(legs)), lessThanOrEqualTo(600));
    final run = tenMinutes([move('running', '1800s')]);
    expect(run.single.sets.single.sec, 600);
    expect(tenMinutes([move('running', '8km')]).single.sets.single.km, 1.6);
  });

  test('an injury swaps what it blocks, keeps the rest and never offers a blocked move', () {
    for (final area in injuryAreas.keys) {
      for (final level in InjuryLevel.values) {
        final i = [Injury(id: 'i', area: area, since: '2026-12-01', level: level)];
        final s = safeSession(legs, i);
        expect(checkSession(s, injuries: i).where((p) => p.fault == SessionFault.blocked), isEmpty, reason: '$area ${level.name}');
        expect({for (final m in s) m.exercise.id}, hasLength(s.length));
      }
    }
    final knee = safeSession(legs, [const Injury(id: 'i', area: 'knee', since: '2026-12-01', level: InjuryLevel.medium)]);
    expect(knee.first.exercise.id, isNot('qXTaZnJ'));
    expect(knee.first.sets.every((s) => s.weight == null), isTrue);
    expect(knee.any((m) => m.exercise.id == 'wQ2c4XD'), isTrue);
  });

  test('the day status decides', () {
    expect(sessionForDay(legs, DayStatus.sick, const []), isEmpty);
    expect(sessionForDay(legs, DayStatus.normal, const []), legs);
    expect(sessionForDay(legs, DayStatus.travel, const []).every((m) => fitsTravel(m.exercise)), isTrue);
    expect(sessionForDay(legs, DayStatus.light, const []).first.working.length, 2);
  });

  test('hard limits for sessions of the AI', () {
    final last = {'qXTaZnJ': (weight: 100, oneRm: 126.7)};
    List<SessionFault> faults(String sets, {bool comeback = false, DayStatus status = DayStatus.normal}) => [
          for (final p in checkSession([move('qXTaZnJ', sets)], last: last, comeback: comeback, status: status)) p.fault,
        ];
    expect(faults('8x110'), isEmpty);
    expect(faults('8x120'), [SessionFault.tooHeavy]);
    expect(faults('2x125'), isEmpty);
    expect(faults('8x100', comeback: true), isEmpty);
    expect(faults('3x102.5', comeback: true), [SessionFault.tooHeavy]);
    expect(faults('w:3x102.5 | 8x60', comeback: true), [SessionFault.tooHeavy]);
    expect(faults('8x100', status: DayStatus.sick), [SessionFault.noTraining]);
    expect(faults('0x100'), [SessionFault.noRepetitions]);
  });

  test('keeping the goal means the same sets per muscle, one more or less', () {
    final week = muscleSets([legs]);
    expect(week['quads'], 8);
    expect(keepsGoal(week, week), isTrue);
    expect(keepsGoal(week, {...week, 'quads': 7}), isTrue);
    expect(keepsGoal(week, {...week, 'quads': 6}), isFalse);
    expect(keepsGoal(week, muscleSets([lightSession(legs)])), isFalse);
    expect(keepsGoal(const {'chest': 2}, const {}), isFalse);
  });
}
