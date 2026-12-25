/// The difference between two versions of a coach document, field by field, and the way back.
///
/// Unlike `diffStates` of coach_core, which knows the app's saved state, this keeps every value exactly: empty is not
/// the same as missing, and an undo gives back the same JSON.
library;

const _gone = Object();

/// Counters: another entry of the same day may come in between, so an undo takes off only what was added.
const _counters = {'cig', 'caffeine', 'alcohol', 'sugar', 'fastfood'};

/// Moments that move with every later entry. When such an entry exists they stay, without a question.
const _moments = {'at', 'lastCig'};

/// Plans are one value: half of one and half of another would be no plan.
const _plans = {'week', 'block', 'plan', 'today'};

bool sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    return a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && sameJson(e.value, b[e.key]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// Names of the records of a list, or null when it can only change as a whole.
List<String>? _names(List<Object?> list) {
  final used = <String, int>{}, out = <String>[];
  for (final x in list) {
    if (x is! Map) return null;
    final key = const ['id', 'date', 'at', 'area', 'to', 'typed'].where((k) => x[k] is String && x[k] != '').firstOrNull;
    if (key == null) return null;
    final name = '$key:${x[key]}', n = used[name] = (used[name] ?? 0) + 1;
    out.add(n == 1 ? name : '$name#$n');
  }
  return out;
}

/// Changes as JSON: `{p: path, b: [before], bi: place, a: [after], ai: place}`. A path element is a key, or `[name]` for a
/// record of a list. Without `b` it was not there, without `a` it is gone.
List<Map<String, Object?>> diffDocs(Object before, Object after) {
  final out = <Map<String, Object?>>[];

  void one(List<Object?> path, Object? b, int bi, Object? a, int ai) => out.add({
        'p': path,
        if (!identical(b, _gone)) ...{'b': [b], 'bi': bi},
        if (!identical(a, _gone)) ...{'a': [a], 'ai': ai},
      });

  void both(List<Object?> path, Object? b, Object? a, int place) {
    if (sameJson(b, a)) return;
    void entries(List<String> bk, List<Object?> bv, List<String> ak, List<Object?> av, Object? Function(String k) step) {
      for (var i = 0; i < bk.length; i++) {
        final j = ak.indexOf(bk[i]);
        j < 0 ? one([...path, step(bk[i])], bv[i], i, _gone, 0) : both([...path, step(bk[i])], bv[i], av[j], i);
      }
      for (var j = 0; j < ak.length; j++) {
        if (!bk.contains(ak[j])) one([...path, step(ak[j])], _gone, 0, av[j], j);
      }
    }

    if (b is Map && a is Map && !_plans.contains(path.lastOrNull)) {
      return entries([for (final k in b.keys) '$k'], [...b.values], [for (final k in a.keys) '$k'], [...a.values], (k) => k);
    }
    if (b is List && a is List) {
      final bn = _names(b), an = _names(a);
      if (bn != null && an != null) {
        final stayed = bn.where(an.contains).toList();
        // In another order it is another list.
        if (sameJson(stayed, an.where(bn.contains).toList())) return entries(bn, b, an, a, (k) => [k]);
      }
      if (path.isEmpty) throw StateError('a document of this shape has no records');
    }
    one(path, b, place, a, place);
  }

  both(const [], before, after, 0);
  return out;
}

/// Makes [changes] in [doc], or takes them [back]. A value moves only while it is still what the change left there.
/// Returns the numbers of the changes where something was changed since; [force] sets those too. [again]: the same was
/// done before and only what stayed then is left, so counters are not changed a second time.
List<int> applyDocs(Object doc, List<Object?> changes, {bool back = false, bool force = false, bool again = false}) {
  final all = [for (final (i, c) in changes.indexed) if (c is Map) (i, c)];
  final kept = <int>{};

  Object? side(Map c, bool before) => c.containsKey(before ? 'b' : 'a') ? (c[before ? 'b' : 'a'] as List).first : _gone;
  int place(Map c) => ((c[back ? 'bi' : 'ai'] as num?) ?? 0).toInt();

  // First what goes or changes, then what comes, in the order it had.
  final going = [for (final x in all) if (!identical(side(x.$2, !back), _gone)) x];
  final coming = [for (final x in all) if (identical(side(x.$2, !back), _gone)) x]..sort((x, y) => place(x.$2).compareTo(place(y.$2)));
  final removed = [for (final x in going) if (identical(side(x.$2, back), _gone)) x];
  final edited = [for (final x in going) if (!identical(side(x.$2, back), _gone)) x];

  for (final (i, c) in [...edited, ...removed, ...coming]) {
    final path = c['p'] as List, from = side(c, !back), to = side(c, back);
    final box = _walk(doc, path.sublist(0, path.length - 1));
    if (box == null) {
      if (!identical(to, _gone)) kept.add(i);
      continue;
    }
    final step = path.last, now = _get(box, step);
    var stays = false;
    final next = _merge(now, from, to, step is String ? step : '', force, again, () => stays = true);
    if (stays) kept.add(i);
    if (!identical(next, now)) _set(box, step, next, place(c));
  }
  return kept.toList()..sort();
}

Object? _walk(Object? at, List<Object?> path) {
  for (final step in path) {
    if (at is! Map && at is! List) return null;
    at = _get(at!, step);
  }
  return at is Map || at is List ? at : null;
}

Object? _get(Object box, Object? step) {
  if (box is Map && step is String) return box.containsKey(step) ? box[step] : _gone;
  if (box is List && step is List) {
    final i = _names(box)?.indexOf('${step.first}') ?? -1;
    if (i >= 0) return box[i];
  }
  return _gone;
}

void _set(Object box, Object? step, Object? value, int place) {
  final goes = identical(value, _gone);
  if (box is Map && step is String) {
    if (goes) {
      box.remove(step);
    } else if (box.containsKey(step)) {
      box[step] = value;
    } else {
      final entries = [for (final e in box.entries) ('${e.key}', e.value)]..insert(place.clamp(0, box.length), (step, value));
      box.clear();
      for (final (k, v) in entries) {
        box[k] = v;
      }
    }
  } else if (box is List && step is List) {
    final i = _names(box)?.indexOf('${step.first}') ?? -1;
    if (i >= 0) {
      goes ? box.removeAt(i) : box[i] = value;
    } else if (!goes) {
      box.insert(place.clamp(0, box.length), value);
    }
  }
}

Object? _merge(Object? now, Object? from, Object? to, String key, bool force, bool again, void Function() stays) {
  bool same(Object? a, Object? b) => identical(a, b) || (!identical(a, _gone) && !identical(b, _gone) && sameJson(a, b));
  if (again && _counters.contains(key)) return now;
  if (same(now, from)) return to;
  if (same(now, to) || same(from, to)) return now;
  num? count(Object? v) => identical(v, _gone) ? 0 : (v is num ? v : null);
  if (_counters.contains(key)) {
    final n = count(now), f = count(from), t = count(to);
    if (n != null && f != null && t != null) {
      final next = n + t - f;
      return next <= 0 && identical(to, _gone) ? _gone : (next < 0 ? 0 : next);
    }
  }
  final ends = identical(to, _gone);
  // The list came with the change, or goes with it: records others put there since are not part of it.
  if (!_plans.contains(key) && now is List && (from is List || identical(from, _gone)) && (to is List || ends)) {
    final f = from is List ? from : const <Object?>[], t = to is List ? to : const <Object?>[];
    final names = _names(now), fn = _names(f), tn = _names(t);
    if (names != null && fn != null && tn != null) {
      final list = [...now];
      for (final n in {...fn, ...tn}) {
        final i = names.indexOf(n), a = i < 0 ? _gone : list[i], x = fn.indexOf(n), y = tn.indexOf(n);
        final b = _merge(a, x < 0 ? _gone : f[x], y < 0 ? _gone : t[y], '', force, again, stays);
        if (identical(a, b)) continue;
        if (i < 0) {
          list.insert(y.clamp(0, list.length), b);
          names.insert(y.clamp(0, names.length), n);
        } else if (identical(b, _gone)) {
          list.removeAt(i);
          names.removeAt(i);
        } else {
          list[i] = b;
        }
      }
      return ends && list.isEmpty ? _gone : list;
    }
  }
  final record = now is Map && (now['id'] is String || key == 'quit');
  if (!_plans.contains(key) && now is Map && (from is Map || (identical(from, _gone) && !record && key != '')) && (to is Map || ends)) {
    final source = from is Map ? from : const {};
    // A fact, a gym or a quit plan without some of its fields is none: it goes whole or stays whole.
    if (ends && record) {
      if (force || {...now.keys, ...source.keys}.every((k) => _moments.contains(k) || (now.containsKey(k) && source.containsKey(k) && sameJson(now[k], source[k])))) {
        return _gone;
      }
      stays();
      return now;
    }
    final target = to is Map ? to : const {};
    // A check-in that stays needs its date, and texts and lists stand in it empty rather than not at all.
    final dated = ends && now['date'] is String;
    bool frame(Object? k) => dated && (k == 'date' || now[k] == '' || (now[k] is List && (now[k] as List).isEmpty));
    Object? empty(Object? v) => dated && v is String ? '' : (dated && v is List ? <Object?>[] : _gone);
    for (final k in {...source.keys, ...target.keys}) {
      if (frame(k)) continue;
      final a = now.containsKey(k) ? now[k] : _gone;
      final b = _merge(a, source.containsKey(k) ? source[k] : _gone, target.containsKey(k) ? target[k] : empty(a), '$k', force, again, stays);
      if (identical(a, b)) continue;
      identical(b, _gone) ? now.remove(k) : now[k] = b;
    }
    // Only its moment is left: nothing of it remains.
    return ends && now.keys.every((k) => _moments.contains(k) || k == 'id' || k == 'date' || frame(k)) ? _gone : now;
  }
  if (_moments.contains(key)) return now;
  if (force) return to;
  stays();
  return now;
}
