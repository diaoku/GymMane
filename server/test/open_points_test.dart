import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:gymmane_server/gymmane_server.dart';
import 'package:gymmane_server/src/backup.dart';
import 'package:gymmane_server/src/challenges.dart';
import 'package:test/test.dart';

/// Lets something happen while a photo is being copied.
class _SlowMedia extends MediaFiles {
  _SlowMedia(super.dir);

  Future<void> Function()? meanwhile;

  @override
  Future<bool> write(String name, List<int> bytes) async {
    final job = meanwhile;
    meanwhile = null;
    await job?.call();
    return super.write(name, bytes);
  }
}

void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('points'));
  tearDown(() => tmp.delete(recursive: true));

  Config config({String host = '127.0.0.1', String? people, String? password, String? backup, String dir = 'data', String? sync}) => Config(
      port: 0,
      host: host,
      dataDir: '${tmp.path}/$dir',
      webDir: '${tmp.path}/web',
      syncDir: sync,
      password: password,
      keepDays: 3,
      people: Config.parsePeople(people),
      backupPassword: backup,
      coach: const CoachKeys(jarvis: 'k'));

  group('start', () {
    Future<void> refused(Config c, String how) async {
      final s = GymManeServer(c);
      await expectLater(s.start(), throwsA(isA<UnsafeStart>().having((e) => e.message, 'message', allOf(contains(how), contains('رمز')))));
      await s.stop();
    }

    test('is refused where others can reach an admin without a password', () async {
      for (final host in ['0.0.0.0', '::', '192.168.1.5', 'gym.example.com']) {
        await refused(config(host: host), 'GYMMANE_PASSWORD');
      }
      await refused(config(host: '0.0.0.0', people: 'Ali, Sara:sara1234', dir: 'b'), '"Ali:password"');
      // The admin is who was first at the first start, not who is written first now.
      await refused(config(host: '0.0.0.0', people: 'Sara:sara1234, Ali', dir: 'b'), '"Ali:password"');
    });

    test('works with a password, and on this computer without one', () async {
      for (final c in [
        config(host: '0.0.0.0', password: 'secret12', dir: '1'),
        config(host: '0.0.0.0', people: 'Ali:adminpass, Sara', dir: '2'),
        config(host: '0.0.0.0', people: 'Ali', password: 'secret12', dir: '3'),
        config(host: '127.0.0.1', dir: '4'),
        config(host: 'localhost', people: 'Ali', dir: '5'),
      ]) {
        final s = GymManeServer(c);
        await s.start();
        await s.stop();
      }
    });

    test('the program itself says why and ends', () async {
      final r = await Process.run(Platform.resolvedExecutable, ['bin/server.dart'],
          environment: {'GYMMANE_DATA': '${tmp.path}/data', 'GYMMANE_WEB': '${tmp.path}/web', 'GYMMANE_PORT': '0', 'GYMMANE_PASSWORD': '', 'GYMMANE_PEOPLE': '', 'GYMMANE_HOST': ''},
          stderrEncoding: utf8);
      expect(r.exitCode, 1);
      expect(r.stderr, allOf(contains('has no password'), contains('رمز ندارد')));
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('names', () {
    late GymManeServer server;
    late HttpClient client;

    Future<void> boot([String people = 'Ali:adminpass']) async {
      server = GymManeServer(config(people: people), providerFor: (_, _) => FakeProvider((_) => '{}'));
      await server.start();
    }

    setUp(() => client = HttpClient());
    tearDown(() async {
      client.close(force: true);
      await server.stop();
    });

    Future<(int, String)> post(String path, Object body) async {
      final req = await client.postUrl(Uri.parse('http://127.0.0.1:${server.port}$path'));
      req.headers.set('authorization', 'Basic ${base64.encode(utf8.encode('ali:adminpass'))}');
      req.write(body is String ? body : jsonEncode(body));
      final res = await req.close();
      return (res.statusCode, await utf8.decoder.bind(res).join());
    }

    Future<String> signup(String label) async {
      final (_, page) = await post('/signup', 'label=$label&password=secret12&password2=secret12');
      expect(page, contains('ثبت شد'), reason: label);
      return server.people.members.firstWhere((m) => m.label == label).name;
    }

    Future<void> approve(String name) async {
      final (status, text) = await post('/ali/api/admin/people/approve', {'name': name, 'cap': 1000, 'currency': 'IRT', 'ai': true});
      expect(status, 200, reason: text);
    }

    test('a new member never gets the folder, cap or challenge of a removed person', () async {
      File('${tmp.path}/data/people/reza/state.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('{"mine":"old"}');
      File('${tmp.path}/data/ai.json').writeAsStringSync(jsonEncode({'people': {'mina': {'cap': 9, 'currency': 'IRT'}}}));
      File('${tmp.path}/data/challenges.json').writeAsStringSync(jsonEncode([
        {'id': 'c', 'kind': 'workouts', 'by': 'omid', 'members': ['omid', 'ali'], 'days': 10, 'start': '2026-12-20'},
      ]));
      await boot();
      for (final (label, name) in [('Reza', 'reza2'), ('Mina', 'mina2'), ('Omid', 'omid2'), ('Sam', 'sam')]) {
        expect(await signup(label), name);
      }
      await approve('reza2');
      expect(server.spaceOf('reza2')!.store.current.text, isNull);
      expect(server.spaceOf('reza'), isNull);
      expect(File('${tmp.path}/data/people/reza/state.json').readAsStringSync(), '{"mine":"old"}');
    });

    test('also when the request is older than the check, and never the folder of the admin', () async {
      await boot();
      expect(await signup('Reza'), 'reza');
      Directory('${tmp.path}/data/people/reza').createSync(recursive: true);
      await approve('reza');
      expect([server.spaceOf('reza'), server.spaceOf('reza2')?.person?.label], [isNull, 'Reza']);
      expect(server.ai.capOf('reza2'), 1000);
      await server.stop();
      // The admin was taken off the list; the name still means the main folder and the admin's rights.
      await boot('Sara:adminpass');
      expect(await signup('Ali'), 'ali2');
    });

    test('a blocked member keeps the own folder when let in again', () async {
      await boot();
      await approve(await signup('Reza'));
      await server.spaceOf('reza')!.store.write('{"mine":1}');
      await post('/ali/api/admin/people/disable', {'name': 'reza'});
      await approve('reza');
      expect(server.spaceOf('reza')!.store.current.text, '{"mine":1}');
    });
  });

  test('a restored backup does not lower the use of this month', () async {
    final c = config(people: 'Ali:adminpass, Sara:sara1234', backup: 'long-secret');
    File('${tmp.path}/data/ai.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({'people': {'sara': {'cap': 1000000, 'currency': 'IRT'}}}));
    Future<GymManeServer> boot() async {
      final s = GymManeServer(c, providerFor: (_, _) => FakeProvider((_) => '{"items":[]}'));
      await s.start();
      return s;
    }

    var s = await boot();
    Coach sara() => s.spaceOf('sara')!.coach;
    await sara().mealText('ماست');
    await s.backups.daily(); // the one from the start is finished
    for (final old in Directory('${tmp.path}/data/backups').existsSync() ? Directory('${tmp.path}/data/backups').listSync() : const <FileSystemEntity>[]) {
      old.deleteSync();
    }
    final backup = (await Backups('${tmp.path}/data', 'long-secret').daily())!;
    final zip = ZipDecoder().decodeBytes(Backups.decrypt(backup.readAsBytesSync(), 'long-secret'));
    expect(zip.files.map((f) => f.name), isNot(contains(AiAccess.useFileName)));
    expect(zip.files.map((f) => f.name), contains('people/sara/coach/usage.json'));

    await sara().mealText('نان');
    await sara().mealText('برنج');
    final spent = (await sara().usage())['toman'] as double;
    await s.stop();
    for (final f in zip.files) {
      if (!f.isFile) continue;
      File('${tmp.path}/data/${f.name}')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(f.readBytes()!);
    }
    s = await boot();
    final use = await sara().usage();
    expect(use['toman'], closeTo(spent, 0.0001));
    expect(use['calls'], 1, reason: 'the calls themselves are gone, their price is not');
    // Not again at the next start, and not when nothing was restored.
    await s.stop();
    s = await boot();
    expect((await sara().usage())['toman'], closeTo(spent, 0.0001));
    expect(await sara().store.readList('usage'), hasLength(2));
    // A list that is lost is no new month of money either.
    await s.stop();
    File('${tmp.path}/data/people/sara/coach/usage.json').writeAsStringSync('[{"at"');
    s = await boot();
    await Coach.saveCap(s.ai, 'sara', sara().store, cap: 1000000);
    expect((await sara().usage())['toman'], closeTo(spent, 0.0001));
    await s.stop();
  });

  group('phone copy', () {
    late StateStore store;
    late _SlowMedia media;
    late PhoneSync sync;

    setUp(() async {
      store = StateStore('${tmp.path}/data');
      await store.open();
      media = _SlowMedia('${tmp.path}/data/media');
      await media.open();
      sync = PhoneSync(syncDir: '${tmp.path}/sync', dataDir: '${tmp.path}/data', store: store, media: media);
    });

    Uint8List zip(Map<String, Object?> state) => ZipEncoder().encodeBytes(Archive()
      ..addFile(ArchiveFile.string('gymmane.json', jsonEncode({'media': {'sq': 'm/a.jpg'}, ...state})))
      ..addFile(ArchiveFile.noCompress('m/a.jpg', 3, [1, 2, 3])));

    Map<String, dynamic> now() => jsonDecode(store.current.text!) as Map<String, dynamic>;

    test('a save that lands while it is merged is kept, with what the phone brings', () async {
      await store.write(jsonEncode({'theme': 'dark', 'units': 'kg', 'notes': [{'id': 'a', 't': '1'}]}));
      media.meanwhile = () => store.write(jsonEncode({
            'theme': 'light', 'units': 'kg', 'notes': [{'id': 'a', 't': '1'}, {'id': 'web', 't': 'new'}],
          }));
      expect(await sync.mergeZip(zip({'theme': 'blue', 'units': 'lb', 'notes': [{'id': 'phone', 't': 'x'}]}), incomingNewer: true), isTrue);
      final s = now();
      expect([for (final n in s['notes'] as List) (n as Map)['id']], containsAll(['a', 'web', 'phone']));
      expect(s['theme'], 'light', reason: 'saved later than the copy of the phone');
      expect(s['units'], 'lb', reason: 'nobody touched it here');
      expect((s['media'] as Map)['sq'], startsWith('ex-sq-'));
    });

    test('the first save of all and an own photo of the same exercise are kept too', () async {
      media.meanwhile = () => store.write(jsonEncode({'theme': 'light', 'media': {'sq': 'own.jpg'}}));
      expect(await sync.mergeZip(zip({'theme': 'blue', 'units': 'lb'}), incomingNewer: true), isTrue);
      expect(now(), {'theme': 'light', 'units': 'lb', 'media': {'sq': 'own.jpg'}});
    });
  });

  group('challenges file', () {
    test('twenty changes at once are all kept', () async {
      final c = Challenges(tmp.path);
      await c.open();
      await Future.wait([for (var i = 0; i < 20; i++) c.create({'title': 't$i'}, 'p$i')]);
      final id = '${c.list.first['id']}';
      await Future.wait([for (var i = 0; i < 20; i++) c.join(id, 'm$i')]);
      final again = Challenges(tmp.path);
      await again.open();
      expect({for (final x in again.list) x['title']}, hasLength(20));
      expect(again.list.first['members'], hasLength(21));
      expect(File('${tmp.path}/challenges.json.tmp').existsSync(), isFalse);
    });

    test('one that cannot be read is put aside before the next save', () async {
      File('${tmp.path}/challenges.json').writeAsStringSync('[{"id": "x"');
      final c = Challenges(tmp.path);
      await c.open();
      await c.create({'title': 't', 'days': 'x', 'target': 'x'}, 'ali');
      final kept = tmp.listSync().whereType<File>().where((f) => f.path.contains('.broken-')).single;
      expect(kept.readAsStringSync(), '[{"id": "x"');
    });

    test('what cannot be saved is not shown, and the next change works', () async {
      final c = Challenges(tmp.path);
      await c.open();
      final blocker = Directory('${tmp.path}/challenges.json')..createSync();
      File('${blocker.path}/x').writeAsStringSync('x');
      await expectLater(c.create({'title': 'a'}, 'ali'), throwsA(isA<FileSystemException>()));
      expect(c.list, isEmpty);
      blocker.deleteSync(recursive: true);
      await c.create({'title': 'b'}, 'ali');
      expect(c.list.single['title'], 'b');
    });
  });

  test('a price is reserved for every sign and digit', () {
    int estimate(String text) => LlmRequest(model: 'm', system: '', messages: [LlmMessage('user', text)]).inputEstimate;
    expect(estimate('8{}[]:,"1' * 1000), greaterThanOrEqualTo(9000));
    expect(estimate('word ' * 1000), lessThan(2000));
  });
}
