import 'dart:convert';
import 'dart:io';

import 'package:gymmane_server/gymmane_server.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late CoachStore store;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('store');
    store = CoachStore(tmp.path);
    await store.open();
  });

  tearDown(() => tmp.delete(recursive: true));

  Object? disk(String name) => jsonDecode(File('${tmp.path}/coach/$name.json').readAsStringSync());

  test('100 appends at once keep 100 entries', () async {
    await Future.wait([for (var i = 0; i < 100; i++) store.append('usage', {'n': i})]);
    expect([for (final u in await store.readList('usage')) (u as Map)['n']], [for (var i = 0; i < 100; i++) i]);
    expect(disk('usage'), hasLength(100));
    expect(await CoachStore(tmp.path).readList('usage'), hasLength(100));
  });

  test('changes to different parts of one document at once are all kept', () async {
    File('${tmp.path}/coach/plans.json').writeAsStringSync('{"week":{"days":[1]}}');
    await Future.wait([
      for (var i = 0; i < 40; i++)
        store.update('plans', (doc) async {
          await Future<void>.delayed(Duration(microseconds: 40 - i));
          doc['k$i'] = i;
        }),
      store.readMap('plans'),
    ]);
    final plans = await store.readMap('plans');
    expect(plans, hasLength(41));
    expect((plans['week'] as Map)['days'], [1]);
    expect(disk('plans'), plans);
  });

  test('what a caller does with its copy changes nothing', () async {
    final mine = <String, Object?>{
      'days': <String, Object?>{
        'a': [1],
      },
    };
    await store.write('habits', mine);
    (mine['days'] as Map)['b'] = 2;
    final read = await store.readMap('habits');
    ((read['days'] as Map)['a'] as List).add(9);
    final out = await store.update('habits', (h) => h['x'] = 1);
    (out['days'] as Map).clear();
    expect(await store.readMap('habits'), {'days': {'a': [1]}, 'x': 1});
  });

  test('a change that fails writes nothing and does not stop the next one', () async {
    await store.write('meals', {'a': 1});
    final bad = store.update('meals', (m) {
      m['a'] = 2;
      throw StateError('no');
    });
    final good = store.update('meals', (m) => m['b'] = 3);
    await expectLater(bad, throwsStateError);
    await good;
    expect(disk('meals'), {'a': 1, 'b': 3});
  });

  test('an unreadable document is kept before anything is written over it', () async {
    File('${tmp.path}/coach/memory.json').writeAsStringSync('{"facts": [');
    expect(await store.readMap('memory'), isEmpty);
    await store.write('memory', {'facts': []});
    final kept = Directory('${tmp.path}/coach').listSync().whereType<File>().where((f) => f.path.contains('memory.json.broken'));
    expect(kept.single.readAsStringSync(), '{"facts": [');
  });

  test('a document of the wrong shape is kept too, and reading alone writes nothing', () async {
    File('${tmp.path}/coach/usage.json').writeAsStringSync('{"a": 1}');
    Iterable<File> kept() => Directory('${tmp.path}/coach').listSync().whereType<File>().where((f) => f.path.contains('.broken-'));
    expect(await store.readList('usage'), isEmpty);
    expect(kept(), isEmpty);
    await store.append('usage', {'n': 1});
    await store.append('usage', {'n': 2});
    expect(kept().single.readAsStringSync(), '{"a": 1}');
    expect(disk('usage'), hasLength(2));
  });

  test('a damaged document stays marked when the write over it fails', () async {
    File('${tmp.path}/coach/usage.json').writeAsStringSync('[{');
    await store.readList('usage');
    final wall = Directory('${tmp.path}/coach/usage.json.tmp')..createSync();
    await expectLater(store.append('usage', {'n': 1}), throwsA(isA<FileSystemException>()));
    expect(store.damaged('usage'), isTrue);
    expect(File('${tmp.path}/coach/usage.json').readAsStringSync(), '[{');
    wall.deleteSync();
    await store.append('usage', {'n': 1});
    expect(store.damaged('usage'), isFalse);
  });
}
