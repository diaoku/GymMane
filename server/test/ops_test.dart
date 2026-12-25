import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:gymmane_server/gymmane_server.dart';
import 'package:gymmane_server/src/coach/doc_patch.dart';
import 'package:gymmane_server/src/coach/ops.dart';
import 'package:test/test.dart';

import 'assistant_support.dart';

Matcher _error(String code) => throwsA(isA<CoachError>().having((e) => e.code, 'code', code));

const _day = '2026-12-25';

void main() {
  late Bench bench;
  late Coach coach;

  setUp(() async {
    bench = await Bench.make();
    bench.clock = () => DateTime.utc(2026, 12, 25, 9);
    coach = await bench.coach();
    await coach.store.write('memory', {
      'profile': {'سبک مربی': 'مؤدب (شما)', 'خالی': ''},
      'facts': [
        {'id': 'f1', 'cat': 'food', 'text': 'ماهی نه', 'at': '2026-01-01T00:00:00.000Z', 'src': 'chat', 'odd': 1},
        {'id': 'f2', 'cat': 'goal', 'text': 'قدرت', 'at': '2026-01-02T00:00:00.000Z', 'src': 'chat', 'pin': true},
      ],
      'weeks': [],
      'later': 5.0,
    });
    await coach.store.write('gyms', [{'id': 'g1', 'name': 'باشگاه', 'kind': 'gym', 'missing': [], 'extra': ['x'], 'notes': ''}]);
    await coach.store.write('checkins', [
      {'date': '2026-12-20', 'at': 'a', 'weight': 80, 'pain': [], 'note': '', 'shots': []},
      {'date': _day, 'at': 'b', 'steps': 5000, 'energy': 7, 'pain': [{'area': 'knee_l', 'level': 3, 'note': 'پله'}], 'note': 'n', 'shots': ['s.jpg']},
      {'date': '2026-12-26', 'at': 'c', 'pain': [], 'note': '', 'shots': []},
    ]);
    await coach.store.write('habits', {
      'quit': {'active': true, 'started': '2026-12-01', 'method': 'taper', 'perDay': 10.0, 'plan': {'steps': []}},
      'days': {_day: {'cig': 2, 'lastCig': '2026-12-25T05:00:00.000Z'}},
      'lastCig': '2026-12-25T05:00:00.000Z',
    });
    await coach.store.write('health', {'history': 'کمر', 'allergies': 'بادام', 'blood': []});
    await coach.store.write('reports', {'tests': [{'date': '2026-12-01', 'items': []}, {'date': '2026-12-01', 'items': [1]}]});
    await coach.store.write('push', {'subs': [{'endpoint': 'https://secret', 'keys': {}}], 'sent': {}, 'reminders': {'tz': 210, 'checkin': ''}});
    await coach.store.write('settings', {'onboarded': true, 'keys': {'jarvis': 'sk-old-key'}, 'sharePartner': true});
  });
  tearDown(() => bench.dir.delete(recursive: true));

  final cases = <String, (String doc, Map<String, Object?> op)>{
    'sleep of today': ('checkins', action('log_entry', {'kind': 'checkin', 'key': 'sleep_hours', 'value': '6.5'}, date: _day)),
    'a new check-in day': ('checkins', action('log_entry', {'kind': 'checkin', 'key': 'energy', 'value': '4'}, date: '2026-12-22')),
    'pain': ('checkins', action('log_entry', {'kind': 'checkin', 'key': 'pain_knee_l', 'value': '0'}, date: _day)),
    'caffeine': ('habits', action('log_entry', {'kind': 'habit', 'key': 'caffeine', 'value': '1'}, date: _day)),
    'cigarette': ('habits', action('log_entry', {'kind': 'cigarette', 'value': '1', 'time': '11:30'}, date: _day)),
    'craving': ('habits', action('log_entry', {'kind': 'craving', 'value': '7'}, date: '2026-12-24')),
    'fitness test': ('reports', action('log_entry', {'kind': 'test', 'key': 'plank', 'value': '90'}, date: _day)),
    'new fact': ('memory', action('edit_memory', {'do': 'add', 'text': 'صبح تمرین می‌کند', 'topic': 'schedule'})),
    'changed fact': ('memory', action('edit_memory', {'do': 'change', 'text': 'ماهی آری'}, ref: 'f1')),
    'removed fact': ('memory', action('edit_memory', {'do': 'remove'}, ref: 'f1')),
    'unpinned fact': ('memory', action('edit_memory', {'do': 'unpin'}, ref: 'f2')),
    'tone': ('memory', action('set_profile', {'tone': 'strict'})),
    'emptied answer': ('memory', action('set_profile', {'answer:سبک مربی': ''})),
    'weekly change': ('memory', action('set_targets', {'weekly_change': '-0.5'})),
    'new gym': ('gyms', action('edit_place', {'do': 'create', 'name': 'خانه', 'kind': 'home', 'extra': 'کش، دمبل'})),
    'gym equipment': ('gyms', action('edit_place', {'do': 'change', 'missing': 'هاک'}, ref: 'g1')),
    'allergy': ('health', action('edit_health', {'kind': 'allergy', 'do': 'add', 'text': 'میگو'})),
    'ended condition': ('health', action('edit_health', {'kind': 'condition', 'do': 'end'}, ref: 'history')),
    'blood value': ('health', action('edit_health', {'kind': 'blood_value', 'do': 'add', 'text': 'Ferritin', 'value': '20'})),
    'quit limit': ('habits', action('edit_quit_plan', {'do': 'change', 'daily_limit': '5'})),
    'quit stopped': ('habits', action('edit_quit_plan', {'do': 'stop'})),
    'reminder': ('push', action('set_reminders', {'kind': 'water', 'every': '3'})),
    'reminder on': ('push', action('set_reminders', {'kind': 'checkin', 'on': 'yes'})),
    'sharing': ('settings', action('set_sharing', {'board': 'no'})),
    'partner': ('settings', action('set_sharing', {'partner': 'کسی', 'partner_on': 'yes'})),
  };

  group('three times is once, and undo gives back the exact old text:', () {
    for (final MapEntry(key: name, value: (doc, op)) in cases.entries) {
      test(name, () async {
        final before = await bench.file(doc);
        await coach.makeChange('g', 0, op);
        final after = await bench.file(doc);
        expect(after, isNot(before));
        for (final c in [coach, await bench.coach()]) {
          final r = await c.makeChange('g', 0, op);
          expect([r['state'], await bench.file(doc)], ['done', after]);
        }
        await coach.undoChange('g');
        expect(await bench.file(doc), before);
        expect((await coach.undoChange('g')).single['state'], 'undone');
        expect((await coach.makeChange('g', 0, op))['state'], 'undone', reason: 'a late repeat does not bring it back');
        expect(await bench.file(doc), before);
        await coach.undoChange('g', redo: true);
        expect(await bench.file(doc), after);
      });
    }
  });

  group('the server stops', () {
    // Every write of the journal, of the change and then of its undo.
    for (final (at, before) in [(1, true), (1, false), (2, true), (2, false), (3, true), (3, false), (4, true), (4, false)]) {
      test('${before ? 'before' : 'after'} write $at of the journal: the old or the new state, and a repeat makes it whole', () async {
        for (final (doc, op) in [cases['cigarette']!, cases['changed fact']!, cases['removed fact']!]) {
          final old = await bench.file(doc);
          final dying = await bench.coach(store: DyingStore(bench.dir.path, at, before: before));
          final gid = 'g-$doc-${op.hashCode}';
          try {
            await dying.makeChange(gid, 0, op);
            await dying.undoChange(gid);
          } on Killed {
            // expected
          }
          final fresh = await bench.coach();
          expect(await bench.file('ops'), isNot(contains('"next"')));
          final now = await bench.file(doc);
          if (at <= 2) {
            // The time of a second try differs, so the number is what counts.
            await fresh.makeChange(gid, 0, op);
            if (doc == 'habits') expect(((await fresh.habits())['days'] as Map)[_day]['cig'], 3);
            if (now != old) expect(await bench.file(doc), now);
          }
          await fresh.undoChange(gid);
          expect(await bench.file(doc), old);
        }
      });
    }
  });

  test('a repeat that comes very late gets the stored result, although its date would be refused by now', () async {
    final op = action('log_entry', {'kind': 'checkin', 'key': 'energy', 'value': '4'}, date: _day);
    await coach.makeChange('g', 0, op);
    final after = await bench.file('checkins');
    bench.clock = () => DateTime.utc(2028, 6, 1, 9);
    expect((await coach.makeChange('g', 0, op))['state'], 'done');
    expect(await bench.file('checkins'), after);
    await expectLater(coach.makeChange('h', 0, op), _error('bad_action'));
  });

  test('a very old change cannot be taken back any more, but it is still made only once', () async {
    final op = cases['caffeine']!.$2;
    await coach.makeChange('g', 0, op);
    await coach.store.updateList('ops', (list) => [
          ...list,
          for (var i = 0; i < Journal.undoable; i++) {'id': 'x$i', 'i': 0, 'op': 'x', 'hash': 'x', 'doc': 'memory', 'at': 'x', 'state': 'done', 'changes': []},
        ]);
    await coach.makeChange('h', 0, cases['tone']!.$2);
    final before = await bench.file('habits');
    for (final c in [coach, await bench.coach()]) {
      await expectLater(c.undoChange('g'), _error('too_old'));
      expect((await c.makeChange('g', 0, op))['state'], 'done');
    }
    expect(await bench.file('habits'), before);
    expect((await coach.undoChange('h')).single['state'], 'undone');
  });

  test('a document that could not be written is not a change; the repeat makes it once', () async {
    final before = await bench.file('memory'), op = cases['new fact']!.$2;
    final inTheWay = Directory('${bench.dir.path}/coach/memory.json.tmp')..createSync();
    await expectLater(coach.makeChange('g', 0, op), throwsA(isA<FileSystemException>()));
    expect(await bench.file('memory'), before);
    inTheWay.deleteSync();
    await coach.editMemory({'pin': ['f1']});
    await coach.makeChange('g', 0, op);
    await coach.makeChange('g', 0, op);
    expect((await coach.memory())['facts'], hasLength(3));
  });

  test('what was changed since stays, and can follow when the person says so', () async {
    await coach.makeChange('g', 0, cases['changed fact']!.$2);
    await coach.makeChange('g', 1, cases['tone']!.$2);
    await coach.editMemory({'update': [{'id': 'f1', 'text': 'خودم نوشتم'}]});
    final out = await coach.undoChange('g');
    expect({for (final x in out) x['index']: x['kept']}, {0: ['text'], 1: isEmpty});
    Future<Object?> text() async => (((await coach.memory())['facts'] as List).first as Map)['text'];
    expect(await text(), 'خودم نوشتم');
    expect((await coach.memory())['profile'], containsPair('سبک مربی', 'مؤدب (شما)'));
    await coach.undoChange('g', force: true);
    expect(await text(), 'ماهی نه');
  });

  test('counters: only what was added goes, a later cigarette and its time stay', () async {
    await coach.makeChange('g', 0, cases['cigarette']!.$2);
    await coach.makeChange('c', 0, cases['craving']!.$2);
    await coach.logHabit({'date': _day, 'cig': 1});
    final last = (await coach.habits())['lastCig'];
    expect((await coach.undoChange('g')).single['kept'], isEmpty);
    await coach.undoChange('g', force: true);
    final h = await coach.habits();
    expect([((h['days'] as Map)[_day] as Map)['cig'], h['lastCig']], [3, last]);
  });

  test('by force at the first try: the counter still loses what was added, and only once', () async {
    await coach.makeChange('g', 0, action('log_entry', {'kind': 'cigarette', 'value': '1', 'note': 'مهمانی'}, date: '2026-12-23'));
    await coach.makeChange('h', 0, cases['cigarette']!.$2);
    await coach.logHabit({'date': _day, 'cig': 1});
    await coach.logHabit({'date': '2026-12-23', 'cig': 1, 'note': 'خانه'});
    Future<Object?> cig(String day) async => (((await coach.habits())['days'] as Map)[day] as Map)['cig'];
    await coach.undoChange('h', force: true);
    expect(await cig(_day), 3);
    // Here the note stays at first, so the same change is looked at twice.
    expect((await coach.undoChange('g')).single['kept'], isNotEmpty);
    expect(await cig('2026-12-23'), 1);
    await coach.undoChange('g', force: true);
    expect(await cig('2026-12-23'), 1);
  });

  test('undo of pain or a note on a new day leaves an ordinary check-in', () async {
    final ops = [
      action('log_entry', {'kind': 'checkin', 'key': 'pain_knee_l', 'value': '4'}, date: '2026-12-22'),
      action('log_entry', {'kind': 'checkin', 'key': 'note', 'note': 'خسته'}, date: '2026-12-22'),
    ];
    for (final (i, op) in ops.indexed) {
      final before = await bench.file('checkins');
      await coach.makeChange('g$i', 0, op);
      await coach.undoChange('g$i');
      expect(await bench.file('checkins'), before);
      await coach.makeChange('h$i', 0, op);
      await coach.checkin({'date': '2026-12-22', 'weight': 81});
      expect((await coach.undoChange('h$i')).single['kept'], isEmpty);
      expect({...(await coach.todayCheckin(date: '2026-12-22'))!}..remove('at'),
          {'date': '2026-12-22', 'pain': [], 'note': '', 'shots': [], 'weight': 81});
      await coach.store.updateList('checkins', (list) => [for (final c in list) if ((c as Map)['date'] != '2026-12-22') c]);
    }
  });

  test('a day that was new keeps what came later', () async {
    await coach.makeChange('g', 0, action('log_entry', {'kind': 'cigarette', 'value': '1'}, date: '2026-12-23'));
    await coach.logHabit({'date': '2026-12-23', 'caffeine': 2});
    await coach.undoChange('g');
    expect(((await coach.habits())['days'] as Map)['2026-12-23'], {'caffeine': 2});
  });

  test('undo of a new check-in day keeps what came later, with its date', () async {
    await coach.makeChange('g', 0, cases['a new check-in day']!.$2);
    await coach.checkin({'date': '2026-12-22', 'weight': 81});
    expect((await coach.undoChange('g')).single['kept'], isEmpty);
    final day = (await coach.store.readList('checkins')).cast<Map>().where((c) => c['date'] == '2026-12-22').single;
    expect(day, allOf(containsPair('weight', 81), containsPair('pain', isEmpty), isNot(contains('energy'))));
  });

  test('undo of a new record that was changed since leaves it whole and says so', () async {
    await coach.makeChange('g', 0, cases['new fact']!.$2);
    await coach.makeChange('p', 0, action('edit_memory', {'do': 'add', 'text': 'شنا', 'topic': 'goal'}));
    await coach.makeChange('q', 0, cases['new gym']!.$2);
    await coach.editMemory({'update': [{'id': 'g.0', 'text': 'عصر تمرین می‌کند'}], 'pin': ['p.0']});
    await coach.putGyms([for (final g in await coach.gyms()) (g as Map)['id'] == 'q.0' ? {...g, 'notes': 'طبقه‌ی دوم'} : g]);
    final before = [(await coach.memory())['facts'], await coach.gyms()];
    for (final gid in ['g', 'p', 'q']) {
      expect((await coach.undoChange(gid)).single['kept'], isNotEmpty, reason: gid);
    }
    expect([(await coach.memory())['facts'], await coach.gyms()], before);
    for (final gid in ['g', 'p', 'q']) {
      await coach.undoChange(gid, force: true);
    }
    expect([for (final f in (await coach.memory())['facts'] as List) (f as Map)['id']], ['f1', 'f2']);
    expect(await coach.gyms(), hasLength(1));
  });

  test('a pain that came back is not mixed with the old one', () async {
    await coach.makeChange('g', 0, cases['pain']!.$2);
    final pain = [{'area': 'knee_l', 'level': 6, 'note': ''}];
    await coach.checkin({'date': _day, 'pain': pain});
    expect((await coach.undoChange('g')).single['kept'], isNotEmpty);
    expect((await coach.todayCheckin(date: _day))!['pain'], pain);
  });

  test('undo of the very first record takes no later one with it, also by force', () async {
    for (final d in ['memory', 'health', 'reports', 'habits']) {
      await coach.store.write(d, <String, Object?>{});
    }
    Future<List<int>> sizes() async {
      final day = ((await coach.habits())['days'] as Map?)?[_day] as Map?;
      return [
        for (final l in [(await coach.memory())['facts'], (await coach.health())['blood'], (await coach.reports())['tests'], day?['cravings']]) (l as List?)?.length ?? 0,
      ];
    }

    final ops = [for (final k in ['new fact', 'blood value', 'fitness test']) cases[k]!.$2, action('log_entry', {'kind': 'craving', 'value': '7'}, date: _day)];
    Future<void> all(String gid) async {
      for (final (i, op) in ops.indexed) {
        await coach.makeChange('$gid$i', 0, op);
      }
    }

    await all('a');
    await coach.editMemory({'add': [{'cat': 'food', 'text': 'دومی'}]});
    for (final (i, op) in ops.indexed.skip(1)) {
      await coach.makeChange('b$i', 0, op);
    }
    expect(await sizes(), [2, 2, 2, 2]);
    for (var i = 0; i < 4; i++) {
      expect((await coach.undoChange('a$i')).single['kept'], isEmpty, reason: '$i');
      await coach.undoChange('a$i', force: true);
    }
    expect(await sizes(), [1, 1, 1, 1]);
    for (var i = 0; i < 4; i++) {
      expect((await coach.undoChange('a$i', redo: true)).single['kept'], isEmpty, reason: '$i');
    }
    expect(await sizes(), [2, 2, 2, 2]);
  });

  test('a time after midnight belongs to the end of the day, and no cigarette lies in the future', () async {
    final s = StateStore(bench.dir.path);
    await s.open();
    await s.write(jsonEncode({'sessions': [], 'dayCutoff': 4}));
    bench.clock = () => DateTime.utc(2026, 12, 25, 21, 10); // 00:40 in Tehran, still the 25th
    coach = await bench.coach();
    await coach.makeChange('g', 0, action('log_entry', {'kind': 'cigarette', 'value': '1', 'time': '00:30'}, date: _day));
    expect((await coach.habits())['lastCig'], '2026-12-25T21:00:00.000Z');
    await coach.makeChange('h', 0, action('log_entry', {'kind': 'cigarette', 'value': '1', 'time': '03:30'}, date: _day));
    expect((await coach.habits())['lastCig'], '2026-12-25T21:10:00.000Z');
  });

  test('the next allowed cigarette is told with its time zone', () {
    final t = Coach.quitToday({
      'quit': {'active': true, 'started': _day, 'plan': {'steps': [{'from_day': 1, 'to_day': 9, 'interval_min': 60}]}},
      'lastCig': '2026-12-25T05:00:00.000Z',
    }, DateTime(2026, 12, 25, 12));
    expect(t['nextAllowed'], '2026-12-25T06:00:00.000Z');
  });

  test('a card that is older than its record is refused, and nothing is changed', () async {
    final op = cases['changed fact']!.$2;
    final guard = await coach.changeGuard(op);
    await coach.editMemory({'update': [{'id': 'f1', 'text': 'تازه'}]});
    final before = await bench.file('memory');
    await expectLater(coach.makeChange('g', 0, op, guard: guard), _error('changed'));
    expect(await bench.file('memory'), before);
    expect((await coach.makeChange('g', 0, op, guard: await coach.changeGuard(op)))['state'], 'done');
  });

  test('what the server cannot do is refused, never reported as done', () async {
    final before = {for (final d in CoachStore.docs) d: await bench.file(d)};
    for (final (code, op) in [
      ('bad_action', action('reset_everything', {})),
      ('bad_action', action('edit_memory', {'do': 'add'})),
      ('not_here', action('edit_note', {'do': 'create', 'text': 'x'})),
      ('not_here', action('log_entry', {'kind': 'water', 'value': '200'}, date: _day)),
      ('not_here', action('set_challenge', {'do': 'leave'}, ref: 'x')),
      ('not_here', action('edit_place', {'do': 'change', 'bar': '15'}, ref: 'g1')),
      ('not_yet', action('set_reminders', {'kind': 'recap', 'on': 'yes'})),
      ('not_yet', action('set_reminders', {'kind': 'water', 'quiet_from': '23:00'})),
      ('no_record', action('edit_memory', {'do': 'remove'}, ref: 'nope')),
    ]) {
      await expectLater(coach.makeChange('g', 0, op), _error(code), reason: jsonEncode(op));
    }
    await coach.makeChange('g', 0, cases['tone']!.$2);
    await expectLater(coach.makeChange('g', 0, cases['sleep of today']!.$2), _error('gid_used'));
    await expectLater(coach.undoChange('unknown'), _error('no_change'));
    await expectLater(coach.makeChange('draft:j', 0, cases['tone']!.$2), _error('bad_gid'));
    for (final d in CoachStore.docs.difference({'ops', 'memory'})) {
      expect(await bench.file(d), before[d], reason: d);
    }
  });

  test('the journal holds no key and no subscription, and does not tell who is here', () async {
    for (final (i, c) in cases.values.indexed) {
      final out = await coach.makeChange('g$i', 0, c.$2).then<Object?>((x) => x, onError: (_) => null);
      expect(jsonEncode(out), isNot(contains('کسی')));
    }
    final text = await bench.file('ops');
    expect(text, allOf(isNot(contains('sk-old-key')), isNot(contains('https://secret'))));
  });

  test('a new allergy reaches every question to the model, until it is ended', () async {
    await coach.makeChange('g', 0, cases['allergy']!.$2);
    await coach.mealText('ناهار');
    expect(bench.fake.seen.last.messages.last.text, allOf(contains('بادام'), contains('میگو')));
    expect(await coach.medicalHtml(), contains('میگو'));
    await coach.makeChange('h', 0, action('edit_health', {'kind': 'allergy', 'do': 'end'}, ref: 'g.0'));
    await coach.mealText('شام');
    expect(bench.fake.seen.last.messages.last.text, isNot(contains('میگو')));
    expect(await bench.file('health'), contains('میگو'));
  });

  test('a check-in changes only the fields that are sent', () async {
    await coach.makeChange('g', 0, cases['sleep of today']!.$2);
    final c = await coach.checkin({'date': _day, 'energy': 3, 'steps': null, 'weight': 9000});
    expect(c, allOf(containsPair('energy', 3), containsPair('sleepH', 6.5), isNot(contains('steps')), isNot(contains('weight'))));
    expect([c['note'], c['pain'], c['shots']], ['n', hasLength(1), ['s.jpg']]);
    expect([for (final x in await coach.store.readList('checkins')) (x as Map)['date']], ['2026-12-20', _day, '2026-12-26']);
  });

  test('switched-off reminders stay silent', () async {
    await coach.makeChange('g', 0, action('set_reminders', {'kind': 'smoking', 'on': 'no'}));
    await coach.makeChange('g', 1, action('set_reminders', {'kind': 'training', 'on': 'no'}));
    final r = await coach.reminders();
    expect([r['smoking'], r['am'], r['pm'], r['checkin']], [false, '', '', '']);
  });

  test('500 random documents: there and back is the same text', () {
    final r = Random(7);
    Object? value(int depth) => switch (r.nextInt(depth > 2 ? 5 : 8)) {
          0 => r.nextInt(5),
          1 => r.nextInt(5) + 0.5,
          2 => ['', 'a', 'b'][r.nextInt(3)],
          3 => null,
          4 => r.nextBool(),
          5 => [for (var i = r.nextInt(3); i > 0; i--) value(depth + 1)],
          6 => [for (final id in ([1, 2, 3, 4]..shuffle(r)).take(r.nextInt(4))) {'id': 'r$id', 'v': value(depth + 1)}],
          _ => {for (final k in (['a', 'b', 'c', 'd']..shuffle(r)).take(r.nextInt(4))) k: value(depth + 1)},
        };
    for (var i = 0; i < 500; i++) {
      Map<String, Object?> doc() => {for (final k in ['x', 'y', 'z']..shuffle(r)) if (r.nextInt(4) > 0) k: value(0)};
      final a = doc(), b = doc();
      final now = jsonDecode(jsonEncode(b)) as Map<String, Object?>;
      final changes = jsonDecode(jsonEncode(diffDocs(a, b))) as List;
      expect(applyDocs(now, changes, back: true), isEmpty);
      expect(sameJson(now, a), true, reason: '${jsonEncode(a)} / ${jsonEncode(b)} / ${jsonEncode(now)}');
      expect(applyDocs(now, changes), isEmpty);
      expect(sameJson(now, b), true);
      // Edited in place, as every change here is made, the order comes back too.
      final c = jsonDecode(jsonEncode(a)) as Map<String, Object?>, text = jsonEncode(c);
      void edit(Object? v) {
        if (v is Map) {
          for (final k in v.keys.toList()) {
            r.nextInt(3) == 0 ? v.remove(k) : (r.nextInt(3) == 0 ? v[k] = value(2) : edit(v[k]));
          }
          if (r.nextInt(3) == 0) v['new'] = value(2);
        } else if (v is List && v.isNotEmpty && v.every((x) => x is Map && x['id'] != null)) {
          r.nextBool() ? v.removeAt(r.nextInt(v.length)) : v.add({'id': 'new', 'v': 1});
        }
      }

      edit(c);
      applyDocs(c, jsonDecode(jsonEncode(diffDocs(a, c))) as List, back: true);
      expect(jsonEncode(c), text);
    }
  });
}
