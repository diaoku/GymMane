@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  final files = [
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart')) f,
  ];

  test('nothing about fasting or Ramadan, in rules, actions or texts', () {
    // "breakfast" and «سه روزه» are fine.
    final no = RegExp(r'\bfast(ing|s|ed)\b|ramadan|suhoor|iftar|رمضان|روزه[‌ ]?(داری|گیری|دار|بگیر|می)|افطار|سحری', caseSensitive: false);
    expect(files, isNotEmpty);
    for (final f in files) {
      final m = no.firstMatch(f.readAsStringSync());
      expect(m?[0], isNull, reason: f.path);
    }
  });

  test('no lookbehind in a pattern: older iPhones refuse the whole page', () {
    for (final f in files) {
      expect(f.readAsStringSync().contains(RegExp(r'\(\?<[=!]')), isFalse, reason: f.path);
    }
  });

  test('neither Flutter nor dart:io, and no test for int, which is every whole number in the browser', () {
    for (final f in files) {
      final s = f.readAsStringSync();
      expect(s.contains(RegExp("import 'dart:(io|ui|html|js|ffi|isolate|mirrors)|package:flutter")), isFalse, reason: f.path);
      for (final line in s.split('\n')) {
        if (line.trimLeft().startsWith('//')) continue;
        expect(line.contains(RegExp(r'\bis!? (int|double)\b')), isFalse, reason: '${f.path}: $line');
      }
    }
  });
}
