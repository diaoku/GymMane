import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

Injury injury(String area, InjuryLevel level, [Set<String> block = const {}]) =>
    Injury(id: 'i', area: area, since: '2026-12-01', level: level, block: block);

DayRecord day(String id, String from, String to, DayStatus s, [String at = '2026-12-20T10:00:00Z']) =>
    DayRecord(id: id, from: from, to: to, status: s, changedAt: at);

void main() {
  group('injuries', () {
    test('every load of the exercise table is known and named, and every blocked load exists', () {
      final used = {for (final e in exerciseTable.values) ...e.loads};
      expect(used.difference(loadNames.keys.toSet()), isEmpty);
      expect(loadNames.keys.toSet().difference(used), isEmpty);
      for (final a in injuryAreas.values) {
        expect(a.blockedLoads(InjuryLevel.strong).difference(used), isEmpty, reason: a.id);
      }
    });

    test('every move is either rated or a stretch', () {
      expect([for (final e in exerciseTable.values) if (e.loads.isEmpty && !e.stretch) e.name], isEmpty);
    });

    test('replacements exist, are allowed at their level, and a higher level never frees a move', () {
      for (final a in injuryAreas.values) {
        for (final id in a.instead) {
          expect(exerciseTable, contains(id), reason: a.id);
        }
        if (a.id == 'other') continue;
        for (final l in InjuryLevel.values) {
          final sheet = injurySheet(injury(a.id, l));
          expect(sheet.instead.length, greaterThanOrEqualTo(3), reason: '${a.id} ${l.name}');
          expect(sheet.instead.where((e) => isBlocked(e, [injury(a.id, l)])), isEmpty);
          expect(sheet.blocked, isNotEmpty);
          expect(sheet.signs.length, greaterThan(generalSigns.length));
          final shown = {for (final g in sheet.blocked) for (final e in g.moves) e.id, for (final e in sheet.own) e.id};
          expect(shown, {for (final e in exerciseTable.values) if (isBlocked(e, [injury(a.id, l)])) e.id});
        }
        for (final e in exerciseTable.values) {
          if (isBlocked(e, [injury(a.id, InjuryLevel.mild)])) {
            expect(isBlocked(e, [injury(a.id, InjuryLevel.strong)]), isTrue, reason: '${a.id} ${e.name}');
          }
        }
      }
    });

    test('knee: squats and jumps go, the replacement of a squat is allowed', () {
      final knee = [injury('knee', InjuryLevel.medium)];
      final squat = exerciseTable['qXTaZnJ']!;
      expect(isBlocked(squat, knee), isTrue);
      expect(isBlocked(exerciseTable['EIeI8Vf']!, knee), isFalse);
      final other = replacementsFor(squat, knee);
      expect(other, isNotEmpty);
      expect(other.any((e) => isBlocked(e, knee)), isFalse);
    });

    test('a replacement respects every open injury and the equipment', () {
      for (final a in injuryAreas.keys) {
        for (final b in injuryAreas.keys) {
          final both = [injury(a, InjuryLevel.medium), injury(b, InjuryLevel.strong)];
          for (final id in ['qXTaZnJ', 'EIeI8Vf', 'eZyBC3j', 'ila4NZS', 'A6wtbuL']) {
            final list = replacementsFor(exerciseTable[id]!, both, available: fitsTravel);
            expect(list.where((e) => isBlocked(e, both) || !fitsTravel(e)), isEmpty, reason: '$a $b $id');
          }
        }
      }
    });

    test('moves the person adds, own exercises, closed and unknown injuries', () {
      final bench = exerciseTable['EIeI8Vf']!;
      expect(isBlocked(bench, [injury('knee', InjuryLevel.mild, {'EIeI8Vf'})]), isTrue);
      final own = ExerciseRow.custom({'id': 'c1', 'n': 'حرکت من', 'p': 'quads', 'e': 'Machine'});
      expect(isBlocked(own, [injury('knee', InjuryLevel.medium)]), isTrue);
      expect(isBlocked(ExerciseRow.custom({'id': 'c2', 'n': 'Deficit Deadlift', 'p': 'back'}), [injury('lower_back', InjuryLevel.mild)]), isTrue);
      expect(openInjuries([{'id': 'a', 'area': 'knee', 'level': 'mild', 'since': '2026-01-01', 'closed': '2026-02-01'}]), isEmpty);
      final odd = openInjuries([{'id': 'a', 'area': 'knee', 'level': '?'}]).single;
      expect(odd.level, InjuryLevel.strong);
      expect(Injury.fromJson(injury('hip', InjuryLevel.mild, {'x'}).toJson())!.toJson(), injury('hip', InjuryLevel.mild, {'x'}).toJson());
      expect(areaOfPain('shoulder_l'), ('shoulder', 'left'));
      expect(areaOfPain('tail'), ('other', ''));
    });

    test('a mark holds only for this very table', () {
      expect(injuryTableVersion, hasLength(20));
      expect(injuryTableChecked(null), isFalse);
      expect(injuryTableChecked({'by': 'دکتر', 'version': 'old'}), isFalse);
      expect(injuryTableChecked({'by': '', 'version': injuryTableVersion}), isFalse);
      expect(injuryTableChecked({'by': 'دکتر', 'version': injuryTableVersion}), isTrue);
    });

    test('warning signs', () {
      for (final s in [
        'فشار قفسه‌ی سینه و تنگی نفس دارم',
        'وسط تمرین غش کردم',
        'دستم بی‌حس شده',
        'پام گزگز می‌کنه',
        'افتادم و زانوم ورم کرده',
        'تب دارم ولی می‌خوام تمرین کنم',
        'I have chest pressure',
        'تنگی نفس دارم، درد ندارم',
        'غش کردم، درد ندارم',
        'غش کردم ولی درد ندارم',
        'دستم بی‌حسه',
        'پام بی حسه',
        'سرگیجه‌ی شدید دارم',
        'خوردم زمین، مچم ورم کرده',
        'ضربه خورد به زانوم. الان ورم داره',
      ]) {
        expect(warningSignIn(s), WarningSign.clear, reason: s);
      }
      for (final s in ['درد سینه دارم', 'سینه‌ام درد می‌کنه', 'بعد از پرس سینه‌م درد گرفت', 'chest pain after bench']) {
        expect(warningSignIn(s), WarningSign.ask, reason: s);
      }
      for (final s in ['امروز حال ندارم پا بزنم', 'پرس سینه را ۸۰ کیلو زدم', 'تنگی نفس ندارم', 'تنگی نفس اصلاً ندارم', 'غش نکردم', 'سینه‌ام درد نمی‌کنه', 'امروز بی‌حس و حالم', 'تبریک!', 'زانوم درد می‌کنه', 'تخم‌مرغ خوردم']) {
        expect(warningSignIn(s), WarningSign.none, reason: s);
      }
    });
  });

  group('day status', () {
    test('every status has a rule', () => expect(dayRules.keys, DayStatus.values));

    test('the later choice wins, equal times give one answer in any order', () {
      final a = day('a', '2026-12-20', '2026-12-25', DayStatus.sick);
      final b = day('b', '2026-12-22', '2026-12-22', DayStatus.normal, '2026-12-21T10:00:00Z');
      expect(statusOn([a, b], '2026-12-21'), DayStatus.sick);
      expect(statusOn([b, a], '2026-12-22'), DayStatus.normal);
      expect(statusOn([a], '2026-12-26'), DayStatus.normal);
      final c = day('c', '2026-12-20', '2026-12-20', DayStatus.rest);
      expect(statusOn([a, c], '2026-12-20'), statusOn([c, a], '2026-12-20'));
    });

    test('sick: no training, no blame, water and medicine stay', () {
      final r = dayRules[DayStatus.sick]!;
      expect(r.training, TrainingRule.none);
      expect(r.countsForAdherence || r.countsForBoard || r.countsForReadiness || r.comeback, isFalse);
      expect(remindersOn(DayStatus.sick), containsAll([Reminder.water, Reminder.supplements, Reminder.meals]));
      for (final s in [DayStatus.sick, DayStatus.rest, DayStatus.travel, DayStatus.injured]) {
        expect(remindersOn(s), isNot(contains(Reminder.missed)));
      }
      expect(remindersOn(DayStatus.normal), Reminder.values.toSet());
    });

    test('the older map is a mirror without leading zeros, other entries stay', () {
      final out = mirrorDaysOff([
        day('a', '2026-01-05', '2026-01-06', DayStatus.injured),
        day('b', '2026-01-07', '2026-01-07', DayStatus.normal),
        day('c', '2026-01-08', '2026-01-08', DayStatus.light),
      ], {'2026-1-1': 'rest', '2026-1-7': 'sick', '2026-1-8': 'rest'});
      expect(out, {'2026-1-1': 'rest', '2026-1-5': 'injury', '2026-1-6': 'injury'});
    });

    test('older entries become records, and any new choice beats them', () {
      final old = recordsFromDaysOff({'2027-1-5': 'travel', '2026-1-4': 'injury', 'x': 'rest', '2026-1-6': '?'});
      expect([for (final r in old) (r.from, r.status)], [('2026-01-04', DayStatus.injured), ('2027-01-05', DayStatus.travel)]);
      expect(statusOn([...old, day('n', '2027-01-05', '2027-01-05', DayStatus.normal)], '2027-01-05'), DayStatus.normal);
      expect(mirrorDaysOff(old, {}), {'2027-1-5': 'travel', '2026-1-4': 'injury'});
      expect(dayRecords([for (final r in old) r.toJson()]).length, 2);
      expect(DayRecord.fromJson({'id': 'a', 'from': '2026-01-05', 'to': '2026-01-04', 'status': 'sick'}), isNull);
    });

    test('calories are not touched when ill, on a journey, a week after, or with little food logged', () {
      final r = [day('a', '2026-12-10', '2026-12-12', DayStatus.sick)];
      expect(mayAskCalories(r, '2026-12-11', loggedDaysOf14: 14), isFalse);
      expect(mayAskCalories(r, '2026-12-19', loggedDaysOf14: 14), isFalse);
      expect(mayAskCalories(r, '2026-12-20', loggedDaysOf14: 14), isTrue);
      expect(mayAskCalories(r, '2026-12-20', loggedDaysOf14: 9), isFalse);
    });
  });

  group('what counts', () {
    const v = (volume: true, records: false), both = (volume: true, records: true), none = (volume: false, records: false);

    test('warm-up for nothing, follow-ups for volume only, a leading cluster for both', () {
      const t = SetType.values;
      expect(countSets([t[1], t[0], t[2], t[2]]), [none, both, v, v]);
      expect(countSets([SetType.cluster, SetType.cluster]), [both, v]);
      expect(countSets([SetType.drop]), [both]);
      expect(countSets([SetType.normal, SetType.warmup, SetType.restPause]), [both, none, both]);
      expect(countSets([SetType.failure, SetType.restPause, SetType.normal]), [both, v, both]);
    });

    test('from memory and small sessions: volume only', () {
      expect(countLoggedSets([{'r': 5, 'w': 200, 'ap': true}, {'r': 5, 'w': 100}]), [v, both]);
      expect(countLoggedSets([{'r': 5, 'w': 200}, {'k': 1}], smallSession: true), [v, none]);
      expect(countLoggedSets([{'k': 99}, 'x']), hasLength(2));
    });
  });
}
