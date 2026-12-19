import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:gymmane_server/src/backup.dart';
import 'package:gymmane_server/src/challenges.dart';
import 'package:test/test.dart';

void main() {
  test('daily backup is encrypted and restores with the password only', () async {
    final tmp = await Directory.systemTemp.createTemp('backup');
    try {
      await File('${tmp.path}/state.json').writeAsString('{"a":1}');
      await Directory('${tmp.path}/people/reza/coach').create(recursive: true);
      await File('${tmp.path}/people/reza/coach/memory.json').writeAsString('{"facts":[]}');
      final b = Backups(tmp.path, 'long-secret');
      final f = (await b.daily())!;
      final bytes = await f.readAsBytes();
      expect(String.fromCharCodes(bytes), isNot(contains('state.json')));
      final zip = ZipDecoder().decodeBytes(Backups.decrypt(bytes, 'long-secret'));
      expect(zip.files.map((x) => x.name), containsAll(['state.json', 'people/reza/coach/memory.json']));
      expect(() => Backups.decrypt(bytes, 'wrong'), throwsA(anything));
      expect(await Backups(tmp.path, null).daily(), isNull);
    } finally {
      await tmp.delete(recursive: true);
    }
  });

  test('a challenge day counts from each member\'s own data', () {
    final today = DateTime.now();
    final key = today.toIso8601String().substring(0, 10);
    final state = <String, dynamic>{
      'nutrition': {
        'water': [
          {'at': today.toIso8601String(), 'ml': 2000},
          {'at': today.toIso8601String(), 'ml': 1200},
        ],
      },
      'sessions': [
        {'d': today.toIso8601String()},
      ],
    };
    expect(Challenges.dayDone({'kind': 'water', 'target': 3}, today, state, const [], const {}), isTrue);
    expect(Challenges.dayDone({'kind': 'workouts', 'target': 2}, today, state, const [], const {}), isFalse);
    expect(Challenges.dayDone({'kind': 'steps', 'target': 8000}, today, state, [{'date': key, 'steps': 9000}], const {}), isTrue);
    final yesterday = today.subtract(const Duration(days: 1));
    final ykey = yesterday.toIso8601String().substring(0, 10);
    expect(Challenges.dayDone({'kind': 'smokefree'}, yesterday, state, const [], {'days': {ykey: {'cig': 0}}}), isTrue);
    expect(Challenges.dayDone({'kind': 'smokefree'}, yesterday, state, const [], {'days': {ykey: {'cig': 2}}}), isFalse);
  });
}
