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

  test('a backup has its name only when it is whole', () async {
    final tmp = await Directory.systemTemp.createTemp('backup');
    try {
      await File('${tmp.path}/state.json').writeAsString('{"a":1}');
      final b = Backups(tmp.path, 'long-secret');
      final sizes = <int>{};
      var busy = true;
      final all = Future.wait([for (var i = 0; i < 3; i++) b.daily()]).whenComplete(() => busy = false);
      while (busy) {
        if (b.latest() case final f?) sizes.add(f.lengthSync());
        await Future<void>.delayed(Duration.zero);
      }
      await all;
      expect(sizes, {b.latest()!.lengthSync()});
      expect(b.dir.listSync(), hasLength(1));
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
        'log': [
          {'at': today.toIso8601String(), 'w': 250, 'x': 2},
          {'at': today.toIso8601String(), 'w': 300},
          {'at': today.toIso8601String(), 'n': 'rice'},
          {'at': today.subtract(const Duration(days: 1)).toIso8601String(), 'w': 5000},
        ],
      },
      'sessions': [
        {'d': today.toIso8601String()},
      ],
    };
    expect(Challenges.dayDone({'kind': 'water', 'target': 3}, today, state, const [], const {}), isTrue);
    expect(Challenges.dayDone({'kind': 'water', 'target': 4}, today, state, const [], const {}), isTrue, reason: 'drinks from the food log count');
    expect(Challenges.dayDone({'kind': 'water', 'target': 4.1}, today, state, const [], const {}), isFalse);
    expect(Challenges.dayDone({'kind': 'workouts', 'target': 2}, today, state, const [], const {}), isFalse);
    // The check-in asks for yesterday's steps, so today's answer belongs to yesterday.
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    expect(Challenges.dayDone({'kind': 'steps', 'target': 8000}, today, state, [{'date': key, 'steps': 9000}], const {}), isFalse);
    expect(Challenges.dayDone({'kind': 'steps', 'target': 8000}, yesterday, state, [{'date': key, 'steps': 9000}], const {}), isTrue);
    final ykey = yesterday.toIso8601String().substring(0, 10);
    expect(Challenges.dayDone({'kind': 'smokefree'}, yesterday, state, const [], {'days': {ykey: {'cig': 0}}}), isTrue);
    expect(Challenges.dayDone({'kind': 'smokefree'}, yesterday, state, const [], {'days': {ykey: {'cig': 2}}}), isFalse);
  });

  test('a late night counts for the day before when the app says so', () {
    final state = <String, dynamic>{
      'dayCutoff': 4,
      'nutrition': {
        'water': [
          {'at': '2026-12-22T01:30:00.000', 'ml': 3000},
        ],
      },
    };
    bool done(int day) => Challenges.dayDone({'kind': 'water', 'target': 3}, DateTime(2026, 12, day), state, const [], const {});
    expect(done(21), isTrue);
    expect(done(22), isFalse);
    state.remove('dayCutoff');
    expect(done(21), isFalse);
    expect(done(22), isTrue);
  });

  test('a workout that ends after midnight counts for the day it started', () {
    final state = <String, dynamic>{
      'sessions': [
        {'d': '2026-12-22T00:30:00.000', 'dur': 3600},
      ],
    };
    bool done(int day) => Challenges.dayDone({'kind': 'workouts', 'target': 1}, DateTime(2026, 12, day), state, const [], const {});
    expect(done(21), isTrue);
    expect(done(22), isFalse);
  });
}
