import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gymmane/services/server/phone_store.dart';
import 'package:gymmane/services/server/phone_stores.dart';
import 'package:gymmane/services/server/state_merge.dart';
import 'package:gymmane/services/server/sync_engine.dart';
import 'package:gymmane/services/server/transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A phone's storage that survives a "closed page".
class MemoryStore implements PhoneStore {
  final Map<String, String> texts = {};
  final Map<String, Uint8List> files = {};
  int writes = 0;
  bool blocked = false;

  /// Never answers, as browsers sometimes do.
  bool stuck = false;
  String? broken;

  Future<void> _wait() => stuck ? Completer<void>().future : Future.value();

  @override
  Future<Map<String, String>> readAll() async => stuck ? await Completer<Never>().future : blocked ? throw StateError('blocked') : {...texts};

  @override
  Future<void> write(Map<String, String> put, [Set<String> drop = const {}]) async {
    writes++;
    if (blocked) throw StateError('QuotaExceededError');
    if (stuck) await _wait();
    texts.addAll(put);
    drop.forEach(texts.remove);
  }

  @override
  Future<List<String>> mediaNames() async {
    if (stuck) await _wait();
    return files.keys.toList();
  }

  @override
  Future<Uint8List?> readMedia(String name) async => name == broken ? throw StateError('damaged') : files[name];

  @override
  Future<void> putMedia(String name, Uint8List bytes) async => blocked ? throw StateError('full') : files[name] = bytes;

  @override
  Future<void> dropMedia(String name) async => files.remove(name);

  @override
  Future<void> clear() async {
    texts.clear();
    files.clear();
  }
}

/// The parts of the server the app talks to.
class FakeServer {
  String? text;
  int rev = 0;
  bool down = false;
  bool signedOut = false;

  /// The state arrives, its answer does not.
  bool loseAnswers = false;
  int? status;
  Future<void>? hold;
  final Map<String, Uint8List> files = {};
  final List<String> log = [];

  Map<String, dynamic> get state => jsonDecode(text!) as Map<String, dynamic>;

  void put(Map<String, dynamic> s) {
    text = jsonEncode(s);
    rev++;
  }

  void change(void Function(Map<String, dynamic>) f) {
    final s = state;
    f(s);
    put(s);
  }

  Reply _json(int status, Object body, [Map<String, String> headers = const {}]) => Reply(
      status, utf8.encode(jsonEncode(body)), {'content-type': 'application/json', 'x-gymmane-rev': '$rev', ...headers});

  Future<Reply> send(String method, String path,
      {Uint8List? body, Map<String, String> headers = const {}, Duration? timeout}) async {
    log.add('$method $path');
    await Future<void>.delayed(Duration.zero);
    if (down) return const Reply.failed();
    if (signedOut) return _json(401, {});
    if (path == 'api/rev') return _json(200, {'rev': rev});
    if (path == 'api/state' && method == 'GET') {
      if (text == null) return Reply(204, null, {'x-gymmane-rev': '$rev'});
      final answer = Reply(200, utf8.encode(text!), {'content-type': 'application/json', 'x-gymmane-rev': '$rev'});
      await hold;
      return answer;
    }
    if (path == 'api/state') {
      if (status != null) return Reply(status!, null, const {});
      final sent = utf8.decode(body!);
      if (sent != text) {
        if (rev != 0 && headers['x-gymmane-base-rev'] != '$rev') return _json(409, {'rev': rev});
        text = sent;
        rev++;
      }
      return loseAnswers ? const Reply.failed() : _json(200, {'rev': rev});
    }
    final name = Uri.decodeComponent(path.split('/').last);
    if (status != null) return Reply(status!, null, const {});
    if (method == 'PUT') files[name] = body!;
    if (method == 'DELETE') files.remove(name);
    return _json(200, {});
  }
}

/// One open page with an app that knows only [known] keys and takes a newer state unless a workout is open.
class Phone {
  Phone(this.server, this.disk, {this.legacy});

  final FakeServer server;
  final MemoryStore disk;
  final String? legacy;
  static var _n = 0;

  late final engine = SyncEngine(
    disk: disk,
    send: server.send,
    fromServer: true,
    goSignIn: () => signIns++,
    fileUrl: (name, _) => 'blob:$name',
    backoff: const Duration(milliseconds: 20),
    tab: 'tab${_n++}',
  );
  int signIns = 0;
  bool legacySent = false;
  int taken = 0;
  Map<String, dynamic> app = {};

  /// Changed in the app, still waiting for its own short save delay.
  bool late = false;

  /// A field inside the notes that this app version does not know.
  String? strip;
  static const known = {'units', 'rest', 'notes', 'onboarded', 'live', 'log'};

  void _load(String? text) {
    final all = text == null ? <String, dynamic>{} : jsonDecode(text) as Map<String, dynamic>;
    final live = app['live'];
    app = {
      'units': 'kg',
      'rest': 90,
      'notes': <Object?>[],
      for (final e in all.entries)
        if (known.contains(e.key) && e.key != 'live') e.key: e.value,
      'live': ?(taken == 0 ? all['live'] : live),
    };
    app = jsonDecode(jsonEncode(app)) as Map<String, dynamic>;
    for (final n in app['notes'] as List) {
      if (strip != null) (n as Map).remove(strip);
    }
    engine.adopted(jsonEncode(app), app);
  }

  Future<void> open() async {
    engine.onLegacySent = () => legacySent = true;
    await engine.open(legacy: legacy);
    await engine.connect();
    _load(engine.takeStart());
    engine.onFlush = () {
      if (late) save();
    };
    engine.onRemote = (text, {required conflict, required fromPhone}) {
      if (app['live'] != null) return false;
      taken++;
      _load(text);
      return true;
    };
    engine.deliver();
    await settle();
  }

  void save() {
    late = false;
    engine.save(jsonEncode(app), app.keys);
  }

  Future<void> change(void Function(Map<String, dynamic>) f) async {
    app = jsonDecode(jsonEncode(app)) as Map<String, dynamic>;
    f(app);
    save();
    await settle();
  }

  Future<void> note(String id) => change((a) => (a['notes'] as List).add({'id': id}));

  /// The page is gone without a goodbye.
  void kill() {
    if (_open) engine.dispose();
    _open = false;
  }

  bool _open = true;

  Map<String, dynamic> get kept => jsonDecode(engine.current!) as Map<String, dynamic>;
}

Future<void> settle([int ms = 40]) => Future<void>.delayed(Duration(milliseconds: ms));

List<Object?> ids(Object? list) => [for (final x in list as List) (x as Map)['id']];

void main() {
  late FakeServer server;
  late MemoryStore disk;

  setUp(() {
    server = FakeServer()
      ..put({
        'units': 'kg',
        'rest': 90,
        'notes': [
          {'id': 'n1'},
        ],
      });
    disk = MemoryStore();
  });

  Future<Phone> phone([MemoryStore? store]) async {
    final p = Phone(server, store ?? disk);
    addTearDown(p.kill);
    await p.open();
    return p;
  }

  test('a change goes to the phone and to the server', () async {
    final p = await phone();
    await p.note('n2');
    expect(ids(server.state['notes']), ['n1', 'n2']);
    expect(disk.texts.values.any((t) => t.contains('"n2"')), isTrue);
    expect([p.engine.unsent, p.engine.unsentChanges, p.engine.offline], [false, 0, false]);
    expect(p.engine.savedAt, isNotNull);
  });

  test('opening the app without changing anything sends nothing', () async {
    final p = await phone();
    p.save();
    await settle();
    expect(server.rev, 1);
    expect(p.engine.unsent, isFalse);
  });

  test('sets logged without internet survive a closed page and are sent after opening again', () async {
    final p = await phone();
    server.down = true;
    await p.note('n2');
    await p.note('n3');
    expect(p.engine.offline, isTrue);
    expect(p.engine.unsentChanges, 2);
    p.kill();

    final again = await phone();
    expect(again.engine.available, isTrue, reason: 'server mode without the server');
    expect(again.engine.offline, isTrue);
    expect(again.engine.unsentChanges, 2);
    expect(ids(again.app['notes']), ['n1', 'n2', 'n3']);
    await again.note('n4');
    expect(ids(server.state['notes']), ['n1']);

    server.down = false;
    await again.engine.check();
    await settle();
    expect(ids(server.state['notes']), ['n1', 'n2', 'n3', 'n4']);
    expect([again.engine.offline, again.engine.unsent, again.engine.unsentChanges], [false, false, 0]);
  });

  test('the change is on the phone before the server is asked', () async {
    final p = await phone();
    final seen = <bool>[];
    server.log.clear();
    p.engine.addListener(() => seen.add(p.engine.unsent));
    unawaited(p.note('n2'));
    expect(disk.texts.values.any((t) => t.contains('"n2"')), isTrue);
    expect(server.log, isEmpty);
    await settle();
    expect(seen.first, isTrue);
    expect(seen.last, isFalse);
  });

  test('a burst of changes costs few writes and keeps the last one', () async {
    server.down = true;
    final p = await phone();
    disk.writes = 0;
    for (var i = 0; i < 50; i++) {
      p.app['rest'] = 100 + i;
      p.save();
    }
    await settle();
    expect(disk.writes, lessThanOrEqualTo(3));
    p.kill();
    final again = await phone();
    expect(again.app['rest'], 149);
  });

  test('the server is newer at start and the phone has unsent changes', () async {
    final p = await phone();
    server.down = true;
    await p.note('n2');
    p.kill();
    server.down = false;
    server.change((s) {
      (s['notes'] as List).add({'id': 'n3'});
      s['units'] = 'lb';
    });
    final again = await phone();
    expect(ids(again.app['notes']), unorderedEquals(['n1', 'n2', 'n3']));
    expect(again.app['units'], 'lb');
    expect(server.state, again.kept);
  });

  test('a conflict keeps both sides, and a deletion', () async {
    final a = await phone(), b = await phone(MemoryStore());
    await a.change((s) => (s['notes'] as List).removeWhere((n) => n['id'] == 'n1'));
    await b.note('n2');
    expect(ids(server.state['notes']), ['n2']);
    await a.engine.check();
    expect(ids(a.app['notes']), ['n2']);
    expect(ids(b.app['notes']), ['n2']);
  });

  test('a change made while the server state is on its way is not lost', () async {
    final p = await phone();
    server.change((s) => (s['notes'] as List).add({'id': 'n2'}));
    final hold = Completer<void>();
    server.hold = hold.future;
    final check = p.engine.check();
    await settle();
    (p.app['notes'] as List).add({'id': 'n3'});
    p.late = true;
    hold.complete();
    await check;
    await settle();
    expect(ids(p.app['notes']), unorderedEquals(['n1', 'n2', 'n3']));
    expect(ids(server.state['notes']), unorderedEquals(['n1', 'n2', 'n3']));
  });

  group('open workout', () {
    test('goes on during a conflict, and the other changes come after it', () async {
      final p = await phone();
      await p.change((s) => s['live'] = {'ex': [], 'n': 1});
      server.change((s) {
        (s['notes'] as List).add({'id': 'n2'});
        s['units'] = 'lb';
      });
      await p.change((s) => s['live'] = {'ex': [], 'n': 2});
      expect(p.taken, 0);
      expect(server.state['live'], {'ex': [], 'n': 2});
      expect(ids(server.state['notes']), ['n1', 'n2'], reason: 'the change from the other device is not pushed away');

      await p.change((s) => s['live'] = {'ex': [], 'n': 3});
      await p.change((s) {
        s.remove('live');
        (s['notes'] as List).add({'id': 'n3'});
      });
      expect(server.state.containsKey('live'), isFalse);
      expect(ids(server.state['notes']), unorderedEquals(['n1', 'n2', 'n3']));
      await p.engine.check();
      expect(p.taken, 1);
      expect(p.app['units'], 'lb');
      expect(ids(p.app['notes']), unorderedEquals(['n1', 'n2', 'n3']));
    });

    test('survives a reload in the middle of a conflict', () async {
      final p = await phone();
      await p.change((s) => s['live'] = {'ex': [], 'n': 1});
      server.change((s) => s.remove('live'));
      await p.engine.check();
      server.down = true;
      p.kill();
      final again = await phone();
      expect(again.app['live'], {'ex': [], 'n': 1});
    });

    test('on two devices does not make them answer each other for ever', () async {
      final a = await phone();
      await a.change((s) => s['live'] = {'ex': [], 'n': 1});
      final b = await phone(MemoryStore());
      expect(b.app['live'], {'ex': [], 'n': 1}, reason: 'opened on the second device too');
      await a.change((s) => s['live'] = {'ex': [], 'n': 2});
      for (var i = 0; i < 3; i++) {
        await b.engine.check();
        await settle();
        await a.engine.check();
        await settle();
      }
      final rev = server.rev;
      for (var i = 0; i < 3; i++) {
        await b.engine.check();
        await a.engine.check();
        await settle();
      }
      expect(server.rev, rev);
      expect(server.state['live'], {'ex': [], 'n': 2});
      expect(a.app['live'], {'ex': [], 'n': 2});
    });

    test('of another device is only copied, never taken for this phone\'s own', () async {
      final b = await phone(MemoryStore());
      final a = await phone();
      await a.change((s) => s['live'] = {'ex': [], 'n': 1});
      await b.engine.check();
      expect(b.app.containsKey('live'), isFalse);
      await a.change((s) => s['live'] = {'ex': [], 'n': 2});
      await b.engine.check();
      await settle();
      expect(server.state['live'], {'ex': [], 'n': 2});
      await a.change((s) => s.remove('live'));
      await b.engine.check();
      await b.note('n2');
      expect(server.state.containsKey('live'), isFalse);
    });
  });

  test('an answer that got lost does not bring back what was deleted meanwhile', () async {
    final p = await phone();
    server.loseAnswers = true;
    await p.note('n2');
    expect(ids(server.state['notes']), ['n1', 'n2']);
    p.kill();
    server.loseAnswers = false;
    server.down = true;
    final again = await phone();
    await again.change((s) => (s['notes'] as List).removeWhere((n) => n['id'] == 'n2'));
    server.down = false;
    await again.engine.check();
    await settle();
    expect(ids(server.state['notes']), ['n1']);
    expect(ids(again.app['notes']), ['n1']);
  });

  test('a server put back to an older copy deletes nothing on the phone', () async {
    final old = server.text;
    final p = await phone();
    await p.note('n2');
    await p.note('n3');
    server
      ..text = old
      ..rev = 1;
    await p.engine.check();
    await settle();
    expect(ids(p.app['notes']), ['n1', 'n2', 'n3']);
    expect(ids(server.state['notes']), ['n1', 'n2', 'n3']);
  });

  test('an emptied server gets everything from the phone', () async {
    final p = await phone();
    server
      ..text = null
      ..rev = 0;
    await p.engine.check();
    await settle();
    expect(ids(server.state['notes']), ['n1']);
  });

  test('keys this app does not know stay as they are', () async {
    server.change((s) => s['future'] = {'a': [1, '"}']});
    final p = await phone();
    await p.note('n2');
    expect(server.state['future'], {'a': [1, '"}']});
    server.change((s) => s['future'] = 2);
    await p.engine.check();
    await p.note('n3');
    expect(server.state['future'], 2);
    expect(ids(server.state['notes']), ['n1', 'n2', 'n3']);
    await p.change((s) => s.remove('rest'));
    expect(server.state.containsKey('rest'), isFalse, reason: 'a known key can be removed');
  });

  group('two pages of the same person', () {
    test('that both closed offline are both sent', () async {
      final a = await phone(), b = await phone();
      server.down = true;
      await a.note('a');
      await b.note('b');
      await a.note('a2');
      a.kill();
      b.kill();
      server.down = false;
      final c = await phone();
      expect(ids(c.app['notes']), unorderedEquals(['n1', 'a', 'a2', 'b']));
      expect(ids(server.state['notes']), unorderedEquals(['n1', 'a', 'a2', 'b']));
      await c.note('c');
      expect(disk.texts.keys.where((k) => k.startsWith('copy:')), hasLength(1));
    });
  });

  group('sign-in', () {
    test('is asked for after the unsent change is on the phone', () async {
      final p = await phone();
      server.signedOut = true;
      await p.note('n2');
      expect(p.signIns, 1);
      expect(p.engine.needsSignIn, isTrue);
      expect(p.engine.unsent, isTrue);
      p.kill();
      server.signedOut = false;
      await phone();
      expect(ids(server.state['notes']), ['n1', 'n2']);
    });

    test('at start too, and never leaves the page when the phone keeps nothing', () async {
      server.signedOut = true;
      final p = await phone();
      expect(p.signIns, 1);
      expect(p.engine.available, isTrue);

      server.signedOut = false;
      final q = await phone(MemoryStore());
      q.disk.blocked = true;
      server.signedOut = true;
      await q.note('n2');
      expect(q.signIns, 0);
      server.signedOut = false;
      await q.engine.check();
      await settle();
      expect(ids(server.state['notes']), ['n1', 'n2'], reason: 'goes on after a sign-in in another page');
    });

    test('signing out clears the phone only when everything was sent', () async {
      final p = await phone();
      server.down = true;
      await p.note('n2');
      await p.engine.finish();
      expect(disk.texts, isNotEmpty);
      server.down = false;
      await p.engine.check();
      await settle();
      await p.engine.finish();
      expect(disk.texts, isEmpty);
      p.save();
      p.engine.leaving();
      await settle();
      expect(disk.texts, isEmpty);
    });
  });

  test('blocked or full storage: the change stays in memory and still reaches the server', () async {
    disk.blocked = true;
    server.down = true;
    final p = await phone();
    await p.note('n2');
    expect(p.engine.phoneSaveFailed, isTrue);
    expect(ids(p.kept['notes']), ['n2']);
    server.down = false;
    await p.engine.check();
    await settle();
    expect(ids(server.state['notes']), unorderedEquals(['n1', 'n2']));
    disk.blocked = false;
    await settle(150);
    expect(p.engine.phoneSaveFailed, isFalse);
    expect(disk.texts, isNotEmpty);
  });

  test('a state the server will not take is not sent over and over', () async {
    final p = await phone();
    server.status = 413;
    await p.note('n2');
    server.log.clear();
    await settle(100);
    expect(server.log, isEmpty);
    expect([p.engine.refused, p.engine.unsent], [true, true]);
    server.status = null;
    await p.note('n3');
    expect(ids(server.state['notes']), ['n1', 'n2', 'n3']);
  });

  group('first start', () {
    test('on a new phone without internet does not replace the settings of the server', () async {
      server.change((s) => s
        ..['units'] = 'lb'
        ..['rest'] = 60);
      server.down = true;
      final p = await phone();
      await p.change((s) {
        s['rest'] = 45;
        (s['notes'] as List).add({'id': 'n2'});
      });
      p.kill();
      server.down = false;
      final again = await phone();
      expect([server.state['units'], server.state['rest']], ['lb', 45]);
      expect(ids(again.app['notes']), unorderedEquals(['n1', 'n2']));
    });

    test('takes over what older versions saved, without letting old settings win', () async {
      final p = Phone(server, disk, legacy: '{"units":"lb","notes":[{"id":"old"}]}');
      addTearDown(p.kill);
      await p.open();
      expect(server.state['units'], 'kg');
      expect(ids(server.state['notes']), unorderedEquals(['n1', 'old']));
    });

    test('says when the old state is on the server, so that deleted records do not come back with it', () async {
      server.down = true;
      const old = '{"notes":[{"id":"old"}]}';
      final p = Phone(server, disk, legacy: old);
      addTearDown(p.kill);
      await p.open();
      expect(p.legacySent, isFalse);
      p.kill();
      server.down = false;
      final again = Phone(server, disk, legacy: old);
      addTearDown(again.kill);
      await again.open();
      expect(again.legacySent, isTrue, reason: 'also when an earlier page took it over');
      await again.change((s) => (s['notes'] as List).removeWhere((n) => n['id'] == 'old'));
      await again.engine.finish();
      again.kill();
      final next = await phone();
      expect(ids(next.app['notes']), ['n1']);
    });

    test('a page without a server stays without one and stops asking', () async {
      final engine = SyncEngine(
          disk: disk, send: (m, p, {body, headers = const {}, timeout}) async => Reply(404, Uint8List(0), const {}));
      addTearDown(engine.dispose);
      await engine.open();
      await engine.connect();
      expect(engine.available, isFalse);
      engine.save('{"a":1}', ['a']);
      await settle();
      expect(disk.texts.values.any((t) => t.contains('{"a":1}')), isTrue);
    });

    test('a page whose server was met before starts in server mode even when a login wall answers', () async {
      final p = await phone();
      p.kill();
      final engine = SyncEngine(
          disk: disk,
          send: (m, p, {body, headers = const {}, timeout}) async =>
              Reply(200, utf8.encode('<html>'), const {'content-type': 'text/html'}));
      addTearDown(engine.dispose);
      await engine.open();
      await engine.connect();
      expect([engine.available, engine.offline], [true, true]);
      expect(ids((jsonDecode(engine.takeStart()!) as Map)['notes']), ['n1']);
      engine.save('{"notes":[]}', ['notes']);
      await engine.check();
      expect(engine.unsent, isTrue, reason: 'a page in place of an answer is no answer');
    });

    test('a slow server does not keep the app waiting when the phone has a copy', () async {
      final p = await phone();
      p.kill();
      server.change((s) => s['units'] = 'lb');
      final hold = Completer<void>();
      server.hold = hold.future;
      final again = Phone(server, disk);
      addTearDown(again.kill);
      final watch = Stopwatch()..start();
      await again.open();
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
      expect(again.app['units'], 'kg');
      hold.complete();
      await settle();
      expect(again.app['units'], 'lb');
    });
  });

  group('photos', () {
    final bytes = Uint8List.fromList(List.generate(1000, (i) => i % 251));

    test('taken offline are kept as they are and sent later, also after a reload', () async {
      final p = await phone();
      server.down = true;
      await p.engine.check();
      expect(await p.engine.putFile('a.jpg', bytes), isTrue);
      expect(p.engine.localUrl('a.jpg'), 'blob:a.jpg');
      expect(p.engine.unsentFiles, 1);
      p.kill();
      final again = await phone();
      expect(again.engine.localUrl('a.jpg'), 'blob:a.jpg');
      expect(await again.engine.localFile('a.jpg'), bytes);
      server.down = false;
      await again.engine.check();
      await settle();
      expect(server.files['a.jpg'], bytes);
      expect(again.engine.unsentFiles, 0);
      expect(again.engine.localUrl('a.jpg'), isNull);
      expect(disk.files, isEmpty);
    });

    test('the server refuses are reported, not kept', () async {
      final p = await phone();
      server.status = 413;
      expect(await p.engine.putFile('a.jpg', bytes), isFalse);
      expect(disk.files, isEmpty);
    });

    test('go straight to the server when the phone has no room', () async {
      final p = await phone();
      disk.blocked = true;
      expect(await p.engine.putFile('a.jpg', bytes), isTrue);
      expect(server.files.keys, ['a.jpg']);
      server.down = true;
      expect(await p.engine.putFile('b.jpg', bytes), isFalse);
    });

    test('deleted offline are deleted later, unless something still shows them', () async {
      final p = await phone();
      await p.engine.putFile('a.jpg', bytes);
      await p.engine.putFile('b.jpg', bytes);
      server.down = true;
      await p.engine.check();
      await p.engine.deleteFile('a.jpg');
      await p.engine.deleteFile('b.jpg');
      await p.change((s) => (s['notes'] as List).add({'id': 'n2', 'm': 'b.jpg'}));
      p.kill();
      server.down = false;
      final again = await phone();
      await settle();
      expect(server.files.keys, ['b.jpg']);
      again.kill();
    });
  });

  test('leaving the page hands over what the app still held back', () async {
    final p = await phone();
    server.down = true;
    (p.app['notes'] as List).add({'id': 'n2'});
    p.late = true;
    p.engine.leaving();
    p.kill();
    expect(disk.texts.values.any((t) => t.contains('"n2"')), isTrue);
  });

  test('a crash between the answer and the next write costs nothing', () async {
    final p = await phone();
    await p.note('n2');
    // As if the write after the answer never happened.
    final before = {...disk.texts};
    await p.note('n3');
    p.kill();
    disk.texts
      ..clear()
      ..addAll(before);
    final again = await phone();
    expect(ids(again.app['notes']), ['n1', 'n2', 'n3']);
    expect(sameJson(server.state, again.kept), isTrue);
  });

  group('found in review:', () {
    String keyOf(MemoryStore d, String kind) => d.texts.keys.firstWhere((k) => k.startsWith('$kind:'));

    test('a damaged copy on the phone never empties the server', () async {
      final p = await phone();
      await p.note('n2');
      p.kill();
      disk.texts[keyOf(disk, 'copy')] = '{"at":5,"rev":2,"n":0}\n{"notes":[{"id":"n1"},{"i}';
      final again = await phone();
      expect(ids(again.app['notes']), ['n1', 'n2']);
      await again.note('n3');
      expect(ids(server.state['notes']), ['n1', 'n2', 'n3']);
    });

    test('a page opened offline does not delete what another page writes after that', () async {
      final a = await phone();
      server.down = true;
      final b = await phone();
      await a.note('a');
      await b.note('b');
      a.kill();
      b.kill();
      server.down = false;
      final c = await phone();
      expect(ids(c.app['notes']), unorderedEquals(['n1', 'a', 'b']));
      expect(ids(server.state['notes']), unorderedEquals(['n1', 'a', 'b']));
    });

    test('a page keeps its base when another page opens, so its deletions and settings count', () async {
      final a = await phone();
      (await phone()).kill();
      final b = await phone();
      await b.note('b');
      server.down = true;
      await a.change((s) {
        (s['notes'] as List).clear();
        s['units'] = 'lb';
      });
      a.kill();
      b.kill();
      server.down = false;
      final c = await phone();
      expect(ids(c.app['notes']), ['b']);
      expect(c.app['units'], 'lb');
    });

    test('signing out in one page keeps what another page could not send', () async {
      final a = await phone();
      final b = await phone();
      server.down = true;
      await b.note('b');
      await b.engine.putFile('b.jpg', Uint8List(3));
      b.kill();
      server.down = false;
      await a.engine.check();
      await a.engine.finish();
      a.kill();
      await phone();
      await settle();
      expect(ids(server.state['notes']), ['n1', 'b']);
      expect(server.files.keys, ['b.jpg']);
    });

    test('fields inside records that this app does not know stay', () async {
      server.put({
        'units': 'kg',
        'notes': [
          {'id': 'n1', 't': 'a', 'future': 1},
          {'id': 'n2', 't': 'b', 'future': 2},
        ],
      });
      final p = Phone(server, disk)..strip = 'future';
      addTearDown(p.kill);
      await p.open();
      await p.change((s) => s['notes'][0]['t'] = 'a2');
      expect(server.state['notes'], [
        {'id': 'n1', 't': 'a2', 'future': 1},
        {'id': 'n2', 't': 'b', 'future': 2},
      ]);
      await p.change((s) => (s['notes'] as List).removeAt(1));
      expect(ids(server.state['notes']), ['n1'], reason: 'a deletion is a deletion');
    });

    test('a large state with unknown fields is still saved quickly', () async {
      Map<String, dynamic> n(int i) => {'id': 'n$i', 't': 'x' * 200, 'at': '2026-01-01T10:00:00.000', 'k': i};
      server.put({'notes': [for (var i = 0; i < 40000; i++) {...n(i), 'future': 1}]});
      final p = Phone(server, disk)..strip = 'future';
      addTearDown(p.kill);
      await p.open();
      (p.app['notes'] as List).add({'id': 'new'});
      final text = jsonEncode(p.app);
      final watch = Stopwatch()..start();
      p.engine.save(text, p.app.keys);
      debugPrint('save of ${text.length ~/ 1000000} MB with unknown fields: ${watch.elapsedMilliseconds} ms');
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('a record deleted after the phone storage was full does not come back', () async {
      SharedPreferences.setMockInitialValues({});
      final store = SafeStore(disk, PrefsStore(await SharedPreferences.getInstance()));
      server.down = true;
      SyncEngine page(String tab) {
        final e = SyncEngine(disk: store, send: server.send, tab: tab, fromServer: true);
        addTearDown(e.dispose);
        return e;
      }

      final a = page('a');
      await a.open();
      a.adopted('{"notes":[]}', {'notes': []});
      a.save('{"notes":[{"id":"x"},{"id":"y"}]}', ['notes']);
      await settle();
      disk.blocked = true;
      a.save('{"notes":[{"id":"y"}]}', ['notes']);
      await settle();
      disk.blocked = false;
      final b = page('b');
      await b.open();
      expect(b.current, '{"notes":[{"id":"y"}]}');
    });

    test('an empty answer from something that is not the server does not count', () async {
      final p = await phone();
      p.kill();
      server.change((s) => s['rest'] = 60);
      final e = SyncEngine(
          disk: disk,
          send: (m, path, {body, headers = const {}, timeout}) async => const Reply(204, null, {'x-gymmane-rev': ''}));
      addTearDown(e.dispose);
      await e.open();
      await e.connect();
      expect(e.rev, 1);
      expect(e.offline, isTrue);
    });

    test('a proxy that answers for a stopped server does not cost a photo', () async {
      final p = await phone();
      server.status = 404;
      expect(await p.engine.putFile('a.jpg', Uint8List(3)), isTrue);
      expect(p.engine.unsentFiles, 1);
      server.status = null;
      await p.engine.check();
      await settle();
      expect(server.files.keys, ['a.jpg']);
    });

    test('one unreadable photo does not stop the others', () async {
      final p = await phone();
      server.down = true;
      await p.engine.check();
      await p.engine.putFile('a.jpg', Uint8List(3));
      await p.engine.putFile('b.jpg', Uint8List(3));
      p.kill();
      disk.broken = 'a.jpg';
      server.down = false;
      final again = await phone();
      await settle();
      expect(server.files.keys, ['b.jpg']);
      expect(again.engine.unsentFiles, 1);
    });

    test('the page is not left for the sign-in while the phone is still writing', () async {
      final p = await phone();
      disk.stuck = true;
      server.signedOut = true;
      unawaited(p.note('n2'));
      await Future<void>.delayed(const Duration(seconds: 11));
      expect(p.engine.needsSignIn, isTrue);
      expect(p.signIns, 0);
    });

    test('a browser database that never answers does not keep the app from starting', () async {
      disk.stuck = true;
      final p = await phone().timeout(const Duration(seconds: 25));
      expect(ids(p.app['notes']), ['n1']);
    });

    test('devices with wrong clocks lose nothing', () async {
      final a = await phone(), b = await phone(MemoryStore());
      server.down = true;
      await a.note('2031-01-01');
      await b.note('2019-01-01');
      server.down = false;
      for (final p in [a, b, a]) {
        await p.engine.check();
        await settle();
      }
      expect(ids(a.app['notes']), unorderedEquals(['n1', '2031-01-01', '2019-01-01']));
      expect(ids(b.app['notes']), unorderedEquals(['n1', '2031-01-01', '2019-01-01']));
    });
  });

  group('small storage behind the database', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('takes the copy when the database is full and gives it back', () async {
      SharedPreferences.setMockInitialValues({});
      final spare = PrefsStore(await SharedPreferences.getInstance());
      final store = SafeStore(disk, spare);
      disk.blocked = true;
      await store.write({'copy:t': '{"at":1}\n{"a":1}'});
      expect(await store.readAll(), {'copy:t~spare': '{"at":1}\n{"a":1}'});
      disk.blocked = false;
      final engine = SyncEngine(disk: store, send: server.send, tab: 'new', fromServer: true);
      addTearDown(engine.dispose);
      await engine.open();
      expect(engine.current, '{"a":1}');
      engine.leaving();
      await settle();
      expect(spare.isEmpty, isTrue);
      expect(disk.texts.entries.singleWhere((e) => e.key.startsWith('copy:new.')).value, contains('{"a":1}'));
    });

    test('has its own place for every person', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('gymmane_v1', 'x');
      final spare = PrefsStore(prefs);
      await spare.write({'a': '1'});
      await spare.clear();
      expect(prefs.getString('gymmane_v1'), 'x');
    });
  });
}
