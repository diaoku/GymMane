import 'canonical.dart';
import 'numbers.dart';

/// Marks a value that is not there, because null is a real value in the state.
const gone = Object();

/// Maps with fixed fields: every field changes on its own. The same shape the app's merge code uses, so that a
/// change, its undo and a merge of two devices speak about the same records.
const _sections = {'', 'profile', 'nutrition', 'steps', 'recovery', 'health', 'health.days', 'detailedMuscles'};

/// Lists where the order or the exact content is the choice itself.
const _wholeLists = {'homeOrder', 'rotationIds', 'nutrition.trackers', 'nutrition.trkKnown', 'nutrition.shakes'};

const _together = {'nutrition.goals', 'nutrition.rest', 'recoveryLive', 'live'};

/// Whether the map at [path] is one record that only changes as a whole.
bool isRecordAt(List<String> path) {
  final at = path.join('.');
  if (_sections.contains(at)) return false;
  if (_together.contains(at)) return true;
  return path.length > 1 && !_sections.contains(path.sublist(0, path.length - 1).join('.'));
}

/// Whether the list at [path] changes as a whole. Otherwise it is a list of records or names.
bool isWholeListAt(List<String> path, Iterable<Object?> all) {
  if (_wholeLists.contains(path.join('.')) || emptyMattersAt(path)) return true;
  if (all.any((x) => x is! String && x is! Map)) return true;
  if (path.length < 2) return false;
  final parent = path.sublist(0, path.length - 1).join('.');
  return parent != 'nutrition.taken' && !_sections.contains(parent);
}

/// The name of a record inside its list: id, or time and kind, or the content itself.
String recordKey(Object? x) {
  if (x is! Map) return '=$x';
  String? text(String k) => switch (x[k]) { final String v when v.isNotEmpty => v, _ => null };
  final id = x['id'];
  // Not '$id': the same number reads "5.0" on the server and "5" in the browser.
  if (id is num) return 'id:${numText(id)}';
  if (text('id') case final v?) return 'id:$v';
  if (text('i') case final v?) return 'id:$v';
  if (text('d') case final v?) return 'd:$v|${switch (x['k']) { final num k => numText(k), final k => k ?? '' }}';
  if (text('at') case final v?) return 'at:$v';
  return '=${contentHash(x)}';
}

/// The names of the records of a list, in order. Two records of the same moment are two records: `at:...`,
/// `at:...#2`.
List<String> recordNames(List<Object?> items) {
  final used = <String>{};
  return [for (final x in items) freeName(recordKey(x), used)];
}

/// The first name for [base] that is not in [used]; it is added there.
String freeName(String base, Set<String> used, {Set<String> avoid = const {}}) {
  for (var n = 1;; n++) {
    final name = n == 1 ? base : '$base#$n';
    if (!avoid.contains(name) && used.add(name)) return name;
  }
}

Map<String, Object?> keyedRecords(List<Object?> items) {
  final names = recordNames(items);
  return {for (final (i, x) in items.indexed) names[i]: x};
}

/// Finds a record by the path of its container and its key; [gone] when it is not there.
Object? recordAt(Object? state, List<String> path, String key) {
  var at = state;
  for (final p in path) {
    if (at is! Map || !at.containsKey(p)) return gone;
    at = at[p];
  }
  if (at is Map) return at.containsKey(key) ? at[key] : gone;
  if (at is List) {
    final all = keyedRecords(at);
    return all.containsKey(key) ? all[key] : gone;
  }
  return gone;
}

/// Fingerprint of one record for a guard. A missing record has its own fixed value.
String recordHash(Object? state, List<String> path, String key) {
  final v = recordAt(state, path, key);
  return identical(v, gone) ? '-' : contentHash(v, path: [...path, key]);
}
