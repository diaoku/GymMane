/// Cases found by trying to break the package. Each of them failed once.
library;

import 'dart:convert';
import 'dart:math';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const today = '2026-12-22';

Map<String, Object?> trip(Object? v) => (jsonDecode(jsonEncode(v)) as Map).cast<String, Object?>();

ActionCheck check(String op, {Map<String, Object?> f = const {}, Map<String, Object?> more = const {}, String said = '', KnownRef? known}) =>
    checkAction({'op': op, ...more, 'said': said, 'f': [for (final e in f.entries) {'k': e.key, 'v': e.value}]}, today: today, known: known);

CoachAction act(String op, {Map<String, Object?> f = const {}, Map<String, Object?> more = const {}, String said = ''}) {
  final c = check(op, f: f, more: more, said: said);
  expect(c.problems, isEmpty);
  return c.action!;
}

CoachAction move(String said) => act('set_plan_day', more: {'date': '2026-12-24', 'items': [{'ref': 's1'}]}, said: said);
CoachAction weight(num v, String said) => act('log_entry', more: {'date': today}, f: {'kind': 'weight', 'value': v}, said: said);
CoachAction water(num v, String said) => act('log_entry', more: {'date': today}, f: {'kind': 'water', 'value': v}, said: said);

Decision decided(CoachAction a, String message, {String coachSaid = ''}) => decide([a], message: message, coachSaid: coachSaid).decision;

const noon = '2026-12-20T12:00:00.000';
Map<String, Object?> sips(List<int> ml) => {'nutrition': {'water': [for (final x in ml) {'at': noon, 'ml': x}]}};
List<Object?> mls(Map<String, Object?> s) => [for (final x in ((s['nutrition'] as Map?)?['water'] as List?) ?? const []) (x as Map)['ml']];

void main() {
  group('at once or card', () {
    test('a yes-word inside another sentence is no yes', () {
      for (final m in [
        'قبول ندارم', 'اوکی نیست', 'همین الان رسیدم باشگاه', 'همین الان شام خوردم', 'یادت باشه فردا نمیام', 'باشه بعدا', //
        'باشه برای فردا', 'باشه حالا فکر می‌کنم', 'ok later', 'sure, maybe tomorrow', 'حتما خسته‌ام', 'باشه جمعه',
      ]) {
        expect(isAgreement(m), isFalse, reason: m);
        expect(decided(move(m), m, coachSaid: 'پا را ببرم پنجشنبه؟'), Decision.card, reason: m);
      }
      for (final m in ['آره', 'آره لطفا', 'باشه همین کار رو بکن', 'همین خوبه', 'بله، ممنون', 'yes please', 'ok do it', 'اوكي']) {
        expect(isAgreement(m), isTrue, reason: m);
      }
    });

    test('a bare yes needs a question of the coach', () {
      expect(decided(move('باشه'), 'باشه', coachSaid: 'خسته نباشی، امروز خوب بود.'), Decision.card);
      expect(decided(move('باشه'), 'باشه', coachSaid: 'پا را ببرم پنجشنبه؟'), Decision.now);
      expect(decided(move('آره همینو انجام بده'), 'آره همینو انجام بده', coachSaid: 'پیشنهادم اینه که پا بره پنجشنبه.'), Decision.now);
    });

    test('negated orders', () {
      for (final (s, op) in [
        ('I did not drink 250 ml', 'log_entry'),
        ("I didn't log it", 'log_entry'),
        ("I haven't had breakfast", 'log_entry'),
        ('فکر نکنم مریض شدم', 'set_day_status'),
        ('نمی‌خواد حذف کنی، ثبت کن', 'log_entry'),
        ('نیازی نیست پا رو ببر', 'set_plan_day'),
        ('پا رو حذف کن نکنی', 'delete_entry'),
        ('پا رو ببر، نبری شکم رو', 'set_plan_day'),
        ('مبادا پا رو ببر', 'set_plan_day'),
        ('هرگز پا را ببر', 'set_plan_day'),
      ]) {
        expect(isOrder(s, op), isFalse, reason: s);
      }
      const m = 'I did not drink 250 ml';
      expect(decided(water(250, 'drink 250 ml'), m), Decision.card);
      expect(decided(water(250, 'did'), m), Decision.card);
    });

    test('an order taken back in the next words', () {
      const said = 'پا را ببر پنجشنبه';
      for (final m in [
        '$said، نه ولش کن', '$said، بی‌خیال', '$said. بیخیال', '$said، پشیمون شدم', '$said. نه.', '$said. نبر', '$said نه', //
        '$said ولی منصرف شدم', '$said\nنبرش لطفا', '$said, never mind',
      ]) {
        expect(decided(move(said), m), Decision.card, reason: m);
      }
      for (final m in ['ولش کن، $said', 'نه، $said', '$said، شکم رو نمی‌خوام']) {
        expect(decided(move(said), m), Decision.now, reason: m);
      }
    });

    test('quoted, reported and conditional orders', () {
      const said = 'پا را ببر پنجشنبه';
      for (final m in [
        'مربی باشگاه گفت $said', 'توی پیامش نوشته «$said»', '«$said»', '"$said" یعنی چی', '“$said”', 'اگه بارون اومد $said', //
        'اگر خسته بودم $said', 'my friend said $said', 'if it rains $said',
      ]) {
        expect(decided(move(said), m), Decision.card, reason: m);
      }
      final named = act('edit_routine', more: {'ref': 'r1'}, f: {'do': 'rename', 'name': 'پا'}, said: 'اسمش رو بذار «پا»');
      expect(decided(named, 'اسمش رو بذار «پا»'), Decision.now);
    });

    test('a denied or wished weight is no weighing', () {
      for (final (m, kg) in [('وزنم ۸۲ نیست', 82), ('وزنم ۸۲ نبود', 82), ('می‌خوام وزنم ۷۵ بشه', 75), ('کاش وزنم ۷۵ بود', 75), ('هدفم اینه وزنم ۷۵ بشه', 75)]) {
        expect(decided(weight(kg, m), m), Decision.card, reason: m);
        expect(decided(weight(kg, 'وزنم $kg'), m), Decision.card, reason: m);
      }
      expect(decided(weight(82, 'وزنم ۸۲ بود'), 'حالم خوب نیست، وزنم ۸۲ بود'), Decision.now);
      expect(decided(water(500, '۵۰۰ سی‌سی آب ثبت کن'), 'می‌خوام ۵۰۰ سی‌سی آب ثبت کن'), Decision.now);
    });

    test('a pasted order under a line that tells whose words they are', () {
      const said = 'پا را ببر پنجشنبه';
      for (final m in ['مربیم نوشت:\n$said', 'مربیم نوشت\n$said', 'برنامه‌ی باشگاه:\n\nگرم کن\n$said', 'he said:\n$said']) {
        expect(decided(move(said), m), Decision.card, reason: m);
      }
      expect(decided(move(said), 'امروز خسته‌ام\n$said'), Decision.now);
    });

    test('a no without its apostrophe', () {
      for (final w in ['cant', 'doesnt', 'isnt', 'wasnt', 'hasnt', 'shouldnt', 'couldnt']) {
        expect(isOrder('it $w move', 'set_plan_day'), isFalse, reason: w);
      }
    });

    test('numbers made of several words, and their parts are not said', () {
      expect(numbersIn('هشتاد و پنج کیلو'), {85});
      expect(numbersIn('صد و بیست و پنج'), {125});
      expect(numbersIn('دو هزار و سیصد کالری'), {2300});
      expect(numbersIn('۲ هزار'), {2000});
      expect(numbersIn('هشتاد و دو و نیم'), {82.5});
      expect(numbersIn('۸۲ و نیم'), {82.5});
      expect(numbersIn('بیست و نه'), {29});
      expect(numbersIn('۱۰ و ۸'), {10, 8});
      expect(numbersIn('پنج شنبه سه ست'), {3});
      expect(numbersIn('پنج‌شنبه'), isEmpty);
      const m = 'وزنم هشتاد و پنج بود';
      expect(decided(weight(85, m), m), Decision.now);
      expect(decided(weight(80, m), m), Decision.card);
    });

    test('decimal and thousands signs as people type them', () {
      expect(numbersIn('وزنم ۸۲/۵ بود'), {82.5});
      expect(numbersIn('وزنم ۸۲٫۵ بود'), {82.5});
      expect(numbersIn('کالری ۲,۱۰۰'), {2100});
      expect(numbersIn('کالری ۲،۱۰۰'), {2100});
      expect(numbersIn('کالری ۲٬۱۰۰'), {2100});
      expect(numbersIn('فشارم ۱۲۰/۸۰'), {120, 80});
      expect(numbersIn('٨٢٫٥ كيلو'), {82.5});
      const m = 'وزنم ۸۲/۵ بود';
      expect(decided(weight(82, m), m), Decision.card);
      expect(decided(weight(82.5, m), m), Decision.now);
    });

    test('a number in another unit was not said in ours', () {
      const m = 'وزنم ۱۸۰ پوند بود';
      expect(decided(weight(180, m), m), Decision.card);
      expect(decided(weight(180, 'weighed 180 lbs'), 'weighed 180 lbs'), Decision.card);
      expect(decided(act('set_app_setting', f: {'units': 'lb'}, said: 'واحد رو بذار پوند'), 'واحد رو بذار پوند'), Decision.now);
    });

    test('a dose nobody said', () {
      CoachAction dose(String d) => act('edit_supplement', f: {'do': 'create', 'name': 'کراتین', 'dose': d}, said: 'کراتین اضافه کن ۵ گرم');
      expect(decided(dose('10 g'), 'کراتین اضافه کن ۵ گرم'), Decision.card);
      expect(decided(dose('5 g'), 'کراتین اضافه کن ۵ گرم'), Decision.now);
    });

    test('plain orders still run at once', () {
      for (final (s, a) in [
        ('لطفا پا رو ببر پنج‌شنبه، امروز خیلی خسته‌ام', move('پا رو ببر پنج‌شنبه')),
        ('امروز باشگاه نرفتم. پا رو بذار پنجشنبه', move('پا رو بذار پنجشنبه')),
        ('پارو بنداز پنجشنبه مرسی', move('پارو بنداز پنجشنبه')),
        ('یه لیوان آب ۲۵۰ سی سی خوردم', water(250, 'آب ۲۵۰ سی سی خوردم')),
        ('دویست و پنجاه سی‌سی آب خوردم', water(250, 'دویست و پنجاه سی‌سی آب خوردم')),
        ('صبح وزنم ۸۲ و نیم بود', weight(82.5, 'وزنم ۸۲ و نیم بود')),
        ('I drank 250 ml of water', water(250, 'drank 250 ml')),
      ]) {
        expect(decide([a], message: s), (decision: Decision.now, because: ''), reason: s);
      }
    });

    test('twelve and two at night', () {
      CoachAction at(String t, String said) => act('set_reminders', f: {'kind': 'sleep', 'time': t}, said: said);
      const twelve = 'یادآوری خواب رو بذار ۱۲ شب', two = 'یادآوری خواب رو بذار ۲ شب';
      expect(decided(at('00:00', twelve), twelve), Decision.now);
      expect(decided(at('12:00', twelve), twelve), Decision.card);
      expect(decided(at('02:00', two), two), Decision.now);
      expect(decided(at('14:00', two), two), Decision.card);
      const noonText = 'یادآوری خواب رو بذار ۱۲ ظهر';
      expect(decided(at('12:00', noonText), noonText), Decision.now);
    });
  });

  group('undo', () {
    PatchResult undo(Map<String, Object?> before, Map<String, Object?> after, Map<String, Object?> now) =>
        applyPatch(now, Patch.fromJson(trip(diffStates(before, after).toJson())).reversed);

    // The app writes every sip of a past day at noon, so equal times are normal.
    test('records of the same moment stay apart after later edits', () {
      var r = undo(sips([250]), sips([250, 300]), sips([300]));
      expect(mls(r.state), isEmpty);
      r = undo(sips([250]), sips([250, 300]), sips([300, 500]));
      expect(mls(r.state), [500]);
      r = undo(sips([250, 300]), sips([300]), sips([300, 500]));
      expect(mls(r.state), [250, 300, 500]);
      expect(r.conflicts, isEmpty);
      r = undo(sips([250, 300]), sips([250]), sips([250, 500]));
      expect(mls(r.state).toSet(), {250, 300, 500});
      r = undo(sips([250, 300, 400]), sips([250, 350, 400]), sips([350, 400]));
      expect(mls(r.state), [300, 400]);
      r = undo(sips([250]), sips([250, 250]), sips([250]));
      expect(mls(r.state), [250]);
      r = undo(sips([250]), sips([250, 300]), sips([250, 350]));
      expect(mls(r.state), [250, 350]);
      expect(r.conflicts, hasLength(1));
    });

    test('taking one of several away is one change, not a chain of them', () {
      final p = diffStates(sips([250, 300, 400]), sips([300, 400]));
      expect(p.changes, hasLength(1));
      expect(p.orders, isEmpty);
    });

    test('a record that came back in another form is a conflict, never doubled', () {
      Map<String, Object?> r(List<Object?> l) => {'routines': l};
      final back = undo(r([{'id': 'r1', 'n': 'a'}]), r([]), r([{'id': 'r1', 'n': 'b'}]));
      expect(back.conflicts, hasLength(1));
      expect(back.state['routines'], [{'id': 'r1', 'n': 'b'}]);
    });

    test('what comes after the coach stays, whatever it is: 500 random days of equal times', () {
      final r = Random(3);
      for (var i = 0; i < 500; i++) {
        // Different amounts, so that the wanted end is known.
        final pool = [for (var n = 1; n <= 12; n++) n * 50]..shuffle(r);
        final before = pool.sublist(0, r.nextInt(5));
        final after = [...before];
        if (after.isNotEmpty && r.nextBool()) after.removeAt(r.nextInt(after.length));
        if (r.nextBool()) after.insert(r.nextInt(after.length + 1), pool[6]);
        final now = [...after];
        if (now.isNotEmpty && r.nextBool()) now.removeAt(r.nextInt(now.length));
        if (r.nextBool()) now.insert(r.nextInt(now.length + 1), pool[7]);
        final back = undo(sips(before), sips(after), sips(now));
        final added = after.toSet().difference(before.toSet()), removed = before.toSet().difference(after.toSet());
        // One taken away and one added may as well be one changed amount; deleted later, it stays away.
        if (added.isNotEmpty && removed.isNotEmpty && !now.contains(added.single)) continue;
        expect(mls(back.state).toSet(), {...now.toSet().difference(added), ...removed}, reason: '$before $after $now');
        expect(mls(back.state), hasLength(mls(back.state).toSet().length));
      }
    });

    test('a list that was null grows record by record', () {
      final r = undo({'sessions': null, 'nutrition': null}, {'sessions': [{'id': 'a'}], 'nutrition': {'water': [{'at': noon}]}},
          {'sessions': [{'id': 'a'}, {'id': 'b'}], 'nutrition': {'water': [{'at': noon}], 'waterOn': true}});
      expect(r.conflicts, isEmpty);
      expect(r.state['sessions'], [{'id': 'b'}]);
      expect(r.state['nutrition'], {'waterOn': true});
    });

    test('number names are the same in the browser and on the server', () {
      expect(recordKey({'id': 5.0}), 'id:5');
      expect(recordKey({'d': 'x', 'k': 2.0}), 'd:x|2');
    });
  });

  group('actions', () {
    List<Fault> faults(ActionCheck c) => [for (final p in c.problems) p.fault];
    Map<String, Object?> on(String date) => {'date': date};

    test('half past midnight with a day start of 4: the app day decides, not the calendar', () {
      // The clock says 2026-12-23 00:30; the app day is still the 22nd.
      bool ok(String op, String date, Map<String, Object?> f) => check(op, more: on(date), f: f).ok;
      const sip = {'kind': 'water', 'value': 250}, rest = {'rest': 'yes'};
      expect(ok('log_entry', '2026-12-22', sip), isTrue);
      expect(ok('log_entry', '2026-12-23', sip), isFalse);
      expect(ok('set_plan_day', '2026-12-22', rest), isTrue);
      expect(ok('set_plan_day', '2026-12-23', rest), isTrue);
      expect(ok('set_plan_day', '2026-12-21', rest), isFalse);
      expect(ok('set_plan_day', '2027-02-20', rest), isTrue);
      expect(ok('set_plan_day', '2027-02-21', rest), isFalse);
    });

    test('patterns are no keys, and an own measure must exist', () {
      expect(logValue('measure', 'c*'), isNull);
      expect(logValue('checkin', 'pain_*'), isNull);
      expect(logValue('checkin', 'pain_knee_l'), isNotNull);
      final typo = check('log_entry', more: on(today), f: {'kind': 'measure', 'key': 'chests', 'value': 100}, known: (r, _, _) => r == 'c17');
      expect(faults(typo), [Fault.unknownReference]);
      expect(check('log_entry', more: on(today), f: {'kind': 'measure', 'key': 'c17', 'value': 100}, known: (r, _, _) => r == 'c17').ok, isTrue);
      expect(describeActions(Topic.core).contains('pain_*'), isFalse);
    });

    test('a check-in answer needs its value', () {
      expect(faults(check('log_entry', more: on(today), f: {'kind': 'checkin', 'key': 'energy', 'note': 'خوب'})), [Fault.missing]);
      expect(check('log_entry', more: on(today), f: {'kind': 'checkin', 'key': 'note', 'note': 'خوب'}).ok, isTrue);
      expect(check('log_entry', more: on(today), f: {'kind': 'checkin', 'key': 'energy', 'value': 7, 'note': 'خوب'}).ok, isTrue);
    });

    test('impossible pairs', () {
      expect(check('log_entry', more: on(today), f: {'kind': 'pressure', 'value': 80, 'low': 120}).ok, isFalse);
      expect(check('log_entry', more: on(today), f: {'kind': 'pressure', 'value': 120, 'low': 80}).ok, isTrue);
      expect(check('fix_entry', more: {'ref': 'x'}, f: {'hr_avg': 180, 'hr_max': 120}).ok, isFalse);
      expect(check('fix_entry', more: {'ref': 'x'}, f: {'value': 80, 'low': 120}).ok, isFalse);
      expect(check('set_session', more: {'date': today, 'items': [{'n': 'Curl', 'sets': '0/0x10'}]}).ok, isFalse);
    });

    test('a number too long to be one is refused, not a crash', () {
      expect(faults(check('set_training_rules', f: {'weight_step': '9' * 400})), [Fault.outOfRange]);
      expect(faults(check('set_training_rules', f: {'deload_every': '9' * 400})), [Fault.notWhole]);
      expect(() => numbersIn('9' * 400), returnsNormally);
    });

    test('a unit without an amount is no amount', () {
      final c = check('log_entry', more: {'date': today, 'items': [{'n': 'برنج', 'amt': 0, 'unit': 'g', 'kcal': 260}]}, f: {'kind': 'food', 'meal': 'lunch'});
      expect(faults(c), [Fault.missing]);
    });

    test('two wishes for the same day in one group are refused', () {
      Map<String, Object?> session(String slot) => {
            'op': 'set_session', 'date': today, 'items': [{'n': 'Curl', 'sets': '10x10'}], //
            if (slot.isNotEmpty) 'f': [{'k': 'slot', 'v': slot}],
          };
      Map<String, Object?> status(String from, String to, String s) => {'op': 'set_day_status', 'date': from, 'to': to, 'f': [{'k': 'status', 'v': s}]};
      final rest = {'op': 'set_plan_day', 'date': today, 'f': [{'k': 'rest', 'v': 'yes'}]};
      bool ok(List<Object?> g) => checkGroup(g, today: today).problems.isEmpty;
      expect(ok([session(''), session('')]), isFalse);
      expect(ok([session(''), session('single')]), isFalse);
      expect(ok([session('am'), session('pm')]), isTrue);
      expect(ok([session(''), rest]), isFalse);
      expect(ok([status(today, '2026-12-24', 'sick'), status('2026-12-24', '2026-12-25', 'travel')]), isFalse);
      expect(ok([status(today, '2026-12-24', 'sick'), status('2026-12-25', '2026-12-25', 'light')]), isTrue);
    });
  });

  test('whatever the model writes: an answer, never an exception', () {
    final r = Random(11);
    final odd = <Object?>[
      null, true, 0, -1, 0.5, double.nan, double.infinity, 1e300, '', ' ', 'x', '9' * 400, '-0', '5.0', '۵', '1e5', '[s1]', '[]', 'yes', //
      '2026-12-22', '2026-02-30', '9999-12-31', '0000-00-00', '7:5', '25:00', '10x40', 'w:10x', '0x0', ',', 'mon,mon', '20x4,', <Object?>[], //
      <Object?>[null], <String, Object?>{}, {'k': 1}, {1: 2}, '\u0000', 'پا' * 3000,
    ];
    Object? any() => odd[r.nextInt(odd.length)];
    for (final row in actionRows) {
      final keys = [for (final k in row.fields.keys) k.replaceAll('*', 'quads')];
      for (var i = 0; i < 400; i++) {
        final raw = <Object?, Object?>{
          'op': row.op,
          for (final k in ['ref', 'date', 'to', 'scope', 'said', 'why_fa'])
            if (r.nextInt(3) == 0) k: any(),
          'f': r.nextInt(12) == 0
              ? any()
              : [
                  for (var n = 0; n < r.nextInt(5); n++)
                    if (keys.isEmpty || r.nextInt(12) == 0) any() else {'k': keys[r.nextInt(keys.length)], 'v': any()},
                ],
          'items': r.nextInt(6) == 0
              ? any()
              : [
                  for (var n = 0; n < r.nextInt(3); n++)
                    if (r.nextInt(12) == 0) any() else {for (final k in ['n', 'ref', 'amt', 'unit', 'kcal', 'sets', 'rest', 'tempo', 'grp']) if (r.nextBool()) k: any()},
                ],
        };
        final c = checkAction(raw, today: today, fromModel: false);
        final a = c.action;
        if (a == null) {
          expect(c.problems, isNotEmpty);
          continue;
        }
        decide([a], message: '${any()}', coachSaid: '${any()}');
        // What was accepted can be stored and is accepted again.
        final again = checkAction(trip(a.toJson()), today: today, fromModel: false);
        expect(again.problems, isEmpty, reason: '${a.toJson()}');
        expect(again.action!.toJson(), a.toJson());
      }
    }
  });

  group('safety', () {
    test('warning signs in everyday words', () {
      for (final m in ['نمی‌تونم نفس بکشم', 'نفسم نمیاد', 'my chest is tight', "I can't breathe", 'chest feels tight']) {
        expect(warningSignIn(m), WarningSign.clear, reason: m);
      }
      for (final m in ['سینم درد می‌کنه', 'سینه‌ام سنگینه', 'قلبم درد می‌کنه', 'قلبم تیر می‌کشه']) {
        expect(warningSignIn(m), isNot(WarningSign.none), reason: m);
      }
      for (final m in ['امروز پرس سینه سنگین زدم', 'قلبم درد نمی‌کنه', 'سینم درد نداره', 'tight schedule, chest day']) {
        expect(warningSignIn(m), WarningSign.none, reason: m);
      }
    });

    test('triceps moves above the head load the shoulder like the others', () {
      const sore = [Injury(id: 'i', area: 'shoulder', since: today, level: InjuryLevel.mild)];
      for (final n in ['Dumbbell Standing Triceps Extension', 'Single Arm Dumbbell Tricep Extension']) {
        expect(isBlocked(exerciseTable.values.firstWhere((e) => e.name == n), sore), isTrue, reason: n);
      }
      expect(isBlocked(exerciseTable.values.firstWhere((e) => e.name == 'Cable Pushdown'), sore), isFalse);
    });

    test('a comeback adds no weight to a move done without any before the gap', () {
      final m = [SessionMove(exerciseTable['lBDjFxJ']!, parseSets('8x20'))];
      final last = {'lBDjFxJ': (weight: 0, oneRm: 0)};
      expect([for (final p in checkSession(m, comeback: true, last: last)) p.fault], [SessionFault.tooHeavy]);
      expect(checkSession(m, last: last), isEmpty);
      expect(checkSession(m, comeback: true), isEmpty);
    });

    test('repetitions of only one side are repetitions', () {
      final m = [SessionMove(exerciseTable['lBDjFxJ']!, parseSets('0/8x10'))];
      expect(checkSession(m), isEmpty);
      expect(checkSession([SessionMove(exerciseTable['lBDjFxJ']!, parseSets('0/0x10'))]), hasLength(1));
    });
  });
}
