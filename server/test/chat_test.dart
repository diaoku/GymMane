import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gymmane_server/gymmane_server.dart';
import 'package:test/test.dart';

import 'assistant_support.dart';

Matcher _error(String code) => throwsA(isA<CoachError>().having((e) => e.code, 'code', code));

/// The list of jobs cannot be read.
class _NoJobs extends CoachStore {
  _NoJobs(super.dir);

  bool ready = false;

  @override
  Future<Object?> read(String name) async {
    if (name == 'jobs' && ready) throw const FileSystemException('disk');
    if (name == 'threads') ready = true;
    return super.read(name);
  }
}

void main() {
  late Bench bench;
  setUp(() async => bench = await Bench.make());
  tearDown(() => bench.dir.delete(recursive: true));

  Future<List<Map>> messages(Coach c, Object? id) async => ((await c.thread('$id'))['messages'] as List).cast<Map>();

  test('a conversation made or renamed while the model answers is still there afterwards', () async {
    final c = await bench.coach();
    final t = await c.newThread(title: 'اول');
    final gate = Completer<void>(), asked = Completer<void>();
    bench.fake = FakeProvider((_) async {
      asked.complete();
      await gate.future;
      return Bench.answer();
    });
    final answer = c.chat('سلام', threadId: '${t['id']}', cid: 'c1');
    await asked.future;
    expect((await messages(c, t['id'])).single, allOf(containsPair('text', 'سلام'), containsPair('state', 'running')),
        reason: 'stored before the answer');
    final other = await c.newThread(title: 'دوم');
    await c.renameThread('${t['id']}', 'نام تازه');
    await c.editMemory({'add': [{'cat': 'food', 'text': 'ماهی دوست ندارد'}]});
    await c.putGyms([{'id': 'g', 'name': 'باشگاه'}]);
    gate.complete();
    expect((await answer)['title'], 'نام تازه');
    expect([for (final x in await c.threads()) x['id']], containsAll([t['id'], other['id']]));
    expect((await messages(c, t['id'])).map((m) => m['role']), ['me', 'coach']);
    expect((await messages(c, t['id'])).first, isNot(contains('state')));
    expect([(await c.memory())['facts'], await c.gyms()], [hasLength(1), hasLength(1)]);
  });

  test('the same cid, at once or later or after a restart, is one call and one message', () async {
    final c = await bench.coach();
    final gate = Completer<void>();
    bench.fake = FakeProvider((_) async {
      await gate.future;
      return Bench.answer({'actions': ['new_week'], 'red_flag': 'درد'});
    });
    final both = [c.chat('سلام', cid: 'c1'), c.chat('سلام', cid: 'c1')];
    await pumpEventQueue();
    expect(await c.chatAnswer('c1'), {'cid': 'c1', 'state': 'running'});
    gate.complete();
    final out = await Future.wait(both);
    final later = await c.chat('سلام', cid: 'c1');
    final restarted = await (await bench.coach()).chat('سلام', cid: 'c1');
    for (final x in [out[1], later, restarted, await c.chatAnswer('c1')]) {
      for (final k in ['state', 'reply_fa', 'actions', 'red_flag', 'threadId', 'title', 'at', 'memory', 'suggestions']) {
        expect(x[k], out[0][k], reason: k);
      }
    }
    expect([out[0]['state'], out[0]['actions'], out[0]['red_flag']], ['done', ['new_week'], 'درد']);
    expect(bench.fake.seen, hasLength(1));
    expect(await messages(c, out[0]['threadId']), hasLength(2));
  });

  test('after a restart in the middle the same cid is only asked when the person says again', () async {
    final c = await bench.coach();
    final never = Completer<String>();
    bench.fake = FakeProvider((_) => never.future);
    unawaited(c.chat('پیام مهم', cid: 'c1', date: '2020-01-01').then((_) {}, onError: (_) {}));
    while (bench.fake.seen.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    bench.fake = FakeProvider((_) => Bench.answer());
    final next = await bench.coach();
    expect(await bench.file('threads'), isNot(contains('"running"')));
    for (final x in [await next.chat('پیام مهم', cid: 'c1'), await next.chatAnswer('c1')]) {
      expect([x['state'], x['error'], x['message']], ['failed', 'interrupted', isNotEmpty]);
    }
    expect(bench.fake.seen, isEmpty);
    final out = await next.chat('', cid: 'c1', again: true);
    expect(out['state'], 'done');
    expect(bench.fake.seen.single.messages, hasLength(1), reason: 'the failed line is not history');
    expect((await messages(next, out['threadId'])).map((m) => m['text']), ['پیام مهم', 'باشه']);
    expect((await next.chat('', cid: 'c1', again: true))['at'], out['at'], reason: 'answered already');
    expect(bench.fake.seen, hasLength(1));
  });

  test('a failed call keeps the message and says nothing of the provider', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => throw LlmException('key sk-secret-key; you wrote: درد زانو', status: 500));
    final out = await c.chat('درد زانو', cid: 'c1');
    expect([out['state'], out['error']], ['failed', 'ai_error']);
    expect((await c.chat('درد زانو', cid: 'c1'))['error'], 'ai_error');
    expect(bench.fake.seen, hasLength(1));
    expect((await messages(c, out['threadId'])).single['state'], 'failed');
    expect(jsonEncode(out) + await bench.file('threads'), isNot(contains('sk-secret')));
  });

  test('without a cid an error is thrown and the message is not kept twice', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => throw LlmException('x', status: 500));
    await expectLater(c.chat('سلام'), throwsA(isA<LlmException>()));
    expect(await c.chatLog(), isEmpty);
    bench.fake = FakeProvider((_) => Bench.answer());
    await c.chat('سلام');
    expect(await c.chatLog(), hasLength(2));
  });

  test('a refusal stores nothing, so the message can go later', () async {
    final c = await bench.coach();
    await c.setCap(on: false);
    await expectLater(c.chat('سلام', cid: 'c1'), _error('ai_off'));
    await expectLater(c.chatAnswer('c1'), _error('no_message'));
    await c.setCap(on: true);
    expect((await c.chat('سلام', cid: 'c1'))['state'], 'done');
  });

  test('an answer that is stored stays an answer, whatever fails after it', () async {
    for (final cid in ['c1', null]) {
      final c = await bench.coach(store: _NoJobs(bench.dir.path));
      // Long enough to be folded, which needs the list of jobs.
      await c.store.write('threads', {
        'threads': [{'id': 't', 'title': 'x', 'updated': '2026-12-01T00:00:00.000Z', 'messages': [for (var i = 0; i < 45; i++) {'role': 'me', 'text': '$i'}]}],
      });
      final out = await c.chat('سلام', threadId: 't', cid: cid);
      expect([out['state'], out['reply_fa']], ['done', 'باشه']);
      expect((await messages(c, 't')).last, allOf(containsPair('text', 'باشه'), isNot(contains('state'))));
    }
    expect(await bench.file('threads'), isNot(contains('"failed"')));
  });

  test('two messages at once: each answer stands behind its question', () async {
    final c = await bench.coach();
    final t = '${(await c.newThread())['id']}';
    final gates = {'یک': Completer<void>(), 'دو': Completer<void>()};
    bench.fake = FakeProvider((r) async {
      final q = r.messages.last.text.contains('writes: "یک"') ? 'یک' : 'دو';
      await gates[q]!.future;
      return Bench.answer({'reply_fa': 'جواب $q'});
    });
    final one = c.chat('یک', threadId: t, cid: 'a');
    while (bench.fake.seen.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final two = c.chat('دو', threadId: t, cid: 'b');
    gates['دو']!.complete();
    await two;
    gates['یک']!.complete();
    await one;
    expect((await messages(c, t)).map((m) => m['text']), ['یک', 'جواب یک', 'دو', 'جواب دو']);
  });

  test('a cid of a deleted conversation is not asked again', () async {
    final c = await bench.coach();
    final out = await c.chat('سلام', cid: 'c1');
    await c.deleteThread('${out['threadId']}');
    for (final again in [false, true]) {
      expect((await c.chat('سلام', cid: 'c1', again: again))['error'], 'no_thread');
    }
    expect(bench.fake.seen, hasLength(1));
    expect(await c.threads(), isEmpty);
  });

  test('a cid is still known after its message was folded away', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => Bench.answer({'summary_fa': 'خلاصه'}));
    final first = await c.chat('اول', cid: 'c0');
    for (var i = 1; i < 21; i++) {
      await c.chat('پیام $i', cid: 'c$i');
    }
    await c.idle;
    expect((await c.thread('${first['threadId']}'))['archived'], isNotEmpty);
    final calls = bench.fake.seen.length;
    expect((await c.chat('اول', cid: 'c0'))['reply_fa'], 'باشه');
    expect(bench.fake.seen, hasLength(calls));
  }, timeout: const Timeout.factor(4));

  test('a failed message can still be asked again after it was folded away', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => throw LlmException('x', status: 500));
    final id = '${(await c.chat('سؤال اول', cid: 'c0'))['threadId']}';
    bench.fake = FakeProvider((_) => Bench.answer({'summary_fa': 'خلاصه'}));
    for (var i = 1; i < 22; i++) {
      await c.chat('پیام $i', cid: 'c$i');
    }
    await c.idle;
    expect(((await c.thread(id))['archived'] as List).first, containsPair('cid', 'c0'));
    expect((await c.chat('', cid: 'c0', again: true))['state'], 'done');
    final t = await c.thread(id);
    expect([for (final m in [...t['archived'] as List, ...t['messages'] as List]) if (m['cid'] == 'c0') m['text']], ['سؤال اول', 'باشه']);
  }, timeout: const Timeout.factor(4));

  test('a person who is let in again does not lose a running answer', () async {
    final c = await bench.coach();
    final gate = Completer<void>();
    bench.fake = FakeProvider((_) async {
      await gate.future;
      return Bench.answer();
    });
    final answer = c.chat('سلام', cid: 'c1');
    while (bench.fake.seen.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await c.open();
    expect((await c.chatAnswer('c1'))['state'], 'running');
    gate.complete();
    expect((await answer)['state'], 'done');
  });

  group('the day', () {
    const state = {'sessions': [], 'dayCutoff': 4};

    test('at half past midnight chat, week and menu are about the day before', () async {
      await bench.dir.delete(recursive: true);
      bench = await Bench.make(state: state);
      bench.clock = () => DateTime.utc(2026, 12, 24, 21);
      final c = await bench.coach();
      for (final date in ['2026-12-24', null]) {
        for (final job in [
          () => c.chat('سلام', date: date),
          () => c.newWeek(date: date),
          () => c.newMeals(date: date),
          () => c.newBlock(date: date),
          () => c.weeklyReport(date: date),
          () => c.monthlyReport(date: date),
        ]) {
          await job();
          expect(bench.fake.seen.last.messages.last.text, contains('# Today: 2026-12-24 (Thursday)'), reason: '$date');
        }
      }
      expect(((await c.plans())['block'] as Map)['start'], '2026-12-24');
      expect(((await c.reports())['weekly'] as List).last['week'], '2026-12-21');
    });

    test('the server clock is UTC: at five in the morning in Tehran it is the new day', () async {
      await bench.dir.delete(recursive: true);
      bench = await Bench.make(state: state);
      bench.clock = () => DateTime.utc(2026, 12, 25, 1, 30);
      final c = await bench.coach();
      await c.chat('سلام');
      expect(bench.fake.seen.last.messages.last.text, contains('# Today: 2026-12-25 '));
      expect((await c.checkin({'energy': 5}))['date'], '2026-12-25');
      await c.saveReminders({'tz': -480});
      expect((await c.checkin({'energy': 5}))['date'], '2026-12-24');
    });

    test('the smoking page counts the same day as the taps go to', () async {
      await bench.dir.delete(recursive: true);
      bench = await Bench.make(state: state);
      bench.clock = () => DateTime.utc(2026, 12, 24, 21);
      final c = await bench.coach();
      await c.store.write('habits', {'quit': {'active': true, 'started': '2026-12-23', 'quitDate': '2027-01-10'}});
      await c.logHabit({'cig': 3});
      expect((await c.habitsNow())['today'], allOf(containsPair('smoked', 3), containsPair('day', 2)));
      expect((await c.habitsNow(date: '2026-12-25'))['today'], allOf(containsPair('smoked', 0), containsPair('day', 3)));
    });

    test('a date more than a day off is not believed', () async {
      bench.clock = () => DateTime.utc(2026, 12, 25, 9);
      final c = await bench.coach();
      for (final (sent, used) in [('2026-12-26', '2026-12-26'), ('2026-12-22', '2026-12-25'), ('2027-01-01', '2026-12-25')]) {
        await c.chat('سلام', date: sent);
        expect(bench.fake.seen.last.messages.last.text, contains('# Today: $used '));
      }
    });
  });
}
