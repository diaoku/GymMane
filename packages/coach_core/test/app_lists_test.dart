@TestOn('vm')
library;

import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

String read(String path) => File('../../$path').readAsStringSync().replaceAll('\r\n', '\n');

/// The quoted words between [start] and [end] of a source file.
Set<String> words(String source, String start, String end) {
  final from = source.indexOf(start);
  if (from < 0) throw StateError('"$start" is no longer there');
  final text = source.substring(from + start.length, source.indexOf(end, from + start.length));
  return {for (final m in RegExp("'([^']+)'").allMatches(text)) m[1]!};
}

/// The lists of this package are copies, because the originals sit in Flutter or server code. Here they are
/// compared with them.
void main() {
  test('every key an action touches is a key of the app state, or one a later package adds', () {
    final state = read('lib/state/fit_state.dart');
    const later = {'dayStatus', 'injuries', 'mealDays'};
    // Written through a constant.
    expect(state, contains('detailedMusclesKey: _detailedMuscles.toJson()'));
    expect(read('packages/sync/lib/detailed_muscles.dart'), contains("detailedMusclesKey = 'detailedMuscles'"));
    for (final r in actionRows) {
      for (final k in r.touches.difference({...later, 'detailedMuscles'})) {
        expect(state.contains("'$k'"), isTrue, reason: '${r.op}: $k');
      }
    }
  });

  test('measures, muscles, equipment, food parts, supplement units', () {
    final measures = words(read('lib/models/measure.dart'), 'kMeasureKeys = [', '];');
    expect(logValues['measure']!.keys.toSet(), {...measures.difference({'bp'}), 'c*'});
    final catalogue = read('lib/catalog/exercise_catalog.dart');
    expect(muscleIds.toSet(), words(catalogue, 'kFilterMuscles = [', '];'));
    expect(equipmentNames.toSet(), words(catalogue, 'kEquipment = [', '];'));
    final food = read('lib/models/nutrition.dart');
    final parts = RegExp(r'enum Tracker \{([^}]*)\}').firstMatch(food)![1]!.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toSet();
    expect(parts.difference(foodTrackers.toSet()), hasLength(1));
    expect(foodTrackers.toSet().difference(parts), isEmpty);
    expect(actionCatalog['edit_supplement']!.fields['unit']!.values.toSet(), words(food, 'kSuppUnits = [', '];'));
  });

  test('set kinds stand in the order of the app', () {
    final kinds = RegExp(r'enum SetKind \{([^}]*)\}').firstMatch(read('lib/models/workout.dart'))![1]!;
    expect([for (final k in kinds.split(',')) k.trim()], [for (final t in SetType.values) t.name]);
  });

  test('the light version is still the one of the app', () {
    final light = read('lib/state/workout_state.dart').split('void _lighten(').last.split('\n  }\n').first;
    expect(light, contains('(working.length / 2).ceil()'));
    expect(light, contains('st.weight * 0.9'));
    expect(read('lib/state/fit_core.dart'), contains('double get plateStep => isLb ? 5 : 2.5;'));
    expect((lightSets, lightLoad), (0.5, 0.9));
  });

  test('pain areas of the check-in are known areas', () {
    for (final k in words(read('lib/screens/coach/coach_today.dart'), 'painAreas = {', '};').where((w) => RegExp(r'^[a-z_]+$').hasMatch(w))) {
      expect(k == 'other' || areaOfPain(k).$1 != 'other', isTrue, reason: k);
      expect(logValue('checkin', 'pain_$k'), isNotNull, reason: k);
    }
  });

  test('server lists: tests, challenges, memory topics, ways to quit', () {
    final coach = read('server/lib/src/coach/coach.dart');
    final tests = coach.split('fitnessTests = [').last.split('];').first;
    expect(logValues['test']!.keys.toSet(), {for (final m in RegExp(r"\('(\w+)'").allMatches(tests)) m[1]!});
    final methods = coach.split('quitMethods = {').last.split('};').first;
    expect(actionCatalog['edit_quit_plan']!.fields['method']!.values.toSet(), {for (final m in RegExp(r"^\s*'(\w+)':", multiLine: true).allMatches(methods)) m[1]!});
    final kinds = read('server/lib/src/challenges.dart').split('kinds = {').last.split('};').first;
    expect(actionCatalog['set_challenge']!.fields['kind']!.values.toSet(), {for (final m in RegExp(r"^\s*'(\w+)':", multiLine: true).allMatches(kinds)) m[1]!});
    expect(memoryTopics.toSet(), words(read('server/lib/src/coach/memory.dart'), 'memoryCategories = [', '];'));
  });
}
