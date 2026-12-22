@TestOn('vm')
library;

import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:coach_core/src/catalogue_source.dart';
import 'package:test/test.dart';

void main() {
  final source = File('../../$cataloguePath').readAsStringSync();

  test('the table is the one of the present catalogue; otherwise run bin/generate_exercises.dart', () {
    final now = File('lib/src/exercise_names.dart').readAsStringSync().replaceAll('\r\n', '\n');
    expect(now == exerciseTableSource(source), isTrue);
    expect(exerciseTable.length, readCatalogue(source).length);
  });

  test('a changed name, a new and a removed exercise change the table', () {
    final now = exerciseTableSource(source);
    expect(exerciseTableSource(source.replaceFirst("name: 'Barbell Bench Press'", "name: 'Bench'")), isNot(now));
    expect(exerciseTableSource(source.replaceFirst("equipment: 'Barbell'", "equipment: 'Cable'")), isNot(now));
    final from = source.indexOf('  Exercise('), to = source.indexOf('  Exercise(', from + 5);
    expect(exerciseTableSource(source.replaceRange(from, to, '')), isNot(now));
    expect(exerciseTableSource(source.replaceRange(from, from, source.substring(from, to).replaceFirst('EIeI8Vf', 'new'))), isNot(now));
  });

  test('warm-up marks: heavy lifts yes, isolation and bodyweight no', () {
    for (final id in ['EIeI8Vf', 'qXTaZnJ', 'ila4NZS', '7zdxRTl', 'eZyBC3j', 'A6wtbuL', 'hip-thrust']) {
      expect(exerciseTable[id]!.needsWarmup, isTrue, reason: id);
    }
    for (final id in ['25GPyDY', 'DsgkuIt', 'leg-extension', 'I4hDWkc', 'running', 'IeDEXTe', 'pec-deck', 'cat-cow-stretch', 'rope-tricep-pushdown']) {
      expect(exerciseTable[id]!.needsWarmup, isFalse, reason: id);
    }
  });
}
