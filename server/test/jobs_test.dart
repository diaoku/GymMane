import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:gymmane_server/gymmane_server.dart';
import 'package:gymmane_server/src/backup.dart';
import 'package:gymmane_server/src/coach/cost.dart';
import 'package:gymmane_server/src/coach/push.dart';
import 'package:test/test.dart';

import 'assistant_support.dart';

Matcher _error(String code) => throwsA(isA<CoachError>().having((e) => e.code, 'code', code));

class _Push implements WebPush {
  int sent = 0;

  @override
  Future<int> send(Map subscription, Map<String, Object?> message, {int ttl = 0, String urgency = ''}) async {
    sent++;
    return 201;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late Bench bench;
  setUp(() async => bench = await Bench.make());
  tearDown(() => bench.dir.delete(recursive: true));

  Future<void> asked() async {
    while (bench.fake.seen.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  test('a job runs once, keeps its state, and its draft is used once and can be taken back', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => Bench.answer({'summary_fa': 'قدیم'}));
    await c.newWeek();
    final before = await bench.file('plans');
    bench.fake = FakeProvider((_) => Bench.answer({'summary_fa': 'نو'}));
    await Future.wait([for (var i = 0; i < 3; i++) c.startJob('j1', 'week', {'brief': 'پنجشنبه پا'})]);
    await c.idle;
    await c.startJob('j1', 'week', {});
    await c.idle;
    expect(bench.fake.seen, hasLength(1));
    expect(bench.fake.seen.single.messages.last.text, contains('پنجشنبه پا'));
    final job = await c.job('j1');
    expect([job['state'], job['used'], ((job['result'] as Map)['draft'] as Map)['summary_fa']], ['done', false, 'نو']);
    expect(await bench.file('plans'), before, reason: 'only a draft');

    final used = await c.useDraft('j1');
    final after = await bench.file('plans');
    expect(after, contains('نو'));
    await c.useDraft('j1');
    expect(await bench.file('plans'), after);
    expect((await c.job('j1'))['used'], true);
    await c.undoChange('${used['gid']}');
    expect(await bench.file('plans'), before);
    expect((await c.jobList()).map((j) => j['jid']), contains('j1'));
  });

  test('taking back a used draft never mixes two plans or loses one', () async {
    final c = await bench.coach();
    Future<void> week(String days, {String? jid}) async {
      // The same nutrition in all of them.
      bench.fake = FakeProvider((_) => Bench.answer({'days': [{'title': days}], 'nutrition': {'kcal': days == 'اول' ? 1 : 2}}));
      jid == null ? await c.newWeek() : await c.startJob(jid, 'week', {});
      await c.idle;
    }

    await week('اول');
    await week('دوم', jid: 'j');
    await c.useDraft('j');
    await week('سوم');
    final now = await bench.file('plans');
    await expectLater(c.undoChange('draft:j'), _error('changed'));
    expect(await bench.file('plans'), now);
    await c.undoChange('draft:j', force: true);
    final back = (await c.plans())['week'] as Map;
    expect([((back['days'] as List).single as Map)['title'], back['nutrition']], ['اول', {'kcal': 1}]);
  });

  test('one at a time; chat does not wait for them', () async {
    final c = await bench.coach();
    final gate = Completer<void>();
    var running = 0, most = 0;
    bench.fake = FakeProvider((r) async {
      if (r.messages.last.text.contains('athlete writes')) return Bench.answer();
      if (++running > most) most = running;
      await gate.future;
      running--;
      return Bench.answer();
    });
    await c.startJob('a', 'week', {});
    await c.startJob('b', 'menu', {});
    final old = c.newBlock();
    await asked();
    expect((await c.chat('سلام', cid: 'x'))['state'], 'done');
    expect([(await c.job('a'))['state'], (await c.job('b'))['state']], ['running', 'waiting']);
    gate.complete();
    await old;
    await c.idle;
    expect(most, 1);
    expect((await c.job('b'))['state'], 'done');
  });

  test('jobs a stopped server left behind are failed and not made again', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => Completer<String>().future);
    await c.startJob('a', 'week', {});
    await c.startJob('b', 'menu', {});
    await asked();
    await pumpEventQueue();
    bench.fake = FakeProvider((_) => Bench.answer());
    final next = await bench.coach();
    for (final jid in ['a', 'b']) {
      final j = await next.startJob(jid, 'week', {});
      expect([j['state'], j['error'], j['message']], ['failed', 'interrupted', isNotEmpty]);
    }
    await next.idle;
    expect(bench.fake.seen, isEmpty);
    expect(await bench.file('jobs'), allOf(contains('interrupted'), isNot(contains('"running"'))));
  });

  test('a job whose draft was stored before the server stopped is done, not lost', () async {
    final c = await bench.coach();
    await c.startJob('a', 'week', {});
    await c.idle;
    await c.store.updateList('jobs', (list) => [for (final j in list) {...j as Map, 'state': 'running'}..remove('endedAt')]);
    expect((await c.job('a'))['state'], 'done');
    final next = await bench.coach();
    expect([(await next.job('a'))['state'], (await next.job('a'))['result']], ['done', isNotNull]);
    expect(await bench.file('jobs'), isNot(contains('"running"')));
    expect((await next.useDraft('a'))['state'], 'done');
  });

  test('a failed job says so, without the words of the provider, and does not stop the next', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((r) => bench.fake.seen.length == 1 ? throw LlmException('sk-secret-key', status: 500) : Bench.answer());
    await c.startJob('a', 'week', {});
    await c.startJob('b', 'week', {});
    await c.idle;
    expect([(await c.job('a'))['error'], (await c.job('b'))['state']], ['ai_error', 'done']);
    expect(await bench.file('jobs'), isNot(contains('sk-secret')));
    expect(() => c.useDraft('a'), _error('no_draft'));
  });

  test('the cap is reached or the person is blocked during a job', () async {
    var c = await bench.coach();
    await c.access.ai.change({'review': true});
    final both = Completer<void>();
    bench.fake = FakeProvider((_) async {
      await both.future;
      await c.store.append('usage', {'op': 'x', 'toman': 2000000, 'at': DateTime.now().toUtc().toIso8601String()});
      return Bench.answer({'summary_fa': 'نو'});
    });
    await c.startJob('a', 'week', {});
    await c.startJob('b', 'week', {});
    both.complete();
    await c.idle;
    expect(bench.fake.seen, hasLength(1), reason: 'neither the review nor the second job');
    expect([(await c.job('a'))['state'], (await c.job('b'))['error']], ['done', 'budget']);
    expect((await c.useDraft('a'))['state'], 'done');

    await c.setCap(cap: 100000000);
    var allowed = true;
    c = Coach(store: c.store, state: c.state, media: c.media, access: AiSeat(c.access.ai, AiAccess.solo, allowed: () => allowed), providerFor: (_, _) => bench.fake);
    await c.open();
    await c.access.ai.change({'review': false});
    final queued = Completer<void>();
    bench.fake = FakeProvider((_) async {
      await queued.future;
      allowed = false;
      return Bench.answer();
    });
    await c.startJob('d', 'menu', {});
    await c.startJob('e', 'menu', {});
    queued.complete();
    await c.idle;
    allowed = true;
    await c.open();
    expect(bench.fake.seen, hasLength(1));
    expect([(await c.job('d'))['state'], (await c.job('e'))['error']], ['done', 'blocked']);
  });

  test('the use of last month does not count against the cap, and still tells the price', () async {
    final c = await bench.coach(), now = DateTime.now().toUtc();
    final last = DateTime.utc(now.year, now.month).subtract(const Duration(seconds: 1)).toIso8601String();
    await c.store.write('usage', [{'op': 'week', 'job': 'old', 'toman': 2000000, 'at': last}]);
    expect([(await c.usage())['toman'], (await c.usage())['blocked']], [0, null]);
    expect((await c.cost('week'))!['amount'], 2000000);
    await c.startJob('a', 'week', {});
    await c.idle;
    expect((await c.job('a'))['state'], 'done');
  });

  test('a body analysis needs the yes for its photos every time, and a refusal is no job', () async {
    final c = await bench.coach();
    await c.media.write('a.jpg', [0xff, 0xd8, 0xff]);
    final photos = {'photos': {'front': 'a.jpg'}};
    await expectLater(c.startJob('a', 'body', photos), _error('consent'));
    await c.setCap(on: false);
    await expectLater(c.startJob('a', 'body', {...photos, 'consent': true}), _error('ai_off'));
    await expectLater(c.job('a'), _error('no_job'));
    await c.setCap(on: true);
    await c.startJob('a', 'body', {...photos, 'consent': true});
    await c.idle;
    expect((await c.job('a'))['state'], 'done');
    expect((await c.reports())['body'], hasLength(1));
  });

  test('a brief of the assistant changes no memory by itself', () async {
    final c = await bench.coach();
    bench.fake = FakeProvider((_) => Bench.answer({'memory': {'add': [{'cat': 'food', 'text': 'x'}]}}));
    await c.startJob('a', 'week', {'brief': 'هر چه'});
    await c.idle;
    expect((await c.memory())['facts'], isEmpty);
    expect(((await c.job('a'))['result'] as Map)['suggestions'], hasLength(1));
  });

  test('the minute tick does not wait for a running job', () async {
    final c = await bench.coach();
    final push = c.push = _Push();
    await c.store.write('push', {
      'subs': [{'endpoint': 'https://push.test/1', 'keys': {'p256dh': 'x', 'auth': 'y'}}],
      'reminders': {'tz': 0, 'checkin': '08:00'},
    });
    final gate = Completer<void>();
    bench.fake = FakeProvider((_) async {
      await gate.future;
      return Bench.answer();
    });
    await c.startJob('a', 'week', {});
    await asked();
    await c.tick(DateTime.utc(2026, 12, 25, 8)).timeout(const Duration(seconds: 5));
    expect(push.sent, greaterThan(0));
    expect((await c.job('a'))['state'], 'running');
    gate.complete();
    await c.idle;
  });

  group('price', () {
    var hour = 0;
    Map<String, Object?> call(String op, num toman, {String? job, bool est = false, String money = 'toman'}) => {
          'op': op, money: toman, 'job': ?job, if (est) 'est': true, //
          'at': DateTime.utc(2026, 12, 1).add(Duration(hours: hour++)).toIso8601String(),
        };

    test('average of the last five jobs with review and correction, and nothing without history', () {
      expect(estimateCost([], 'week', 'IRT'), isNull);
      final list = [
        for (var i = 1; i <= 6; i++) ...[
          call('week', i * 100, job: 'j$i'),
          call('week-review', 10, job: 'j$i'),
          call('week-fix', 20, job: 'j$i'),
          call('chat', 5000),
        ],
      ];
      expect(estimateCost(list, 'week', 'IRT'), {'amount': 430, 'currency': 'IRT', 'jobs': 5});
      for (final (kind, money) in [('menu', 'IRT'), ('week', 'USD'), ('chat', 'IRT')]) {
        expect(estimateCost(list, kind, money), isNull, reason: '$kind $money');
      }
      expect(estimateCost(list, 'week', 'IRT', unfinished: {'j6'})!['amount'], 330);
    });

    test('entries from before jobs belong together by time; failed calls do not count', () {
      Map<String, Object?> at(String op, num toman, int minute, {bool est = false}) =>
          {'op': op, 'toman': toman, 'at': DateTime.utc(2026, 12, 1, 0, minute).toIso8601String(), if (est) 'est': true};
      expect(estimateCost([at('meals', 100, 0), at('meals-review', 10, 3), at('meals-fix', 40, 5)], 'menu', 'IRT')!['amount'], 150);
      expect(estimateCost([at('meals', 100, 0), at('meals-review', 10, 50)], 'menu', 'IRT')!['amount'], 100);
      expect(estimateCost([at('meals', 100, 0, est: true)], 'menu', 'IRT'), isNull);
      expect(estimateCost([at('meals-review', 100, 0)], 'menu', 'IRT'), isNull);
    });

    test('the calls of a job carry its id, a chat beside it does not', () async {
      final c = await bench.coach();
      expect(await c.cost('week'), isNull);
      await c.access.ai.change({'review': true});
      bench.fake = FakeProvider((r) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return r.messages.last.text.startsWith('# Task\nReview') || r.messages.last.text.contains('Review this')
            ? jsonEncode({'approved': false, 'must_fix': ['x']})
            : Bench.answer();
      });
      await c.startJob('a', 'week', {});
      await c.chat('سلام');
      await c.idle;
      final usage = (await c.store.readList('usage')).cast<Map>();
      expect({for (final u in usage) u['op']: u['job']}, {'week': 'a', 'week-review': 'a', 'week-fix': 'a', 'chat': null});
      final sum = usage.where((u) => u['job'] == 'a').fold(0.0, (a, u) => a + (u['toman'] as num));
      expect(await c.cost('week'), {'amount': sum.ceil(), 'currency': 'IRT', 'jobs': 1});
    });
  });

  test('over HTTP: cid, jobs and price; nobody sees the history or the jobs of another person', () async {
    final data = '${bench.dir.path}/shared';
    File('$data/ai.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'review': false,
        'people': {for (final p in ['ali', 'sara']) p: {'cap': 1000000, 'currency': 'IRT'}},
      }));
    final server = GymManeServer(
        Config(
          port: 0, host: '127.0.0.1', dataDir: data, webDir: '${bench.dir.path}/web', syncDir: null, password: null, keepDays: 3, //
          people: Config.parsePeople('Ali:adminpass, Sara:sara1234'),
          coach: const CoachKeys(jarvis: 'k'),
          backupPassword: 'backup-pass',
        ),
        providerFor: (_, _) => bench.fake);
    await server.start();
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await server.stop();
    });
    Future<(int, Map)> call(String who, String method, String path, [Object? body]) async {
      final req = await client.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}/$who/api/coach/$path'));
      req.headers.set('authorization', 'Basic ${base64.encode(utf8.encode(who == 'ali' ? 'ali:adminpass' : 'sara:sara1234'))}');
      if (body != null) req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close();
      return (res.statusCode, jsonDecode(await utf8.decoder.bind(res).join()) as Map);
    }

    final ali = server.spaceOf('ali')!.coach..chatWait = const Duration(milliseconds: 50);
    final gate = Completer<void>();
    bench.fake = FakeProvider((_) async {
      await gate.future;
      return Bench.answer();
    });
    expect((await call('ali', 'POST', 'chat', {'text': 'سلام', 'cid': 'c1'})).$2, {'cid': 'c1', 'state': 'running'});
    gate.complete();
    await ali.idle;
    expect((await call('ali', 'GET', 'chat/c1')).$2['state'], 'done');
    expect((await call('sara', 'GET', 'chat/c1')).$1, 404);

    expect((await call('ali', 'GET', 'cost?kind=week')).$2, {'kind': 'week', 'cost': null});
    expect((await call('ali', 'GET', 'cost?kind=x')).$1, 400);
    expect((await call('ali', 'POST', 'jobs', {'jid': 'j', 'kind': 'week'})).$1, 200);
    await ali.idle;
    expect((await call('ali', 'GET', 'jobs/j')).$2['state'], 'done');
    expect((await call('ali', 'GET', 'cost?kind=week')).$2['cost'], containsPair('jobs', 1));
    expect((await call('sara', 'GET', 'cost?kind=week')).$2, {'kind': 'week', 'cost': null});
    expect((await call('sara', 'GET', 'jobs/j')).$1, 404);
    expect((await call('sara', 'POST', 'jobs/use', {'jid': 'j'})).$1, 404);
    expect((await call('ali', 'POST', 'jobs/use', {'jid': 'j'})).$2['state'], 'done');
    expect((await call('ali', 'POST', 'ops', {'gid': 'g', 'index': 0, 'op': action('edit_memory', {'do': 'add', 'text': 'x', 'topic': 'food'})})).$1, 200);
    expect((await call('sara', 'POST', 'ops/undo', {'gid': 'g'})).$1, 404);
    expect((await call('ali', 'POST', 'ops/undo', {'gid': 'g'})).$2['list'], hasLength(1));

    // The daily backup of this folder, made now.
    await ali.store.updateList('proposals', (_) => [{'id': 'p'}]);
    await ali.store.updateList('expectations', (_) => [{'id': 'e'}]);
    final f = await Backups(data, 'backup-pass').daily();
    await server.backups.daily();
    if (f != null) await f.delete();
    final zip = ZipDecoder().decodeBytes(Backups.decrypt(await (await Backups(data, 'backup-pass').daily())!.readAsBytes(), 'backup-pass'));
    expect([for (final x in zip.files) x.name],
        containsAll([for (final d in ['ops', 'proposals', 'jobs', 'drafts', 'expectations', 'threads']) endsWith('coach/$d.json')]));
  });
}
