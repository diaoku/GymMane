import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:gymmane_server/gymmane_server.dart';
import 'package:gymmane_server/src/backup.dart';
import 'package:gymmane_server/src/coach/prompts.dart' show reviewSystem;
import 'package:gymmane_server/src/passwords.dart';
import 'package:gymmane_server/src/people.dart';
import 'package:test/test.dart';

const _key = 'sk-shared-0123456789';
const _reza = 'reza:secret12';
const _ali = 'ali:adminpass';

class _Slow implements LlmProvider {
  _Slow(this.answer);

  final Future<LlmReply> Function(LlmRequest r) answer;
  int calls = 0;

  @override
  String get id => 'slow';

  @override
  Future<LlmReply> complete(LlmRequest request) {
    calls++;
    return answer(request);
  }
}

void main() {
  late Directory tmp;
  late GymManeServer server;
  late HttpClient client;
  late LlmProvider llm;
  final usedKeys = <String>[];
  final answer = jsonEncode({'reply_fa': 'ok', 'summary_fa': 'x', 'days': [], 'memory': {}, 'gyms': []});

  Future<void> boot({String? people = 'Ali:adminpass, Sara:sara1234', CoachKeys keys = const CoachKeys(), String? backup, String? sync}) async {
    server = GymManeServer(
        Config(
          port: 0,
          host: '127.0.0.1',
          dataDir: tmp.path,
          webDir: tmp.path,
          syncDir: sync,
          password: null,
          keepDays: 3,
          people: Config.parsePeople(people),
          coach: keys,
          backupPassword: backup,
        ),
        providerFor: (_, key) {
          usedKeys.add(key);
          return llm;
        });
    await server.start();
  }

  void put(String path, Object? json) {
    final f = File('${tmp.path}/$path')..parent.createSync(recursive: true);
    f.writeAsStringSync(jsonEncode(json));
  }

  Object? disk(String path) => jsonDecode(File('${tmp.path}/$path').readAsStringSync());

  Future<(int, String)> call(String method, String path, {Object? body, String? auth, Map<String, String> headers = const {}}) async {
    final req = await client.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}$path'))
      ..followRedirects = false;
    if (auth != null) req.headers.set('authorization', 'Basic ${base64.encode(utf8.encode(auth))}');
    headers.forEach(req.headers.set);
    if (body is String) {
      req.headers.set('content-type', 'application/x-www-form-urlencoded');
      req.write(body);
    } else if (body != null) {
      req.add(utf8.encode(jsonEncode(body)));
    }
    final res = await req.close();
    return (res.statusCode, await utf8.decoder.bind(res).join());
  }

  Future<Map<String, dynamic>> ok(String method, String path, {Object? body, String auth = _ali}) async {
    final (status, text) = await call(method, path, body: body, auth: auth);
    expect(status, 200, reason: '$method $path: $text');
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> admin(String action, Map<String, Object?> body) => ok('POST', '/ali/api/admin/people/$action', body: body);

  Future<void> addReza({num cap = 1000000, bool ai = true}) async {
    await call('POST', '/signup', body: 'label=Reza&password=secret12&password2=secret12');
    await admin('approve', {'name': 'reza', 'cap': cap, 'currency': 'IRT', 'ai': ai});
  }

  Map personIn(Map<String, dynamic> list, String name) => (list['people'] as List).firstWhere((p) => p['name'] == name) as Map;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ai');
    client = HttpClient();
    usedKeys.clear();
    llm = FakeProvider((_) => answer);
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
    await tmp.delete(recursive: true);
  });

  FakeProvider fake() => llm as FakeProvider;

  // Every coach route that calls a model.
  const paid = <(String, Map<String, Object?>)>[
    ('chat', {'text': 'سلام'}),
    ('plan/week', {}),
    ('plan/today', {}),
    ('plan/block', {'weeks': 8}),
    ('meals/week', {}),
    ('food', {'photos': ['a.jpg'], 'consent': true}),
    ('food/text', {'text': 'ماست'}),
    ('body', {'photos': {'front': 'a.jpg'}, 'consent': true}),
    ('health/blood', {'text': 'Ferritin 12'}),
    ('report/week', {}),
    ('report/month', {}),
    ('habits/quit', {'method': 'cold'}),
    ('habits/craving', {'level': 5}),
    ('set', {'exercise': 'squat'}),
  ];

  test('no cap, AI off or cap reached: every paid route refuses before any call, the rest works', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    await server.spaceOf('reza')!.media.write('a.jpg', [0xff, 0xd8, 0xff]);
    await server.spaceOf('sara')!.media.write('a.jpg', [0xff, 0xd8, 0xff]);

    Future<void> refused(String who, String auth, int status, String code) async {
      for (final (route, body) in paid) {
        final (s, text) = await call('POST', '/$who/api/coach/$route', body: body, auth: auth);
        expect(s, status, reason: '$route: $text');
        expect((jsonDecode(text) as Map)['error'], code, reason: route);
      }
      expect(fake().seen, isEmpty);
      expect(await server.spaceOf(who)!.coach.store.readList('usage').then((l) => l.where((u) => (u as Map)['op'] != 'old')), isEmpty);
      // Everything that needs no AI goes on.
      for (final route in ['status', 'plans', 'meals', 'habits', 'reports', 'threads']) {
        expect((await call('GET', '/$who/api/coach/$route', auth: auth)).$1, 200, reason: route);
      }
      await ok('POST', '/$who/api/coach/checkin', body: {'energy': 5}, auth: auth);
      await ok('POST', '/$who/api/coach/habits/log', body: {'caffeine': 1}, auth: auth);
      final status_ = await ok('GET', '/$who/api/coach/status', auth: auth);
      expect((status_['usage'] as Map)['blocked'], code);
      expect((status_['usage'] as Map)['message'], isNotEmpty);
    }

    await refused('sara', 'sara:sara1234', 412, 'no_cap');
    await admin('ai', {'name': 'reza', 'ai': false});
    await refused('reza', _reza, 403, 'ai_off');
    await admin('ai', {'name': 'reza', 'ai': true, 'cap': 100, 'currency': 'IRT'});
    await server.spaceOf('reza')!.coach.store.append('usage', {'at': DateTime.now().toUtc().toIso8601String(), 'op': 'old', 'toman': 100.0});
    await refused('reza', _reza, 402, 'budget');

    // A change applies to the next call, without a restart.
    await admin('ai', {'name': 'reza', 'cap': 1000000, 'currency': 'IRT'});
    await ok('POST', '/reza/api/coach/chat', body: {'text': 'سلام'}, auth: _reza);
    expect(fake().seen, hasLength(1));
    expect(usedKeys, [_key]);
  });

  test('every paid route works with a cap, so the walk above walks the right routes', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    await server.spaceOf('reza')!.media.write('a.jpg', [0xff, 0xd8, 0xff]);
    for (final (route, body) in paid) {
      final before = fake().seen.length;
      await ok('POST', '/reza/api/coach/$route', body: body, auth: _reza);
      expect(fake().seen.length, greaterThan(before), reason: route);
    }
  });

  test('five calls at once cannot pass the cap by more than one reserved price', () async {
    final gate = Completer<void>();
    final slow = _Slow((r) async {
      await gate.future;
      return LlmReply(answer, LlmUsage(input: 1000, output: r.maxTokens), model: r.model);
    });
    llm = slow;
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza(cap: 1500);
    final store = server.spaceOf('reza')!.coach.store;
    final all = [for (var i = 0; i < 5; i++) call('POST', '/reza/api/coach/food/text', body: {'text': 'ماست $i'}, auth: _reza)];
    for (var i = 0; i < 400 && slow.calls < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final held = [for (final u in await store.readList('usage')) ((u as Map)['toman'] as num).toDouble()];
    final reserved = held.fold(0.0, (a, b) => a > b ? a : b);
    expect(held.fold(0.0, (a, b) => a + b), lessThan(1500 + reserved));
    gate.complete();
    final codes = [for (final r in await Future.wait(all)) r.$1];
    expect(codes.where((c) => c == 200).length, slow.calls);
    expect(codes.where((c) => c == 402).length, 5 - slow.calls);
    expect(slow.calls, inInclusiveRange(1, 2));
    final use = await server.spaceOf('reza')!.coach.usage();
    expect(use['toman'], lessThan(1500 + reserved));
    expect(use['estimated'], 0);
  });

  test('the reserved price is corrected, given back or kept, by what is known about the call', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    Future<Map<String, Object?>> after(Future<LlmReply> Function(LlmRequest) f, int status) async {
      llm = _Slow(f);
      expect((await call('POST', '/reza/api/coach/food/text', body: {'text': 'x'}, auth: _reza)).$1, status);
      return server.spaceOf('reza')!.coach.usage();
    }

    var u = await after((r) async => LlmReply(answer, const LlmUsage(input: 700, output: 300), model: r.model), 200);
    final real = u['toman'] as double;
    expect(real, closeTo(jarvisTomanPerMillion / 1000, 0.001));
    expect(u['estimated'], 0);

    u = await after((_) async => throw LlmException('no money for $_key', status: 429), 502);
    expect(u['toman'], real, reason: 'a refused request costs nothing');
    u = await after((_) async => throw LlmException('network', unsent: true), 502);
    expect(u['calls'], 1);

    for (final status in [500, 502, 503, 529]) {
      u = await after((_) async => throw LlmException('down', status: status), 502);
      expect([u['toman'], u['calls']], [real, 1], reason: 'a failed call ($status) does not eat the cap');
    }

    // The model may have worked: the price of the question stays, not that of an answer nobody got.
    var asked = 0.0;
    Future<LlmReply> lost(LlmRequest r, Object error) async {
      asked = r.inputEstimate * jarvisTomanPerMillion / 1e6;
      throw error;
    }

    u = await after((r) => lost(r, LlmException('timeout')), 502);
    expect(u['estimated'], 1);
    var sum = real + asked;
    expect(u['toman'], closeTo(sum, 0.001));
    u = await after((r) => lost(r, LlmException('gateway', status: 504)), 502);
    expect(u['toman'], closeTo(sum += asked, 0.001));
    u = await after((r) => lost(r, StateError('crash')), 500);
    expect(u['toman'], closeTo(sum += asked, 0.001));
    expect(u['estimated'], 3);
    u = await after((r) async => LlmReply(answer, const LlmUsage(), model: r.model), 200);
    expect(u['estimated'], 4, reason: 'an answer without token counts');
    expect(u['toman'], closeTo(sum + asked + 8000 * jarvisTomanPerMillion / 1e6, 0.001), reason: 'counts at the highest price');
  });

  test('the cap reached between plan and review keeps the paid plan', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    llm = _Slow((r) async {
      await server.ai.setPerson('reza', cap: 1);
      return LlmReply(answer, const LlmUsage(input: 700, output: 300), model: r.model);
    });
    await ok('POST', '/reza/api/coach/plan/week', body: {}, auth: _reza);
    expect((llm as _Slow).calls, 1);
    expect(((await server.spaceOf('reza')!.coach.plans())['week'] as Map)['summary_fa'], 'x');
  });

  test('a review that cannot be read does not cost the paid plan', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    llm = FakeProvider((r) => r.system == reviewSystem ? '{"approved": fal' : answer);
    await ok('POST', '/reza/api/coach/plan/week', body: {}, auth: _reza);
    expect(fake().seen, hasLength(2));
    final coach = server.spaceOf('reza')!.coach;
    expect(((await coach.plans())['week'] as Map)['summary_fa'], 'x');
    expect((await coach.usage())['calls'], 2);
  });

  test('the cap reached before the corrections: the plan is kept and not shown as approved', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    final review = jsonEncode({'approved': false, 'must_fix': ['no lunges'], 'issues_fa': ['زانو']});
    llm = _Slow((r) async {
      final reviewing = r.system == reviewSystem;
      if (reviewing) await server.ai.setPerson('reza', cap: 1);
      return LlmReply(reviewing ? review : answer, const LlmUsage(input: 700, output: 300), model: r.model);
    });
    await ok('POST', '/reza/api/coach/plan/week', body: {}, auth: _reza);
    expect((llm as _Slow).calls, 2);
    final week = (await server.spaceOf('reza')!.coach.plans())['week'] as Map;
    expect(week.containsKey('review'), isFalse);
    expect((week['reviewOpen'] as Map)['must_fix'], ['no lunges']);
  });

  test('usage of this month is never dropped from the list', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    final now = DateTime.now().toUtc().toIso8601String();
    final store = server.spaceOf('reza')!.coach.store;
    await store.write('usage', [
      {'at': '2020-01-01T00:00:00Z', 'toman': 7},
      {'at': '2020-01-02T00:00:00Z', 'toman': 7},
      for (var i = 0; i < 4999; i++) {'at': now, 'toman': 1},
    ]);
    await ok('POST', '/reza/api/coach/food/text', body: {'text': 'x'}, auth: _reza);
    final list = await store.readList('usage');
    expect(list, hasLength(5000));
    expect(list.where((u) => '${(u as Map)['at']}'.startsWith('2020')), isEmpty);
  });

  test('a member changes personal settings only', () async {
    await boot();
    await addReza();
    final before = File('${tmp.path}/ai.json').readAsStringSync();
    for (final body in <Map<String, Object?>>[
      {'provider': 'anthropic'},
      {'models': {'chat': 'x'}},
      {'tomanPerMillion': 1},
      {'budgetToman': 1e9},
      {'budgetUsd': 100},
      {'review': false},
      {'keys': {'jarvis': 'mine'}},
      {'cap': 5e9, 'sharePartner': true},
    ]) {
      final (status, text) = await call('PUT', '/reza/api/coach/settings', body: body, auth: _reza);
      expect(status, 403, reason: '$body');
      expect((jsonDecode(text) as Map)['error'], 'admin_only');
    }
    expect(File('${tmp.path}/ai.json').readAsStringSync(), before);
    expect((await server.spaceOf('reza')!.coach.settings()).sharePartner, isFalse);
    expect((await ok('PUT', '/reza/api/coach/settings', body: {'sharePartner': true}, auth: _reza))['sharePartner'], true);
    for (final (method, path) in [('GET', 'ai'), ('PUT', 'ai'), ('GET', 'people'), ('POST', 'people/ai'), ('GET', 'backup')]) {
      final (status, _) = await call(method, '/reza/api/admin/$path', body: method == 'GET' ? null : {'name': 'reza', 'cap': 9e9}, auth: _reza);
      expect(status, 403, reason: path);
    }
  });

  test('a key typed by the admin is used for everybody and appears nowhere', () async {
    await boot(keys: const CoachKeys(jarvis: 'env-key'), backup: 'backup-pass');
    await addReza();
    final seen = <String>[];
    Future<void> keep(String method, String path, {Object? body, String auth = _ali}) async => seen.add((await call(method, path, body: body, auth: auth)).$2);

    await ok('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza);
    final shown = await ok('PUT', '/ali/api/admin/ai', body: {'keys': {'jarvis': '  $_key '}});
    expect(((shown['providers'] as Map)['jarvis'] as Map)['hasKey'], true);
    seen.add(jsonEncode(shown));
    await ok('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza);
    expect(usedKeys, ['env-key', _key]);

    llm = _Slow((_) async => throw LlmException('Incorrect API key provided: $_key', status: 401));
    for (final (who, auth) in [('reza', _reza), ('ali', _ali)]) {
      if (who == 'ali') await admin('ai', {'name': 'ali', 'cap': 1000000, 'currency': 'IRT'});
      await keep('POST', '/$who/api/coach/chat', body: {'text': 'x'}, auth: auth);
      expect(seen.last, contains('bad_key'));
      for (final route in ['status', 'settings', 'usage', 'export/monthly', 'export/medical']) {
        await keep('GET', '/$who/api/coach/$route', auth: auth);
      }
      await keep('GET', '/$who/api/state', auth: auth);
    }
    await keep('GET', '/ali/api/admin/ai');
    await keep('GET', '/ali/api/admin/people');
    // A wrong key must not come back in the error either.
    await keep('PUT', '/ali/api/admin/ai', body: {'keys': {'jarvis': '$_key\nx'}});
    expect(seen.last, contains('bad_value'));
    // The web folder of this test is the data folder itself.
    for (final path in ['/ai.json', '/AI.json', '/ai.json.', '/x/../ai.json', '/ali/ai.json', '/ai.json.tmp', '/people.json', '/login.key',
      '/vapid.json', '/coach/settings.json', '/ali/coach/usage.json', '/state.json', '/ali/coach%5Csettings.json', '/people/reza/coach/usage.json']) {
      for (final auth in [null, _ali]) {
        final (status, text) = await call('GET', path, auth: auth);
        expect(status, isNot(200), reason: path);
        seen.add(text);
      }
    }
    expect(seen.join(), isNot(contains(_key)));

    final holders = [
      for (final f in tmp.listSync(recursive: true).whereType<File>())
        if (!f.path.endsWith('.enc') && latin1.decode(f.readAsBytesSync()).contains(_key)) f.uri.pathSegments.last,
    ];
    expect(holders, ['ai.json']);

    await ok('PUT', '/ali/api/admin/ai', body: {'keys': {'jarvis': ''}});
    llm = FakeProvider((_) => answer);
    await ok('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza);
    expect(usedKeys.last, 'env-key');
  });

  test('one wrong value in admin/ai changes nothing', () async {
    await boot();
    for (final bad in <Map<String, Object?>>[
      {'provider': 'evil'},
      {'tomanPerMillion': 0},
      {'review': 'no'},
      {'models': {'chat': 3}},
      {'keys': {'evil': 'x'}},
      {'keys': {'jarvis': 'با فاصله'}},
    ]) {
      final (status, _) = await call('PUT', '/ali/api/admin/ai', body: {'review': false, ...bad}, auth: _ali);
      expect(status, 400, reason: '$bad');
    }
    expect((await ok('GET', '/ali/api/admin/ai'))['review'], true);
    final out = await ok('PUT', '/ali/api/admin/ai', body: {'provider': 'jarvis', 'models': {'chat': 'GEMINI_4_NEON'}, 'tomanPerMillion': 90000, 'review': false});
    expect([(out['models'] as Map)['chat'], out['tomanPerMillion'], out['review']], ['GEMINI_4_NEON', 90000, false]);
    // Another provider costs another currency: the caps no longer fit and nobody is let through by mistake.
    await addReza();
    await ok('PUT', '/ali/api/admin/ai', body: {'provider': 'anthropic', 'keys': {'anthropic': 'k'}});
    expect((await call('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza)).$1, 412);
    expect(personIn(await ok('GET', '/ali/api/admin/people'), 'reza')['needsCap'], true);
  });

  test('blocking works on the next request, ends the sessions and stops push', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    final login = await client.openUrl('POST', Uri.parse('http://127.0.0.1:${server.port}/reza/login'))
      ..followRedirects = false;
    login.headers.set('content-type', 'application/x-www-form-urlencoded');
    login.write('password=secret12');
    final res = await login.close();
    await res.drain<void>();
    final session = {'cookie': res.headers.value('set-cookie')!.split(';').first};
    expect((await call('GET', '/reza/api/info', headers: session)).$1, 200);
    await ok('PUT', '/reza/api/coach/health', body: {'allergies': 'بادام'}, auth: _reza);
    final space = server.spaceOf('reza')!;

    // A plan is being written: its review must not start any more.
    llm = _Slow((r) async {
      await admin('disable', {'name': 'reza'});
      return LlmReply(answer, const LlmUsage(input: 1, output: 1), model: r.model);
    });
    final (late, _) = await call('POST', '/reza/api/coach/plan/week', body: {}, headers: session);
    expect(late, 403);
    expect((llm as _Slow).calls, 1);

    for (final path in ['info', 'state', 'rev', 'health', 'coach/status', 'coach/plans', 'coach/challenges', 'fonts', 'media/a.jpg', 'admin/people']) {
      expect((await call('GET', '/reza/api/$path', headers: session)).$1, 401, reason: path);
      expect((await call('GET', '/reza/api/$path', auth: _reza)).$1, 401, reason: path);
    }
    for (final (route, body) in paid) {
      expect((await call('POST', '/reza/api/coach/$route', body: body, headers: session)).$1, 401, reason: route);
    }
    expect((await call('PUT', '/reza/api/state', body: {'a': 1}, headers: session)).$1, 401);
    expect(server.spaces.contains(space), isFalse, reason: 'reminders are sent to the loaded spaces only');
    expect((await call('GET', '/')).$2, isNot(contains('/reza/')));

    await admin('enable', {'name': 'reza'});
    expect((await call('GET', '/reza/api/info', headers: session)).$1, 401, reason: 'the old session has ended');
    expect((await ok('GET', '/reza/api/coach/health', auth: _reza))['allergies'], 'بادام');
    expect(server.spaceOf('reza'), same(space));
  });

  test('people from GYMMANE_PEOPLE can be blocked too, the admin cannot', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    expect((await call('GET', '/sara/api/info', auth: 'sara:sara1234')).$1, 200);
    await admin('disable', {'name': 'sara'});
    expect((await call('GET', '/sara/api/info', auth: 'sara:sara1234')).$1, 401);
    expect((await call('POST', '/ali/api/admin/people/disable', body: {'name': 'ali'}, auth: _ali)).$1, 400);
    // Nobody can take the name of a blocked person.
    expect((await call('POST', '/signup', body: 'label=Sara&password=secret12&password2=secret12')).$2, contains('قبلاً ثبت شده'));
    await server.stop();
    await boot(keys: const CoachKeys(jarvis: _key));
    expect((await call('GET', '/sara/api/info', auth: 'sara:sara1234')).$1, 401);
    expect(personIn(await ok('GET', '/ali/api/admin/people'), 'sara')['status'], 'disabled');
    await admin('enable', {'name': 'sara'});
    expect((await call('GET', '/sara/api/info', auth: 'sara:sara1234')).$1, 200);
  });

  test('the list shows cap and use, and first who waits', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await admin('ai', {'name': 'ali', 'cap': 900000, 'currency': 'IRT', 'friday': false});
    await addReza(cap: 700000);
    await ok('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza);
    await call('POST', '/signup', body: 'label=Mina&password=secret12&password2=secret12');
    final list = await ok('GET', '/ali/api/admin/people');
    expect([for (final p in list['people'] as List) p['name']], ['mina', 'sara', 'ali', 'reza']);
    final reza = personIn(list, 'reza');
    expect([reza['cap'], reza['currency'], reza['ai'], reza['friday'], reza['needsCap']], [700000, 'IRT', true, true, false]);
    expect((reza['usage'] as Map)['calls'], 1);
    expect((reza['usage'] as Map)['left'], lessThan(700000));
    expect([personIn(list, 'ali')['friday'], personIn(list, 'ali')['admin']], [false, true]);
    final mine = await ok('GET', '/reza/api/coach/usage', auth: _reza);
    expect([mine['cap'], mine['budgetToman'], mine['currency']], [700000, 700000, 'IRT']);
  });

  test("first start: the admin's own settings are taken over, the members' are not", () async {
    put('coach/settings.json', {
      'provider': 'jarvis',
      'models': {'chat': 'GEMINI_4_NEON'},
      'budgetToman': 800000,
      'budgetUsd': 5,
      'tomanPerMillion': 100000,
      'review': false,
      'sharePartner': true,
      'onboarded': true,
      'keys': {'jarvis': _key},
    });
    put('people/reza/coach/settings.json', {'budgetToman': 1e9, 'keys': {'jarvis': 'own-key'}, 'onboarded': true});
    put('people/sara/coach/settings.json', {'provider': 'jarvis', 'keys': {'jarvis': _key}});
    put('people.json', [
      {'name': 'reza', 'label': 'Reza', 'password': 'secret12', 'status': 'active', 'at': ''},
    ]);
    await boot();
    final ai = server.ai;
    expect([ai.provider, ai.keyOf('jarvis'), ai.model('chat'), ai.tomanPerMillion, ai.review], ['jarvis', _key, 'GEMINI_4_NEON', 100000, false]);
    expect(ai.capOf('ali'), 800000);
    expect(ai.capOf('reza'), isNull);

    final own = disk('coach/settings.json') as Map;
    expect(own.containsKey('keys'), isFalse);
    expect([own['sharePartner'], own['onboarded'], own['budgetUsd']], [true, true, 5]);
    expect((disk('people/sara/coach/settings.json') as Map).containsKey('keys'), isFalse, reason: 'a copy of the shared key');
    expect(((disk('people/reza/coach/settings.json') as Map)['keys'] as Map)['jarvis'], 'own-key', reason: 'nothing is deleted silently');

    expect((await call('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza)).$1, 412);
    final list = await ok('GET', '/ali/api/admin/people');
    expect([personIn(list, 'reza')['oldKey'], personIn(list, 'reza')['needsCap'], personIn(list, 'sara')['oldKey']], [true, true, false]);
    await admin('ai', {'name': 'reza', 'cap': 5000, 'currency': 'IRT'});
    await ok('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: _reza);
    expect(usedKeys, [_key]);
    final mine = await ok('GET', '/reza/api/coach/settings', auth: _reza);
    expect(jsonEncode(mine), isNot(contains('own-key')));
    expect(mine['oldKey'], true);
    expect((await ok('PUT', '/reza/api/coach/settings', body: {'forgetOldKey': true}, auth: _reza))['oldKey'], false);

    await server.stop();
    await boot();
    expect(server.ai.capOf('ali'), 800000);
    expect(server.ai.keyOf('jarvis'), _key);
  });

  test('a key from the environment stays in use on the first start; the stored one is kept aside', () async {
    put('coach/settings.json', {'provider': 'jarvis', 'keys': {'jarvis': 'old-typed'}});
    await boot(keys: const CoachKeys(jarvis: 'env-key', budgetToman: 1234));
    expect(server.ai.keyOf('jarvis'), 'env-key');
    expect(server.ai.capOf('ali'), 1234);
    expect(server.ai.capOf('sara'), isNull, reason: "the budget of the environment is the admin's own");
    final shown = await ok('GET', '/ali/api/admin/ai');
    expect(((shown['providers'] as Map)['jarvis'] as Map)['unusedKey'], true);
    expect(jsonEncode(disk('ai.json')), contains('old-typed'));
  });

  test('an unreadable ai.json switches the AI off and is not written over', () async {
    File('${tmp.path}/ai.json').writeAsStringSync('{"keys": {"jar');
    await boot(keys: const CoachKeys(jarvis: _key, budgetToman: 1000));
    expect((await call('POST', '/ali/api/coach/chat', body: {'text': 'x'}, auth: _ali)).$1, 503);
    expect((await call('PUT', '/ali/api/admin/ai', body: {'review': false}, auth: _ali)).$1, 500);
    expect(File('${tmp.path}/ai.json').readAsStringSync(), '{"keys": {"jar');
    expect(fake().seen, isEmpty);
  });

  test('a single install: its person is the admin, and keeps the cap when others join', () async {
    await boot(people: null);
    expect((await call('PUT', '/api/coach/settings', body: {'provider': 'jarvis', 'keys': {'jarvis': _key}, 'budgetToman': 0})).$1, 200);
    expect((await call('POST', '/api/coach/chat', body: {'text': 'x'})).$1, 412, reason: 'an empty field is not a cap');
    expect((await call('PUT', '/api/coach/settings', body: {'budgetToman': 300000})).$1, 200);
    expect((await call('POST', '/api/coach/chat', body: {'text': 'x'})).$1, 200);
    final list = jsonDecode((await call('GET', '/api/admin/people')).$2) as Map;
    expect((list['people'] as List).single['cap'], 300000);
    await server.stop();
    await boot();
    expect(server.ai.capOf('ali'), 300000);
    expect(server.ai.keyOf('jarvis'), _key);
  });

  // ---------- found in the review of WP12 ----------

  Iterable<File> brokenCopies() => tmp.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('.broken-'));

  test('an unreadable usage list does not give a new month of money', () async {
    for (final damaged in ['[{"at": "2026', '{"a": 1}']) {
      put('ai.json', {'people': {'sara': {'cap': 1000000, 'currency': 'IRT'}}});
      File('${tmp.path}/people/sara/coach/usage.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(damaged);
      await boot(keys: const CoachKeys(jarvis: _key));
      final (status, text) = await call('POST', '/sara/api/coach/chat', body: {'text': 'x'}, auth: 'sara:sara1234');
      expect(status, 503, reason: text);
      expect((jsonDecode(text) as Map)['error'], 'usage_file');
      expect(fake().seen, isEmpty);
      expect(((await ok('GET', '/sara/api/coach/status', auth: 'sara:sara1234'))['usage'] as Map)['blocked'], 'usage_file');
      expect(personIn(await ok('GET', '/ali/api/admin/people'), 'sara')['needsCap'], true);
      expect(File('${tmp.path}/people/sara/coach/usage.json').readAsStringSync(), damaged);

      // The admin decides: a cap set again starts a new list, the damaged one is kept.
      await admin('ai', {'name': 'sara', 'cap': 1000000, 'currency': 'IRT'});
      await ok('POST', '/sara/api/coach/chat', body: {'text': 'x'}, auth: 'sara:sara1234');
      expect(brokenCopies().single.readAsStringSync(), damaged);
      brokenCopies().single.deleteSync();
      llm = FakeProvider((_) => answer);
      await server.stop();
    }
    await boot();
  });

  test('looking at the list of people writes nothing, also for a blocked person with a damaged file', () async {
    put('ai.json', {'people': {'sara': {'cap': 5, 'currency': 'IRT', 'blocked': true}}});
    File('${tmp.path}/people/sara/coach/settings.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('{"keys"');
    await boot();
    for (var i = 0; i < 3; i++) {
      await ok('GET', '/ali/api/admin/people');
      await Future<void>.delayed(const Duration(milliseconds: 3));
    }
    expect(brokenCopies(), isEmpty);
  });

  test('a call that waited over the end of a month counts in the month it starts in', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    final store = server.spaceOf('reza')!.coach.store;
    await store.readList('usage');
    final gate = Completer<void>();
    final busy = store.updateList('usage', (list) async {
      await gate.future;
      return list;
    });
    final waiting = ok('POST', '/reza/api/coach/food/text', body: {'text': 'x'}, auth: _reza);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final released = DateTime.now().toUtc();
    gate.complete();
    await busy;
    await waiting;
    final at = DateTime.parse('${((await store.readList('usage')).single as Map)['at']}');
    expect(at.isBefore(released), isFalse);
  });

  test('ai.json with wrong types: the server starts, nobody gets money or access by it, the file stays', () async {
    put('ai.json', {'tomanPerMillion': -5, 'people': {'sara': {'cap': '500000', 'currency': 'IRT', 'blocked': 'true'}, 'ali': {'cap': '9', 'currency': 'IRT'}}});
    await boot(keys: const CoachKeys(jarvis: _key));
    expect((await call('GET', '/sara/api/info', auth: 'sara:sara1234')).$1, 401);
    expect((await call('POST', '/ali/api/coach/chat', body: {'text': 'x'}, auth: _ali)).$1, 412);
    expect(server.ai.tomanPerMillion, jarvisTomanPerMillion);
    await server.stop();
    for (final bad in [{'people': []}, {'people': {'sara': 'blocked'}}, {'keys': 'x'}, {'models': 1}, []]) {
      put('ai.json', bad);
      final before = File('${tmp.path}/ai.json').readAsStringSync();
      await boot(keys: const CoachKeys(jarvis: _key, budgetToman: 1000));
      expect((await call('POST', '/ali/api/coach/chat', body: {'text': 'x'}, auth: _ali)).$1, 503, reason: '$bad');
      expect((await call('PUT', '/ali/api/admin/ai', body: {'review': false}, auth: _ali)).$1, 500, reason: '$bad');
      expect(File('${tmp.path}/ai.json').readAsStringSync(), before);
      await server.stop();
    }
    expect(fake().seen, isEmpty);
    File('${tmp.path}/ai.json').deleteSync();
    await boot();
  });

  test('corrections that fail for any reason keep the paid plan, not shown as approved', () async {
    await boot(keys: const CoachKeys(jarvis: _key));
    await addReza();
    final review = jsonEncode({'approved': false, 'must_fix': ['no lunges'], 'issues_fa': []});
    for (final fail in <Future<LlmReply> Function()>[
      () async => throw LlmException('down', status: 503),
      () async => const LlmReply('{"days": [', LlmUsage(input: 1, output: 1)),
      () async => const LlmReply('', LlmUsage(input: 1, output: 1), refused: true),
    ]) {
      await server.spaceOf('reza')!.coach.store.write('plans', {});
      final slow = _Slow((r) async => LlmReply(r.system == reviewSystem ? review : answer, const LlmUsage(input: 1, output: 1), model: r.model));
      llm = _Slow((r) => slow.calls < 2 ? slow.complete(r) : fail());
      await ok('POST', '/reza/api/coach/plan/week', body: {}, auth: _reza);
      final week = (await server.spaceOf('reza')!.coach.plans())['week'] as Map;
      expect([week['summary_fa'], week.containsKey('review'), (week['reviewOpen'] as Map)['must_fix']], ['x', false, ['no lunges']]);
    }
  });

  test('the old settings page saves everything or nothing', () async {
    await boot();
    await ok('PUT', '/ali/api/admin/ai', body: {'keys': {'jarvis': 'first'}});
    final (status, _) = await call('PUT', '/ali/api/coach/settings',
        body: {'provider': 'jarvis', 'review': false, 'keys': {'jarvis': 'second'}, 'budgetToman': 1e13, 'sharePartner': true}, auth: _ali);
    expect(status, 400);
    expect([server.ai.keyOf('jarvis'), server.ai.review], ['first', true]);
    // With another provider the cap is checked in the new currency.
    await ok('PUT', '/ali/api/coach/settings', body: {'provider': 'anthropic', 'budgetUsd': 20});
    expect(server.ai.capOf('ali'), 20);
  });

  test('admin/ai with a body that cannot be read is an error, not a silent ok', () async {
    await boot();
    expect((await call('PUT', '/ali/api/admin/ai', body: 'not json', auth: _ali)).$1, 400);
    expect((await call('PUT', '/ali/api/admin/ai', body: {'keys': {'jarvis': 'x' * 9000}}, auth: _ali)).$1, 400);
  });

  test('blocking while the person is being let in waits for it and then stops everything', () async {
    await boot(sync: '${tmp.path}/sync');
    await addReza();
    final space = server.spaceOf('reza')!;
    await admin('disable', {'name': 'reza'});
    // The phone sync looks at a new file for a moment, so opening takes that long.
    File('${tmp.path}/people/reza/sync/gymmane-auto-2026-01-01.zip').writeAsStringSync('x');
    final open = admin('enable', {'name': 'reza'});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final block = admin('disable', {'name': 'reza'});
    await Future.wait([open, block]);
    expect(server.spaceOf('reza'), isNull);
    expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 401);
    expect(File('${tmp.path}/people/reza/login.key').existsSync(), isFalse, reason: 'every session has ended');
    await admin('enable', {'name': 'reza'});
    expect(server.spaceOf('reza'), same(space), reason: 'never two spaces writing the same files');
    expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 200);
  });

  test('copies of the shared key in folders of people who are not on the list are removed too', () async {
    put('coach/settings.json', {'keys': {'jarvis': _key}});
    put('people/gone/coach/settings.json', {'onboarded': true, 'keys': {'jarvis': _key, 'openai': 'their-own'}});
    await boot(people: null);
    expect(disk('people/gone/coach/settings.json'), {'onboarded': true, 'keys': {'openai': 'their-own'}});
    expect(server.ai.keyOf('jarvis'), _key);
  });

  test('personal files are not served when the data folder lies inside the web folder', () async {
    put('people/sara/coach/settings.json', {'keys': {'jarvis': 'their-own'}});
    server = GymManeServer(Config(
        port: 0, host: '127.0.0.1', dataDir: tmp.path, webDir: tmp.parent.path, syncDir: null, password: null, keepDays: 3,
        people: Config.parsePeople('Ali:adminpass')));
    await server.start();
    final name = tmp.uri.pathSegments.lastWhere((p) => p.isNotEmpty);
    for (final path in ['people/sara/coach/settings.json', 'owner.txt', 'state.json']) {
      expect((await call('GET', '/$name/$path')).$1, 404, reason: path);
    }
    await server.stop();
    File('${tmp.path}/web/people.js')
      ..parent.createSync()
      ..writeAsStringSync('ok');
    server = GymManeServer(Config(
        port: 0, host: '127.0.0.1', dataDir: tmp.path, webDir: '${tmp.path}/web', syncDir: null, password: null, keepDays: 3,
        people: Config.parsePeople('Ali:adminpass')));
    await server.start();
    expect((await call('GET', '/people.js')).$2, 'ok', reason: 'a web folder inside the data folder still works');
  });

  test('a stored key that cannot be sent is kept aside, and a call with one costs nothing', () async {
    put('coach/settings.json', {'keys': {'jarvis': 'کلید'}});
    await boot();
    expect(server.ai.keyOf('jarvis'), isNull);
    expect(jsonEncode(disk('ai.json')), contains('کلید'));
    final http = await HttpServer.bind('127.0.0.1', 0);
    http.listen((r) => r.response.close());
    addTearDown(() => http.close(force: true));
    final provider = OpenAiProvider('کلید', base: Uri.parse('http://127.0.0.1:${http.port}'));
    await expectLater(provider.complete(const LlmRequest(model: 'm', system: 's', messages: [])),
        throwsA(isA<LlmException>().having((e) => e.free, 'free', isTrue)));
  });

  test('an old backup restored over a newer folder: hashes again, the shared key and caps stay, old keys unused', () async {
    await boot(keys: const CoachKeys(jarvis: 'env-key'));
    await addReza();
    await ok('PUT', '/ali/api/admin/ai', body: {'keys': {'jarvis': _key}});
    await server.stop();
    put('people.json', [{'name': 'reza', 'label': 'Reza', 'password': 'older-pass', 'status': 'active', 'at': ''}]);
    put('coach/settings.json', {'provider': 'anthropic', 'budgetUsd': 9, 'keys': {'jarvis': 'older-key'}});
    put('people/reza/coach/settings.json', {'provider': 'openai', 'budgetToman': 1e9, 'tomanPerMillion': 1, 'keys': {'openai': 'their-own'}});
    // A call of last month that never ended does not count now.
    put('people/reza/coach/usage.json', [{'at': '2026-01-31T23:59:59Z', 'op': 'week', 'toman': 9e9, 'est': true}]);
    await boot(keys: const CoachKeys(jarvis: 'env-key'));
    expect(File('${tmp.path}/people.json').readAsStringSync(), isNot(contains('older-pass')));
    expect((await call('GET', '/reza/api/info', auth: 'reza:older-pass')).$1, 200);
    await ok('POST', '/reza/api/coach/chat', body: {'text': 'x'}, auth: 'reza:older-pass');
    expect(usedKeys, [_key]);
    expect([server.ai.provider, server.ai.capOf('reza'), server.ai.capOf('ali')], ['jarvis', 1000000, isNull]);
    final use = await ok('GET', '/reza/api/coach/usage', auth: 'reza:older-pass');
    expect([use['calls'], use['blocked']], [1, null]);
  });

  group('passwords', () {
    test('are stored as slow salted hashes', () async {
      await boot(backup: 'backup-pass');
      await addReza();
      await call('POST', '/signup', body: 'label=Mina&password=secret12&password2=secret12');
      final text = File('${tmp.path}/people.json').readAsStringSync();
      expect(text, isNot(contains('secret12')));
      final hashes = [for (final m in jsonDecode(text) as List) (m as Map)['password'] as String];
      expect(hashes, everyElement(startsWith(r'scrypt$15$8$1$')));
      expect(hashes.toSet(), hasLength(2), reason: 'the same password has two salts');
      expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 200);
      expect((await call('GET', '/reza/api/info', auth: 'reza:secret13')).$1, 401);
      expect((await call('GET', '/reza/api/info', auth: 'reza:${hashes.first}')).$1, 401);
      expect((await call('GET', '/reza/api/info')).$1, 401);
      expect((await call('POST', '/reza/login', body: 'password=')).$1, 401);
    });

    test('of an older file are converted at the start, before the backup; everybody keeps theirs', () async {
      const farsi = 'رمزِ من ۱۲۳';
      put('people.json', [
        {'name': 'reza', 'label': 'Reza', 'password': 'secret12', 'status': 'active', 'at': ''},
        {'name': 'mina', 'label': 'مینا', 'password': farsi, 'status': 'active', 'at': ''},
        {'name': 'nobody', 'label': 'No', 'password': '', 'status': 'active', 'at': ''},
        {'odd': 'entry'},
      ]);
      await boot(backup: 'backup-pass');
      final text = File('${tmp.path}/people.json').readAsStringSync();
      expect(text, allOf(isNot(contains('secret12')), isNot(contains(farsi)), contains('"odd"')));
      expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 200);
      expect((await call('GET', '/mina/api/info', auth: 'mina:$farsi')).$1, 200);
      expect((await call('GET', '/mina/api/info', auth: 'mina:رمزِ من ۱۲۴')).$1, 401);
      expect((await call('GET', '/nobody/api/info', auth: 'nobody:')).$1, 401);
      expect((await call('GET', '/nobody/api/info')).$1, 401);

      final backup = (await server.backups.daily())!;
      final zip = ZipDecoder().decodeBytes(Backups.decrypt(await backup.readAsBytes(), 'backup-pass'));
      for (final f in zip.files) {
        expect(utf8.decode(f.content as List<int>, allowMalformed: true), isNot(contains('secret12')), reason: f.name);
      }

      await server.stop();
      await boot();
      expect(File('${tmp.path}/people.json').readAsStringSync(), text, reason: 'hashed once, not again');
      expect((await call('GET', '/mina/api/info', auth: 'mina:$farsi')).$1, 200);
    });

    test('written back by an older version are not hashed a second time', () async {
      final hash = await Passwords.hash('secret12');
      put('people.json', [{'name': 'reza', 'label': 'Reza', 'password': hash, 'status': 'active', 'at': ''}]);
      await boot();
      expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 200);
      expect(((disk('people.json') as List).single as Map)['password'], hash);
    });

    test('are converted in an install that is no longer shared, before its backup', () async {
      put('people.json', [{'name': 'reza', 'label': 'Reza', 'password': 'secret12', 'status': 'active', 'at': ''}]);
      await boot(people: null, backup: 'backup-pass');
      expect(File('${tmp.path}/people.json').readAsStringSync(), isNot(contains('secret12')));
      final zip = ZipDecoder().decodeBytes(Backups.decrypt(await (await server.backups.daily())!.readAsBytes(), 'backup-pass'));
      expect(zip.files.map((f) => f.name), contains('people.json'));
      for (final f in zip.files) {
        expect(utf8.decode(f.content as List<int>, allowMalformed: true), isNot(contains('secret12')), reason: f.name);
      }
      await server.stop();
      await boot();
      expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 200);
    });

    test('a hash with absurd parameters is refused, not computed', () async {
      await boot();
      final good = base64Url.encode(List.filled(32, 1));
      for (final hash in ['scrypt\$15\$0\$1\$$good\$$good', 'scrypt\$15\$8\$0\$$good\$$good', 'scrypt\$20\$64\$1\$$good\$$good', 'scrypt\$15\$8\$999999\$$good\$$good']) {
        expect(await Passwords.matches('x', hash).timeout(const Duration(seconds: 5)), isFalse, reason: hash);
      }
    });

    test('a flood of requests to join does not fill the queue that sign-ins wait in', () async {
      await boot();
      final store = PeopleStore('${tmp.path}/flood');
      Directory('${tmp.path}/flood').createSync();
      final done = <int>[];
      await Future.wait([
        for (var i = 0; i < 40; i++) store.ask('Person $i', 'secret12', ip: '$i', taken: {}).then((_) => done.add(i)),
      ]);
      expect(done.first, greaterThanOrEqualTo(5), reason: 'refused at once, before any hash was ready');
      expect(store.members.length, lessThan(20));
    });

    test('many wrong ones at once are not all tried', () async {
      await boot();
      await addReza();
      final codes = await Future.wait([for (var i = 0; i < 60; i++) call('GET', '/reza/api/info', auth: 'reza:wrong$i')]);
      expect(codes.map((c) => c.$1).toSet(), {401});
      expect(server.spaceOf('reza')!.locked, isTrue);
      expect((await call('GET', '/reza/api/info', auth: _reza)).$1, 401);
    });

    test('a damaged hash lets nobody in', () async {
      for (final hash in ['', 'x', r'scrypt$15$8$1$$', r'scrypt$40$8$1$AAAA$AAAA', r'scrypt$x$8$1$AAAA$AAAAAAAAAAAAAAAAAAAAAAAAAAAA']) {
        expect(await Passwords.matches('', hash), isFalse, reason: hash);
      }
      await boot();
    });

    test('an unreadable people.json is not written over', () async {
      File('${tmp.path}/people.json').writeAsStringSync('[{"name": "reza"');
      await boot();
      expect((await call('POST', '/signup', body: 'label=Mina&password=secret12&password2=secret12')).$2, contains('به مدیر بگویید'));
      expect(File('${tmp.path}/people.json').readAsStringSync(), '[{"name": "reza"');
    });

    test('the same name asked for twice at once is kept once', () async {
      await boot();
      await Future.wait([for (var i = 0; i < 4; i++) call('POST', '/signup', body: 'label=Mina&password=secret12&password2=secret12')]);
      expect(server.people.members.map((m) => m.name), ['mina']);
    });
  });
}
