import 'canonical.dart';
import 'records.dart';

/// One record or setting that differs between two states. A value that is not there is [gone].
class Change {
  const Change(this.path, this.key, this.before, this.after,
      {this.inList = false, this.depthBefore, this.depthAfter, this.placeBefore, this.placeAfter});

  /// Where the container (a map, or a list when [inList]) sits in the state.
  final List<String> path;
  final String key;
  final Object? before;
  final Object? after;
  final bool inList;

  /// How much of [path] exists on each side, null when all of it does.
  final int? depthBefore;
  final int? depthAfter;

  /// For records that come or go: the neighbour before it (empty at the start) and its position.
  final (String, int)? placeBefore;
  final (String, int)? placeAfter;

  bool get added => identical(before, gone);
  bool get removed => identical(after, gone);

  Change get reversed => Change(path, key, after, before,
      inList: inList, depthBefore: depthAfter, depthAfter: depthBefore, placeBefore: placeAfter, placeAfter: placeBefore);

  Map<String, Object?> toJson() => {
        'p': path,
        'k': key,
        if (inList) 'l': 1,
        if (!added) 'o': [before],
        if (!removed) 'n': [after],
        'od': ?depthBefore,
        'nd': ?depthAfter,
        if (placeBefore case (final a, final i)) 'oa': [a, i],
        if (placeAfter case (final a, final i)) 'na': [a, i],
      };

  static Change fromJson(Map<Object?, Object?> j) {
    (String, int)? place(Object? v) => v is List ? ('${v[0]}', (v[1] as num).toInt()) : null;
    Object? value(Object? v) => v is List ? v.first : gone;
    return Change([for (final x in j['p'] as List) '$x'], '${j['k']}', value(j['o']), value(j['n']),
        inList: j['l'] != null,
        depthBefore: (j['od'] as num?)?.toInt(),
        depthAfter: (j['nd'] as num?)?.toInt(),
        placeBefore: place(j['oa']),
        placeAfter: place(j['na']));
  }
}

/// A new order of a list whose records all stayed.
class Reorder {
  const Reorder(this.path, this.before, this.after);

  final List<String> path;
  final List<String> before;
  final List<String> after;

  Map<String, Object?> toJson() => {'p': path, 'o': before, 'n': after};

  static Reorder fromJson(Map<Object?, Object?> j) {
    List<String> names(Object? v) => [for (final x in v as List) '$x'];
    return Reorder(names(j['p']), names(j['o']), names(j['n']));
  }
}

/// An unchanged record that shares its [base] name with others of its list, known by its content. The app writes
/// every sip of a past day at noon, and `at:...#2` alone points at another sip as soon as one is deleted.
class Twin {
  const Twin(this.path, this.base, this.name, this.hash);

  final List<String> path;
  final String base;
  final String name;
  final String hash;

  Map<String, Object?> toJson() => {'p': path, 'b': base, 'k': name, 'h': hash};

  static Twin fromJson(Map<Object?, Object?> j) => Twin([for (final x in j['p'] as List) '$x'], '${j['b']}', '${j['k']}', '${j['h']}');
}

/// Everything that differs between two states, record by record. Plain JSON, so it can be stored and sent.
class Patch {
  const Patch(this.changes, [this.orders = const [], this.twins = const []]);

  final List<Change> changes;
  final List<Reorder> orders;
  final List<Twin> twins;

  bool get isEmpty => changes.isEmpty && orders.isEmpty;

  Set<String> get topKeys => {
        for (final c in changes) c.path.isEmpty ? c.key : c.path.first,
        for (final o in orders) o.path.first,
      };

  /// The way back.
  Patch get reversed => Patch(
        [for (final c in changes) c.reversed],
        [for (final o in orders) Reorder(o.path, o.after, o.before)],
        twins,
      );

  Map<String, Object?> toJson() => {
        'c': [for (final c in changes) c.toJson()],
        if (orders.isNotEmpty) 'r': [for (final o in orders) o.toJson()],
        if (twins.isNotEmpty) 't': [for (final t in twins) t.toJson()],
      };

  factory Patch.fromJson(Map<Object?, Object?> j) => Patch(
        [for (final c in (j['c'] as List?) ?? const []) Change.fromJson(c as Map)],
        [for (final o in (j['r'] as List?) ?? const []) Reorder.fromJson(o as Map)],
        [for (final t in (j['t'] as List?) ?? const []) Twin.fromJson(t as Map)],
      );
}

/// Compares two states. With [only] just these top-level keys are looked at, which keeps a big history cheap.
Patch diffStates(Map<Object?, Object?> before, Map<Object?, Object?> after, {Set<String>? only}) {
  final d = _Diff();
  if (only == null) {
    d.map(const [], before, after);
  } else {
    Map<Object?, Object?> part(Map<Object?, Object?> s) => {for (final k in only) if (s.containsKey(k)) k: s[k]};
    d.map(const [], part(before), part(after));
  }
  return Patch(d.changes, d.orders, d.twins);
}

class _Diff {
  final changes = <Change>[];
  final orders = <Reorder>[];
  final twins = <Twin>[];

  void map(List<String> path, Object? b, Object? a, {int? db, int? da}) {
    final bm = b is Map ? b : const <Object?, Object?>{}, am = a is Map ? a : const <Object?, Object?>{};
    for (final k in {...bm.keys, ...am.keys}) {
      value(path, '$k', bm.containsKey(k) ? bm[k] : gone, am.containsKey(k) ? am[k] : gone, db: db, da: da);
    }
  }

  void value(List<String> path, String key, Object? b, Object? a, {int? db, int? da}) {
    if (identical(b, a)) return;
    final at = [...path, key];
    // For a map or list of records null is the same as missing.
    final bGone = identical(b, gone) || b == null, aGone = identical(a, gone) || a == null;
    // Below a missing container nothing exists, however deep the change sits.
    final nb = db ?? (bGone ? path.length : null), na = da ?? (aGone ? path.length : null);
    if ((b is Map || bGone) && (a is Map || aGone) && !isRecordAt(at)) {
      map(at, b, a, db: nb, da: na);
      return;
    }
    if ((b is List || bGone) && (a is List || aGone)) {
      final bl = b is List ? b : const <Object?>[], al = a is List ? a : const <Object?>[];
      if (!isWholeListAt(at, [...bl, ...al])) {
        list(at, bl, al, db: nb, da: na);
        return;
      }
    }
    // Compared last: whole histories are compared record by record only.
    if (sameContent(bGone ? null : b, aGone ? null : a, path: at) && (bGone == aGone || !emptyMattersAt(at))) return;
    changes.add(Change(path, key, b, a, depthBefore: db, depthAfter: da));
  }

  void list(List<String> path, List<Object?> b, List<Object?> a, {int? db, int? da}) {
    final bn = recordNames(b), an = _sameNames(path, b, bn, a);
    final bk = {for (final (i, x) in b.indexed) bn[i]: x}, ak = {for (final (i, x) in a.indexed) an[i]: x};
    final first = changes.length;
    var moved = false;
    for (var i = 0; i < bn.length; i++) {
      final k = bn[i];
      if (ak.containsKey(k)) {
        if (identical(bk[k], ak[k]) || sameContent(bk[k], ak[k], path: [...path, '*'])) continue;
        changes.add(Change(path, k, bk[k], ak[k], inList: true));
      } else {
        changes.add(Change(path, k, bk[k], gone,
            inList: true, depthBefore: db, depthAfter: da, placeBefore: (i == 0 ? '' : bn[i - 1], i)));
      }
    }
    for (var i = 0; i < an.length; i++) {
      final k = an[i];
      if (bk.containsKey(k)) continue;
      changes.add(Change(path, k, gone, ak[k],
          inList: true, depthBefore: db, depthAfter: da, placeAfter: (i == 0 ? '' : an[i - 1], i)));
    }
    final stayedB = [for (final k in bn) if (ak.containsKey(k)) k];
    final stayedA = [for (final k in an) if (bk.containsKey(k)) k];
    for (var i = 0; i < stayedB.length; i++) {
      if (stayedB[i] != stayedA[i]) {
        orders.add(Reorder(path, bn, an));
        moved = true;
        break;
      }
    }
    if (changes.length == first && !moved) return;
    final groups = _byBase(b), after = _byBase(a);
    final touched = {for (final c in changes.skip(first)) recordKey(c.added ? c.after : c.before)};
    final edited = {for (final c in changes.skip(first)) c.key};
    for (final MapEntry(key: base, value: at) in groups.entries) {
      if (at.length < 2 && (after[base]?.length ?? 0) < 2 || !moved && !touched.contains(base)) continue;
      for (final i in at) {
        if (!edited.contains(bn[i])) twins.add(Twin(path, base, bn[i], contentHash(b[i], path: [...path, '*'])));
      }
    }
  }
}

Map<String, List<int>> _byBase(List<Object?> items) {
  final out = <String, List<int>>{};
  for (final (i, x) in items.indexed) {
    (out[recordKey(x)] ??= []).add(i);
  }
  return out;
}

/// Names for the records of [a] that fit the names [bn] of [b]: among records of the same moment the one with the
/// same content is the same record.
List<String> _sameNames(List<String> path, List<Object?> b, List<String> bn, List<Object?> a) {
  final groups = _byBase(b);
  final out = List<String?>.filled(a.length, null);
  for (final MapEntry(key: base, value: at) in _byBase(a).entries) {
    final old = groups[base];
    if (old == null) continue;
    if (at.length == 1 && old.length == 1) {
      out[at.single] = bn[old.single];
      continue;
    }
    final left = [...old];
    for (final i in at) {
      final same = left.where((o) => sameContent(b[o], a[i], path: [...path, '*'])).firstOrNull;
      if (same == null) continue;
      out[i] = bn[same];
      left.remove(same);
    }
    for (final i in at) {
      if (out[i] == null && left.isNotEmpty) out[i] = bn[left.removeAt(0)];
    }
  }
  final used = {...bn};
  return [for (final (i, x) in a.indexed) out[i] ?? freeName(recordKey(x), used)];
}

/// A change that could not be made because the value was changed again since.
typedef Conflict = ({int index, Change change, Object? now});

class PatchResult {
  const PatchResult(this.state, this.conflicts, this.done);

  final Map<String, Object?> state;

  /// Values that are no longer what the patch expects. They were left as they are.
  final List<Conflict> conflicts;

  /// Number of changes made, or found already made.
  final int done;
}

/// Applies [patch] to a copy of [state]; the given state is never touched. A value changes only where it is still
/// what the patch expects, so an undo leaves later changes alone. [force] holds the numbers of changes to make
/// anyway, after the person said so.
PatchResult applyPatch(Map<Object?, Object?> state, Patch patch, {Set<int> force = const {}}) {
  final out = <String, Object?>{for (final e in state.entries) '${e.key}': e.value};
  final conflicts = <Conflict>[];
  var done = 0;
  final own = <String>{};
  final trims = <(List<String>, int)>[];

  Object? container(List<String> path, {required bool list, required bool make}) {
    Object? at = out;
    for (var i = 0; i < path.length; i++) {
      final m = at as Map<String, Object?>;
      final k = path[i], last = i == path.length - 1;
      final id = path.sublist(0, i + 1).join('\u0000');
      var next = m[k];
      if (next == null) {
        if (!make) return null;
        next = last && list ? <Object?>[] : <String, Object?>{};
        own.add(id);
      } else if (own.add(id)) {
        // First time here: a copy, because the old state must stay as it was.
        next = switch (next) {
          Map() => <String, Object?>{for (final e in next.entries) '${e.key}': e.value},
          List() => <Object?>[...next],
          _ => next,
        };
      }
      if (next is! Map && next is! List) return null;
      if (next is List && !(last && list)) return null;
      m[k] = next;
      at = next;
    }
    return at;
  }

  // The names of a list are given once. Names like at:...#2 depend on the neighbours, so giving them again after
  // every change would point at other records.
  final lists = <String, _Named>{};
  _Named? named(List<String> path, {required bool make}) {
    final id = path.join('\u0000');
    final known = lists[id];
    if (known != null) return known;
    final box = container(path, list: true, make: make);
    return box is List<Object?> ? lists[id] = _Named(box, path, patch) : null;
  }

  // Edits first, then what goes, then what comes, in the order of the target list.
  final edits = <int>[], removals = <int>[], adds = <int>[];
  for (var i = 0; i < patch.changes.length; i++) {
    final c = patch.changes[i];
    (c.inList && c.added ? adds : (c.inList && c.removed ? removals : edits)).add(i);
  }
  for (final i in [...edits, ...removals, ...adds]) {
    final c = patch.changes[i];
    final now = c.inList
        ? switch (named(c.path, make: false)) {
            final l? when l.values.containsKey(c.key) => l.values[c.key],
            _ => gone,
          }
        : recordAt(out, c.path, c.key);
    if (_same(c, now, c.after)) {
      done++;
      continue;
    }
    if (!_same(c, now, c.before) && !force.contains(i)) {
      conflicts.add((index: i, change: c, now: now));
      continue;
    }
    if (c.inList) {
      final l = named(c.path, make: !c.removed);
      if (l == null) {
        conflicts.add((index: i, change: c, now: now));
        continue;
      }
      if (c.removed) {
        l.names.remove(c.key);
        l.values.remove(c.key);
      } else {
        if (!l.values.containsKey(c.key)) {
          final (before, position) = c.placeAfter ?? ('', l.names.length);
          final neighbour = l.names.indexOf(before);
          l.names.insert(
              before.isEmpty && c.placeAfter != null
                  ? 0
                  : (neighbour < 0 ? position.clamp(0, l.names.length) : neighbour + 1),
              c.key);
        }
        l.values[c.key] = _copy(c.after);
      }
    } else {
      final box = container(c.path, list: false, make: !c.removed);
      if (box is! Map<String, Object?>) {
        conflicts.add((index: i, change: c, now: now));
        continue;
      }
      if (c.removed) {
        box.remove(c.key);
      } else {
        box[c.key] = _copy(c.after);
      }
    }
    if (c.depthAfter case final d?) trims.add((c.path, d));
    done++;
  }

  for (final o in patch.orders) {
    final l = named(o.path, make: false);
    if (l == null) continue;
    // Someone sorted the list again since: that order stays.
    final stay = o.before.toSet().intersection(o.after.toSet());
    final expected = [for (final k in o.before) if (stay.contains(k) && l.values.containsKey(k)) k];
    final current = [for (final k in l.names) if (stay.contains(k)) k];
    if (!sameContent(expected, current)) continue;
    final target = o.after.toSet();
    final behind = <String, List<String>>{};
    var last = '';
    for (final k in l.names) {
      if (target.contains(k)) {
        last = k;
      } else {
        (behind[last] ??= []).add(k);
      }
    }
    l.names = [
      ...?behind[''],
      for (final k in o.after)
        if (l.values.containsKey(k)) ...[k, ...?behind[k]],
    ];
  }
  for (final l in lists.values) {
    l.box
      ..clear()
      ..addAll([for (final k in l.names) l.values[k]]);
  }

  for (final (path, depth) in trims) {
    for (var n = path.length; n > depth; n--) {
      final parent = container(path.sublist(0, n - 1), list: false, make: false);
      if (parent is! Map) break;
      final v = parent[path[n - 1]];
      if ((v is Map && v.isEmpty) || (v is List && v.isEmpty)) {
        parent.remove(path[n - 1]);
      } else {
        break;
      }
    }
  }
  return PatchResult(out, conflicts, done);
}

/// What a patch knows of one name of a list: the content it expects there, and the one it leaves there.
typedef _Known = ({String name, String? expected, String? wanted});

class _Named {
  _Named(this.box, List<String> path, Patch patch) {
    final at = path.join('\u0000'), here = [...path, '*'];
    String? hash(Object? v) => identical(v, gone) ? null : contentHash(v, path: here);
    final known = <String, List<_Known>>{};
    // Untouched records first: of two equal ones the patch must not take the last that is left.
    for (final t in patch.twins) {
      if (t.path.join('\u0000') == at) (known[t.base] ??= []).add((name: t.name, expected: t.hash, wanted: null));
    }
    for (final c in patch.changes) {
      if (!c.inList || c.path.join('\u0000') != at) continue;
      (known[recordKey(c.added ? c.after : c.before)] ??= []).add((name: c.key, expected: hash(c.before), wanted: hash(c.after)));
    }
    names = _find(known, hash);
    values = {for (final (i, x) in box.indexed) names[i]: x};
  }

  /// Finds the records the patch speaks of. Since then others of the same moment may have come or gone, so the
  /// content decides first and the place only where nothing fits.
  List<String> _find(Map<String, List<_Known>> known, String? Function(Object?) hash) {
    final out = List<String?>.filled(box.length, null);
    for (final MapEntry(key: base, value: at) in _byBase(box).entries) {
      final left = [...?known[base]];
      if (left.isEmpty) continue;
      void take(bool Function(int i, _Known k) fits) {
        for (final i in at) {
          if (out[i] != null) continue;
          final k = left.where((k) => fits(i, k)).firstOrNull;
          if (k == null) continue;
          out[i] = k.name;
          left.remove(k);
        }
      }

      final hashes = {for (final i in at) i: hash(box[i])};
      take((i, k) => k.expected != null && k.expected == hashes[i]);
      take((i, k) => k.wanted != null && k.wanted == hashes[i]);
      take((i, k) => k.expected != null);
      // One id or one weighing of a moment is one record, so a new one in its place is the same one, changed.
      if (!base.startsWith('at:')) take((i, k) => true);
    }
    final used = {for (final n in out) ?n};
    final taken = {for (final l in known.values) for (final k in l) k.name};
    return [for (final (i, x) in box.indexed) out[i] ?? freeName(recordKey(x), used, avoid: taken)];
  }

  final List<Object?> box;
  late List<String> names;
  late final Map<String, Object?> values;
}

bool _same(Change c, Object? now, Object? want) {
  final a = identical(now, gone), b = identical(want, gone);
  final at = [...c.path, c.inList ? '*' : c.key];
  if (a && b) return true;
  if (a != b && (c.inList || emptyMattersAt(at))) return false;
  return sameContent(a ? null : now, b ? null : want, path: at);
}

Object? _copy(Object? v) => switch (v) {
      Map() => <String, dynamic>{for (final e in v.entries) '${e.key}': _copy(e.value)},
      List() => <dynamic>[for (final x in v) _copy(x)],
      _ => v,
    };
