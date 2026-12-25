import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const today = '2026-12-22';

/// A valid text for a field, and texts that must be refused.
String good(String key, Field f) => switch (f.type) {
      FieldType.number || FieldType.whole => f.values.isNotEmpty ? f.values.last : numText(f.max!),
      FieldType.choice => f.values.first,
      FieldType.onOff => 'yes',
      FieldType.date => key == 'birth' ? '1995-03-21' : (key == 'since' ? '2026-12-01' : '2026-12-30'),
      FieldType.time => '07:30',
      FieldType.text => 'متن',
      FieldType.list => f.values.isNotEmpty ? f.values.first : numText(f.max!),
      FieldType.sets => '10x40 | d:8x30',
      FieldType.tempo => '3-1-1-0',
      FieldType.ref => 'x9',
      FieldType.refs => 'x8,x9',
      FieldType.plates => '20x4,1.25x2',
      FieldType.ramp => '50x8,70x5',
    };

List<(String, Fault)> broken(Field f) => switch (f.type) {
      FieldType.number || FieldType.whole => [
          ('زیاد', Fault.notANumber),
          ('ten', Fault.notANumber),
          ('1,5', Fault.notANumber),
          ('10 stone', Fault.wrongUnit),
          (numText(f.values.isNotEmpty ? 77 : f.max! + 1), f.values.isNotEmpty ? Fault.notAChoice : Fault.outOfRange),
          if (f.values.isEmpty) (numText(f.orZero && f.min! > 1 ? 1 : (f.orZero ? -1 : f.min! - 1)), Fault.outOfRange),
          if (f.type == FieldType.whole) ('1.5', Fault.notWhole),
        ],
      FieldType.choice => [('nonsense', Fault.notAChoice)],
      FieldType.onOff => [('maybe', Fault.notAChoice), ('1', Fault.notAChoice)],
      FieldType.date => [('2026-02-30', Fault.badDate), ('tomorrow', Fault.badDate), ('22/12/2026', Fault.badDate)],
      FieldType.time => [('25:00', Fault.badTime), ('noon', Fault.badTime)],
      FieldType.text => [('x' * (f.most! + 1), Fault.tooLong)],
      FieldType.list => f.values.isNotEmpty ? [('nonsense', Fault.notAChoice)] : [('a lot', Fault.notANumber), ('9999', Fault.outOfRange)],
      FieldType.sets => [('3x10x40', Fault.badSets), ('some', Fault.badSets), ('0x40', Fault.badSets)],
      FieldType.tempo => [('slow', Fault.badTempo)],
      FieldType.ref => [('a b', Fault.badReference)],
      FieldType.refs => [('a b,c', Fault.badReference), ('a,a', Fault.twice)],
      FieldType.plates => [('20', Fault.badText), ('20x99', Fault.outOfRange)],
      FieldType.ramp => [('50', Fault.badText), ('99x5', Fault.outOfRange)],
    };

Map<String, Object?> goodItem(Items i, int n) => switch (i) {
      Items.refs => {'ref': 's$n'},
      Items.exercises => {'n': 'Leg Press', 'sets': '10x100'},
      Items.foods => {'n': 'برنج', 'amt': 200, 'unit': 'g', 'kcal': 260},
      Items.steps => {'n': 'Burpee', 'amt': 40, 'rest': 20},
      Items.none => throw StateError('no items'),
    };

/// The smallest valid action for one value of the choosing field.
Map<String, Object?> sample(ActionRow row, String chosen) {
  final fields = <String, String>{};
  final out = <String, Object?>{'op': row.op};
  if (row.choose.isNotEmpty) fields[row.choose] = chosen;
  void need(String n) {
    final x = n.split('|').first;
    switch (x) {
      case 'ref':
        out['ref'] = 'r1';
      case 'date':
        out['date'] = today;
      case 'scope':
        out['scope'] = 'always';
      case 'items':
        out['items'] = [goodItem(row.items, 1)];
      case 'items2':
        out['items'] = [goodItem(row.items, 1), goodItem(row.items, 2)];
      case 'any':
        if (fields.keys.any((k) => k != row.choose)) return;
        final e = row.fields.entries.firstWhere((e) => e.key != row.choose && !e.key.contains('*'));
        fields[e.key] = good(e.key, e.value);
      default:
        fields.putIfAbsent(x, () => good(x, row.fields[x]!));
    }
  }

  [...?row.needs[''], ...?row.needs[chosen]].forEach(need);
  if (row.op == 'log_entry' && fields.containsKey('value') || (row.op == 'log_entry' && chosen == 'circuit')) {
    final keys = logValues[chosen]!;
    final key = keys.keys.first;
    if (key.isNotEmpty) fields['key'] = key;
    if (fields.containsKey('value')) fields['value'] = good('value', keys[key]!);
  }
  if (row.op == 'set_training_rules') out['ref'] = 'x1';
  if (row.op == 'edit_health') fields['value'] = '5';
  if (row.op == 'edit_health' && chosen == 'end') fields.remove('value');
  if (row.op == 'edit_food_library' && chosen == 'create') out['items'] = [goodItem(Items.foods, 1)];
  out['f'] = [for (final e in fields.entries) {'k': e.key, 'v': e.value}];
  return out;
}

List<String> choices(ActionRow r) => r.choose.isEmpty ? const [''] : r.fields[r.choose]!.values;

Map<String, Object?> withField(Map<String, Object?> a, String key, Object? value) => {
      ...a,
      'f': [
        for (final x in a['f'] as List? ?? const [])
          if ((x as Map)['k'] != key) x,
        {'k': key, 'v': value},
      ],
    };

List<Fault> faults(Object? raw, {bool fromModel = false, KnownRef? known}) =>
    [for (final p in checkAction(raw, today: today, fromModel: fromModel, known: known).problems) p.fault];

Map<String, Object?> action(String op, {Map<String, Object?> f = const {}, Map<String, Object?> more = const {}}) =>
    {'op': op, ...more, 'f': [for (final e in f.entries) {'k': e.key, 'v': e.value}]};

void main() {
  test('all 33 operations of the design are there, each with a topic, a line and what it touches', () {
    expect(actionCatalog, hasLength(33));
    for (final r in actionRows) {
      expect(r.about, isNotEmpty);
      if (r.owner != Owner.server && r.op != 'open_page') expect(r.touches, isNotEmpty, reason: r.op);
      if (r.choose.isNotEmpty) {
        expect(r.fields[r.choose]?.values, isNotEmpty, reason: r.op);
        expect(r.needs.keys.where((k) => k.isNotEmpty && !choices(r).contains(k)), isEmpty, reason: r.op);
        expect(r.also.keys.where((k) => k.isNotEmpty && !choices(r).contains(k)), isEmpty, reason: r.op);
      }
      for (final n in [...r.needs.values, ...r.also.values].expand((x) => x).expand((x) => x.split('|'))) {
        expect(const {'ref', 'date', 'scope', 'items', 'items2', 'any'}.contains(n) || r.fields.containsKey(n), isTrue, reason: '${r.op} $n');
      }
    }
    expect(actionCatalog['set_day_status']!.fields['status']!.values, [for (final s in DayStatus.values) s.name]);
    expect(actionCatalog['set_injury']!.fields['area']!.values, injuryAreas.keys.toList());
    expect(actionCatalog['set_injury']!.fields['level']!.values, [for (final l in InjuryLevel.values) l.name]);
    expect(actionCatalog['set_profile']!.fields['tone']!.values, [for (final t in Tone.values) t.name]);
    expect(actionCatalog['fix_entry']!.fields['kind']!.values, [for (final t in SetType.values) t.name]);
    expect(actionCatalog['set_reminders']!.fields['kind']!.values, [for (final r in Reminder.values) r.name, 'custom']);
  });

  test('every value of every operation has a valid form, and writing it again changes nothing', () {
    for (final r in actionRows) {
      for (final c in choices(r)) {
        final raw = sample(r, c);
        final check = checkAction(raw, today: today, fromModel: false);
        expect(check.problems, isEmpty, reason: '${r.op} $c $raw');
        final again = checkAction(check.action!.toJson(), today: today, fromModel: false);
        expect(again.problems, isEmpty, reason: '${r.op} $c');
        expect(canonicalJson(again.action!.toJson()), canonicalJson(check.action!.toJson()));
      }
    }
  });

  test('every field takes a good value and refuses each wrong one: text for number, wrong unit, out of range', () {
    var tried = 0;
    for (final r in actionRows) {
      // An action that takes every field, so that only the value can be the reason.
      final open = choices(r).firstWhere(
          (c) => r.choose.isEmpty || r.needs[c] == null || const {'create', 'start', 'open'}.contains(c) || r.needs[c]!.contains('any'),
          orElse: () => '');
      for (final e in r.fields.entries) {
        if (e.key == r.choose) {
          expect(faults(action(r.op, f: {e.key: 'nonsense'})), contains(Fault.notAChoice), reason: r.op);
          continue;
        }
        if (r.op == 'log_entry' && e.key == 'value') continue;
        final key = switch (e.key) { 'muscle_sets:*' => 'muscle_sets:quads', 'lift_goal:*' => 'lift_goal:x1', 'answer:*' => 'answer:goal', _ => e.key };
        final host = choices(r).firstWhere((c) => r.needs[c]?.any((n) => n.split('|').contains(e.key)) ?? false, orElse: () => open);
        final base = sample(r, host.isEmpty ? choices(r).first : host);
        // Which keys fit depends on the kind; that has its own test.
        if (r.op != 'log_entry' || key != 'key') {
          expect(faults(withField(base, key, good(key, e.value))).where((f) => f != Fault.contradiction && f != Fault.missing && f != Fault.notAllowed), isEmpty,
              reason: '${r.op} $key');
        }
        for (final (text, fault) in broken(e.value)) {
          expect(faults(withField(base, key, text)), contains(fault), reason: '${r.op} $key "$text"');
          tried++;
        }
        expect(faults(withField(base, key, {'a': 1})), contains(Fault.badText), reason: '${r.op} $key');
        if (!e.value.clear) expect(faults(withField(base, key, '')), contains(Fault.missing), reason: '${r.op} $key');
      }
    }
    expect(tried, greaterThan(500));
  });

  test('unknown operation, unknown key, key twice, wrong shape', () {
    expect(faults({'op': 'delete_all'}), [Fault.unknownOperation]);
    expect(faults({'op': 5}), [Fault.unknownOperation]);
    expect(faults('x'), [Fault.notAnObject]);
    for (final r in actionRows) {
      final a = sample(r, choices(r).first);
      expect(faults({...a, 'force': true}), contains(Fault.unknownKey), reason: r.op);
      expect(faults(withField(a, 'budgetToman', '5')), contains(Fault.unknownKey), reason: r.op);
      if (r.fields.isNotEmpty && (a['f'] as List).isNotEmpty) {
        expect(faults({...a, 'f': [...a['f'] as List, (a['f'] as List).first]}), contains(Fault.twice), reason: r.op);
      }
      expect(faults({...a, 'f': 'status=sick'}), contains(Fault.badText));
      if (!r.ref) expect(faults({...a, 'ref': 'r1'}), contains(Fault.notAllowed), reason: r.op);
      if (!r.date) expect(faults({...a, 'date': today}), contains(Fault.notAllowed), reason: r.op);
      if (r.items == Items.none) expect(faults({...a, 'items': [{'n': 'x'}]}), contains(Fault.notAllowed), reason: r.op);
    }
  });

  test('missing parts are refused one by one', () {
    for (final r in actionRows) {
      for (final c in choices(r)) {
        final a = sample(r, c);
        for (final n in [...?r.needs[''], ...?r.needs[c]]) {
          final names = n.split('|');
          final without = {
            for (final e in a.entries)
              if (!names.contains(e.key) && !(e.key == 'items' && names.contains('items2'))) e.key: e.value,
          };
          without['f'] = [
            for (final x in a['f'] as List)
              if (!names.contains((x as Map)['k']) && !(names.contains('any') && x['k'] != r.choose)) x,
          ];
          if (names.contains('date')) without.remove('date');
          expect(faults(without), isNotEmpty, reason: '${r.op} $c without $n');
        }
      }
    }
  });

  test('what would be ignored is refused', () {
    expect(faults(action('edit_routine', more: {'ref': 'r1'}, f: {'do': 'rename', 'name': 'پا', 'colour': 3})), [Fault.notAllowed]);
    expect(faults(action('edit_routine', more: {'ref': 'r1', 'items': [goodItem(Items.exercises, 1)]}, f: {'do': 'archive'})), [Fault.notAllowed]);
    expect(faults(action('edit_routine', more: {'ref': 'r1', 'items': [goodItem(Items.exercises, 1)]}, f: {'do': 'create', 'name': 'پا'})), [Fault.contradiction]);
    expect(faults(action('log_entry', more: {'date': today}, f: {'kind': 'water', 'value': 250, 'pulse': 60})), [Fault.notAllowed]);
  });

  test('empty parts of a strict schema mean "not given"', () {
    final a = checkAction({
      'op': 'set_plan_day', 'ref': '', 'date': '2026-12-24', 'to': '', 'scope': '', 'said': '', 'why_fa': '', //
      'f': [{'k': '', 'v': ''}],
      'items': [{'n': '', 'ref': '[s1]', 'amt': 0, 'unit': '', 'kcal': 0, 'p': 0, 'c': 0, 'fat': 0, 'sets': '', 'rest': 0, 'tempo': '', 'grp': '', 'note': ''}],
    }, today: today);
    expect(a.problems, isEmpty);
    expect(a.action!.items.single.ref, 's1');
  });

  test('an empty list of sessions is never a rest day', () {
    expect(faults(action('set_plan_day', more: {'date': today, 'items': []})), [Fault.missing]);
    expect(faults(action('set_plan_day', more: {'date': today}, f: {'rest': 'no'})), [Fault.missing]);
    expect(faults(action('set_plan_day', more: {'date': today}, f: {'rest': 'yes'})), isEmpty);
    expect(faults(action('set_plan_day', more: {'date': today, 'items': [{'ref': 's1'}]}, f: {'rest': 'yes'})), [Fault.contradiction]);
  });

  test('dates: 366 days back, 60 ahead, and a plan never in the past', () {
    List<Fault> status(String d) => faults(action('set_day_status', more: {'date': d}, f: {'status': 'rest'}));
    expect(status(addDays(today, -366)), isEmpty);
    expect(status(addDays(today, -367)), [Fault.dateOutOfRange]);
    expect(status(addDays(today, 60)), isEmpty);
    expect(status(addDays(today, 61)), [Fault.dateOutOfRange]);
    expect(status('2026-02-29'), [Fault.badDate]);
    expect(faults(action('set_plan_day', more: {'date': addDays(today, -1)}, f: {'rest': 'yes'})), [Fault.dateOutOfRange]);
    expect(faults(action('log_entry', more: {'date': addDays(today, 1)}, f: {'kind': 'water', 'value': 250})), [Fault.dateOutOfRange]);
    expect(faults(action('set_day_status', more: {'date': today, 'to': addDays(today, -1)}, f: {'status': 'rest'})), [Fault.contradiction]);
  });

  test('ids: an unknown one refuses the action', () {
    bool known(String ref, String op, String part) => ref == 's1';
    expect(faults(action('set_plan_day', more: {'date': today, 'items': [{'ref': 's1'}]}), known: known), isEmpty);
    expect(faults(action('set_plan_day', more: {'date': today, 'items': [{'ref': 's1'}, {'ref': 's9'}]}), known: known), [Fault.unknownReference]);
    // The key of a record without id.
    expect(faults(action('delete_entry', more: {'items': [{'ref': 'd:2026-12-20T08:00:00.000|weight'}, {'ref': 'at:2026-12-20T08:00:00#2'}]})), isEmpty);
    expect(faults(action('delete_entry', more: {'items': [for (var i = 0; i < 11; i++) {'ref': 'r$i'}]})), [Fault.tooMany]);
    expect(faults(action('delete_entry', more: {'items': [{'ref': 'a'}, {'ref': 'a'}]})), [Fault.twice]);
  });

  test('logged values have the limits and units of their kind', () {
    List<Fault> log(String kind, String key, Object value) =>
        faults(action('log_entry', more: {'date': today}, f: {'kind': kind, if (key.isNotEmpty) 'key': key, 'value': value}));
    for (final k in logValues.entries) {
      for (final e in k.value.entries) {
        final key = switch (e.key) { 'c*' => 'c12', 'pain_*' => 'pain_knee_l', _ => e.key };
        if (key == 'note' || k.key == 'supplement' || k.key == 'circuit') continue;
        final f = e.value;
        final ref = k.key == 'pressure' ? {'low': 80} : const <String, Object>{};
        List<Fault> run(Object v) => faults(action('log_entry', more: {'date': today}, f: {'kind': k.key, if (key.isNotEmpty) 'key': key, 'value': v, ...ref}));
        expect(run(good('value', f)), isEmpty, reason: '${k.key} $key');
        for (final u in f.units) {
          expect(run('${numText(f.max!)} $u'), isEmpty, reason: '${k.key} $key $u');
        }
        expect(run('${numText(f.max!)} lb'), [Fault.wrongUnit], reason: '${k.key} $key');
        expect(run(f.max! + 1), [Fault.outOfRange], reason: '${k.key} $key');
        expect(run('زیاد'), contains(Fault.notANumber), reason: '${k.key} $key');
      }
    }
    expect(log('checkin', 'mood', 3), [Fault.notAChoice]);
    expect(log('checkin', 'pain_tail', 3), [Fault.notAChoice]);
    expect(log('measure', 'cwaist', 3), isEmpty);
    expect(log('water', 'waist', 3), contains(Fault.notAChoice));
    // The value may stand before the kind.
    expect(faults({'op': 'log_entry', 'date': today, 'f': [{'k': 'value', 'v': '۸۲٫۴ کیلو'}, {'k': 'kind', 'v': 'weight'}]}), isEmpty);
    expect(faults(action('log_entry', more: {'date': today, 'items': [goodItem(Items.foods, 1)]}, f: {'kind': 'food', 'meal': 'lunch', 'value': 3})), [Fault.notAllowed]);
  });

  test('items: each wrong part is named', () {
    List<ActionProblem> session(Map<String, Object?> item) =>
        checkAction({'op': 'set_session', 'date': today, 'items': [item]}, today: today).problems;
    expect(session({'n': 'Squat', 'sets': '10x100', 'rest': 90, 'tempo': '31x0'}), isEmpty);
    final cases = <(Map<String, Object?>, Fault, String)>[
      ({'n': 'Squat', 'sets': '10x100 kg x'}, Fault.badSets, 'items[0].sets'),
      ({'n': 'Squat'}, Fault.missing, 'items[0].sets'),
      ({'sets': '10x100'}, Fault.missing, 'items[0].n'),
      ({'n': 'Squat', 'sets': '10x100', 'kcal': 100}, Fault.notAllowed, 'items[0].kcal'),
      ({'n': 'Squat', 'sets': '10x100', 'weight': 100}, Fault.unknownKey, 'items[0].weight'),
      ({'n': 'Squat', 'sets': '10x100', 'rest': '90'}, Fault.notANumber, 'items[0].rest'),
      ({'n': 'Squat', 'sets': '10x100', 'rest': 5}, Fault.outOfRange, 'items[0].rest'),
      ({'n': 'Squat', 'sets': '10x100', 'rest': 90.5}, Fault.notWhole, 'items[0].rest'),
      ({'n': 'Squat', 'sets': '10x100', 'grp': 'a'}, Fault.badGroup, 'items[0].grp'),
      ({'n': 'Squat', 'sets': '10x100', 'tempo': 'fast'}, Fault.badTempo, 'items[0].tempo'),
    ];
    for (final (item, fault, where) in cases) {
      final p = session(item);
      expect([for (final x in p) (x.fault, x.where)], [(fault, where)], reason: '$item');
    }
    List<Fault> groups(String letters) => faults({
          'op': 'set_session',
          'date': today,
          'items': [for (final l in letters.split('')) {'n': 'Squat', 'sets': '10x100', 'grp': l == '-' ? '' : l}],
        });
    expect(groups('aab'), [Fault.badGroup]);
    expect(groups('aaBB-ccc'), isEmpty);
    expect(groups('aa-aa'), [Fault.badGroup]);
    List<Fault> food(Map<String, Object?> i) => faults(action('log_entry', more: {'date': today, 'items': [i]}, f: {'kind': 'food', 'meal': 'lunch'}));
    expect(food({'n': 'برنج', 'amt': 200}), [Fault.missing]);
    expect(food({'n': 'برنج', 'amt': 200, 'unit': 'stone'}), [Fault.wrongUnit]);
    expect(food({'n': 'برنج', 'amt': 200, 'unit': 'g', 'kcal': 99999}), [Fault.outOfRange]);
    expect(food({'n': 'برنج', 'amt': double.nan, 'unit': 'g'}), [Fault.notANumber]);
  });

  test('rules between fields', () {
    expect(faults(action('set_targets', f: {'automatic': 'yes', 'kcal': 2000})), [Fault.contradiction]);
    expect(faults(action('set_targets', f: {'kcal': 1199})), [Fault.outOfRange]);
    expect(faults(action('set_targets', f: {'muscle_sets:wings': 10})), [Fault.unknownKey]);
    expect(faults(action('set_training_rules', f: {'step': 2.5})), [Fault.missing]);
    expect(faults(action('set_training_rules', more: {'ref': 'x'}, f: {'low': 10, 'high': 8})), [Fault.contradiction]);
    expect(faults(action('set_training_rules', f: {'rest_seconds': 0})), isEmpty);
    expect(faults(action('set_training_rules', f: {'rest_seconds': 10})), [Fault.outOfRange]);
    expect(faults(action('set_week_plan', f: {'mon': 'r1,r2', 'tue': 'rest'})), isEmpty);
    expect(checkAction(action('set_week_plan', f: {'tue': 'rest'}), today: today).action!.fields['tue'], isEmpty);
    expect(checkAction(checkAction(action('set_week_plan', f: {'tue': 'rest'}), today: today).action!.toJson(), today: today).problems, isEmpty);
    expect(faults(action('set_week_plan', f: {'mon': 'r1,r2,r3'})), [Fault.tooMany]);
    expect(faults(action('set_app_setting', f: {'trackers_on': 'fasting'})), [Fault.notAChoice]);
    expect(faults(action('set_sharing', f: {'partner_on': 'yes'})), [Fault.missing]);
    expect(faults(action('set_profile', f: {'birth': '2024-01-01'})), [Fault.dateOutOfRange]);
  });

  test('at once or with a yes: by the operation and by its values', () {
    Mode mode(String op, Map<String, Object?> f, [Map<String, Object?> more = const {}]) {
      final c = checkAction(action(op, f: f, more: more), today: today);
      expect(c.problems, isEmpty, reason: op);
      return c.action!.mode;
    }

    expect(mode('set_day_status', {'status': 'sick'}, {'date': today}), Mode.auto);
    expect(mode('set_targets', {'kcal': 2100}), Mode.ask);
    expect(mode('delete_entry', {}, {'items': [{'ref': 'a'}]}), Mode.ask);
    expect(mode('set_injury', {'do': 'open', 'area': 'knee', 'level': 'mild'}), Mode.auto);
    expect(mode('set_injury', {'do': 'close'}, {'ref': 'i1'}), Mode.ask);
    expect(mode('set_sharing', {'board': 'off'}), Mode.auto);
    expect(mode('set_sharing', {'board': 'off', 'body_fat': 'on'}), Mode.ask);
    expect(mode('set_app_setting', {'theme': 'dark'}), Mode.auto);
    expect(mode('set_app_setting', {'theme': 'dark', 'day_start': 4}), Mode.ask);
    expect(mode('edit_memory', {'do': 'remove', 'topic': 'injury'}, {'ref': 'm1'}), Mode.ask);
    expect(mode('edit_memory', {'do': 'remove'}, {'ref': 'm1'}), Mode.ask);
    expect(mode('edit_memory', {'do': 'remove', 'topic': 'preference'}, {'ref': 'm1'}), Mode.auto);
    expect(mode('edit_exercise', {'do': 'tracking', 'mode': 'time'}, {'ref': 'x'}), Mode.ask);
    expect(mode('edit_exercise', {'do': 'favourite', 'on': 'yes'}, {'ref': 'x'}), Mode.auto);
    for (final op in ['log_past_workout', 'set_week_plan', 'edit_own_menu', 'edit_health', 'edit_quit_plan', 'set_challenge', 'start_job']) {
      expect(actionCatalog[op]!.mode, Mode.ask, reason: op);
    }
  });

  test('a button of the app is not for the model', () {
    final a = action('quick_session', more: {'date': today}, f: {'mode': 'ten_minutes'});
    expect(faults(a), isEmpty);
    expect(faults(a, fromModel: true), [Fault.notForModel]);
    for (final t in Topic.values) {
      expect(describeActions(t), isNot(contains('quick_session')));
      expect('${actionSchema(topics: {t})}', isNot(contains('quick_session')));
    }
  });

  test('a group: one wrong action refuses all, at most twelve, one wish per day', () {
    final ok = action('set_plan_day', more: {'date': today}, f: {'rest': 'yes'});
    final other = action('set_plan_day', more: {'date': '2026-12-24', 'items': [{'ref': 's1'}]});
    expect(checkGroup([ok, other], today: today).actions, hasLength(2));
    final bad = checkGroup([ok, {'op': 'x'}], today: today);
    expect(bad.actions, isEmpty);
    expect(bad.problems.single.where, 'changes[1].op');
    expect(checkGroup([ok, ok], today: today).problems.single.fault, Fault.twice);
    expect(checkGroup([for (var i = 0; i < 13; i++) action('open_page', f: {'page': 'food'})], today: today).problems.single.fault, Fault.tooMany);
    expect(checkGroup(const [], today: today).problems, isNotEmpty);
    expect(touchedKeys(checkGroup([ok, other], today: today).actions), containsAll(['planMoves', 'coachDays', 'routines']));
  });

  test('side effects of the app\'s own calls are among the keys that are put back', () {
    Set<String> keys(String op) => actionCatalog[op]!.touches;
    // finishSession settles waves and offers a level up; deleteSession takes the offer back.
    for (final op in ['log_past_workout', 'fix_entry', 'delete_entry']) {
      expect(keys(op), containsAll(['sessions', 'progressRules', 'levelSeen', 'levelShown']), reason: op);
    }
    // The first coach routine opens its group; archiving a routine unplans it everywhere.
    expect(keys('set_session'), containsAll(['groupNames', 'collapsedGroups']));
    expect(keys('edit_routine'), containsAll(['weeklyPlan', 'planExtras', 'planMoves', 'rotationIds', 'rotationNext', 'groupNames']));
    // A setting of the week prunes old dates, a new week can create exercises, a renamed place moves its pin.
    expect(keys('set_week_plan'), containsAll(['planMoves', 'coachDays']));
    expect(keys('start_job'), contains('custom'));
    expect(keys('edit_place'), contains('exPins'));
    expect(keys('set_day_status'), containsAll(['dayStatus', 'daysOff', 'checkins']));
  });

  test('nothing the assistant must never do is in the catalogue', () {
    final all = [for (final r in actionRows) ...[r.op, ...r.fields.keys, ...r.touches]].join(' ').toLowerCase();
    for (final w in ['password', 'budget', 'provider', 'model', 'apikey', 'approve', 'signout', 'reset_data', 'shots', 'media', 'ramadan', 'passes']) {
      expect(all.contains(w), isFalse, reason: w);
    }
  });

  test('the schema is strict and names only the wanted operations', () {
    final s = actionSchema(topics: {Topic.core, Topic.food});
    final ops = ((s['properties'] as Map)['op'] as Map)['enum'] as List;
    expect(ops, containsAll(['set_day_status', 'set_targets']));
    expect(ops, isNot(contains('edit_routine')));
    expect(s['required'], (s['properties'] as Map).keys.toList());
  });

  test('size of the descriptions, by the package\'s own rough count', () {
    for (final t in Topic.values) {
      final text = describeActions(t);
      for (final r in actionRows) {
        if (r.topic == t && r.forModel) expect(text, contains('${r.op}:'));
      }
      printOnFailure('${t.name}: ${estimateTokens(text)}');
      // ignore: avoid_print
      print('tokens ${t.name}: ${estimateTokens(text)}, schema ${estimateTokens(canonicalJson(actionSchema(topics: {t})))}');
    }
    expect(estimateTokens(describeActions(Topic.core)), lessThan(900));
  });
}
