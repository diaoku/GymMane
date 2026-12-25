import 'dart:convert';
import 'dart:io';

import 'package:gymmane_server/gymmane_server.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late GymManeServer server;
  late HttpClient client;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('people');
    server = GymManeServer(Config(
      port: 0,
      host: '127.0.0.1',
      dataDir: tmp.path,
      webDir: tmp.path,
      syncDir: null,
      password: null,
      keepDays: 3,
      people: Config.parsePeople('Ali:adminpass'),
    ));
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.stop();
    await tmp.delete(recursive: true);
  });

  Uri u(String p) => Uri.parse('http://127.0.0.1:${server.port}$p');

  Future<(int, String)> post(String path, String body, {String type = 'application/x-www-form-urlencoded', String? auth}) async {
    final req = await client.postUrl(u(path));
    req.followRedirects = false;
    req.headers.set('content-type', type);
    if (auth != null) req.headers.set('authorization', 'Basic ${base64.encode(utf8.encode(auth))}');
    req.write(body);
    final res = await req.close();
    return (res.statusCode, await res.transform(utf8.decoder).join());
  }

  Future<(int, String)> get(String path, {String? auth}) async {
    final req = await client.getUrl(u(path));
    req.followRedirects = false;
    if (auth != null) req.headers.set('authorization', 'Basic ${base64.encode(utf8.encode(auth))}');
    final res = await req.close();
    return (res.statusCode, await res.transform(utf8.decoder).join());
  }

  test('anyone can ask to join; only the admin lets them in; no limit on people', () async {
    final page = await get('/');
    expect(page.$2, contains('/signup'));
    final (_, done) = await post('/signup', 'label=${Uri.encodeQueryComponent('رضا')}&password=secret12&password2=secret12');
    expect(done, contains('ثبت شد'));
    final (_, dup) = await post('/signup', 'label=${Uri.encodeQueryComponent('رضا')}&password=secret12&password2=secret12');
    expect(dup, contains('قبلاً ثبت شده'));

    final (code, list) = await get('/ali/api/admin/people', auth: 'ali:adminpass');
    expect(code, 200);
    final pending = ((jsonDecode(list) as Map)['people'] as List).firstWhere((p) => p['label'] == 'رضا') as Map;
    expect(pending['status'], 'pending');
    final name = pending['name'] as String;
    expect(name, startsWith('u'));

    expect((await get('/$name/api/info', auth: '$name:secret12')).$1, isNot(200), reason: 'not approved yet');

    final (other, _) = await post('/$name/api/admin/people/approve', jsonEncode({'name': name}), type: 'application/json', auth: '$name:secret12');
    expect(other, isNot(200));

    // Not without the monthly cap and the AI switch: the person stays pending.
    for (final body in [
      {'name': name},
      {'name': name, 'ai': true},
      {'name': name, 'cap': 500000, 'currency': 'IRT'},
      {'name': name, 'cap': 0, 'currency': 'IRT', 'ai': true},
      {'name': name, 'cap': '500000', 'currency': 'IRT', 'ai': true},
      {'name': name, 'cap': 20, 'currency': 'USD', 'ai': true},
      {'name': name, 'cap': 500000, 'ai': true},
    ]) {
      for (final how in ['approve', 'enable']) {
        final (no, _) = await post('/ali/api/admin/people/$how', jsonEncode(body), type: 'application/json', auth: 'ali:adminpass');
        expect(no, 400, reason: '$how $body');
      }
    }
    expect(server.people.byName(name)!.status, 'pending');
    expect((await get('/$name/api/info', auth: '$name:secret12')).$1, isNot(200));

    final (ok, _) = await post('/ali/api/admin/people/approve',
        jsonEncode({'name': name, 'cap': 500000, 'currency': 'IRT', 'ai': true}), type: 'application/json', auth: 'ali:adminpass');
    expect(ok, 200);
    expect((await get('/$name/api/info', auth: '$name:secret12')).$1, 200);
    expect((await get('/')).$2, contains('رضا'));

    for (var i = 0; i < 12; i++) {
      final (_, r) = await post('/signup', 'label=Person$i&password=secret12&password2=secret12');
      expect(r, anyOf(contains('ثبت شد'), contains('درخواست‌های زیادی')));
    }

    await post('/ali/api/admin/people/disable', jsonEncode({'name': name}), type: 'application/json', auth: 'ali:adminpass');
    expect((await get('/$name/api/info', auth: '$name:secret12')).$1, isNot(200));

    await server.stop();
    server = GymManeServer(server.config);
    await server.start();
    expect(server.spaceOf(name), isNull, reason: 'disabled stays disabled after a restart');
  });
}
