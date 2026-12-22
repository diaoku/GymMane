/// Merges two copies of the app's saved state that grew from the same older copy.
library;

/// Marks a value that is not there, because null is a real value in the state.
const _gone = Object();

/// The workout in progress. Its keys belong together.
const liveKeys = {'live', 'liveStart', 'liveElapsed', 'livePaused'};

/// Maps with fixed fields: every field is merged on its own.
const _sections = {
  '',
  'profile',
  'nutrition',
  'nutrition.fast',
  'steps',
  'recovery',
  'health',
  'health.days',
  'detailedMuscles',
};

/// Maps keyed by id, date or weekday. The app leaves most of them out when they are empty, so a missing one is
/// an empty one.
const _tables = {
  'awards',
  'barKg',
  'bodyShare',
  'coachDays',
  'daysOff',
  'exDist',
  'exMode',
  'exRest',
  'exSecondary',
  'exUnits',
  'favorites',
  'goals',
  'holdStep',
  'levelSeen',
  'levelShown',
  'marks',
  'media',
  'muscleGoals',
  'notifSounds',
  'nutrition.planWeek',
  'nutrition.taken',
  'planExtras',
  'planMoves',
  'progress',
  'progressRules',
  'repHold',
  'stacks',
  'steps.days',
  'weeklyPlan',
};

/// Lists of names where the order or the exact content is the choice itself.
const _wholeLists = {'homeOrder', 'rotationIds'};

/// Three-way merge. [base] is the last copy both sides had.
///
/// Records are united by id or time. What one side deleted stays deleted unless the other side changed it, and a
/// change beats an untouched copy. For a record or setting changed on both sides the later one wins when the
/// records carry a time of change, otherwise [mine]; different fields of one record are joined. Unknown keys follow the same rules.
///
/// Without a [base] nothing can be told apart from a deletion, so everything is kept, and [theirs] wins where both
/// have a value, unless [preferMine] says otherwise. The open workout of [mine] is never replaced.
Map<String, dynamic> mergeState(Map<String, dynamic>? base, Map<String, dynamic> mine, Map<String, dynamic> theirs,
    {bool? preferMine}) {
  final m = _Merge(preferMine ?? base != null);
  final b = base ?? const <String, dynamic>{};
  Map<String, dynamic> rest(Map<String, dynamic> s) => {
        for (final e in s.entries)
          if (!liveKeys.contains(e.key)) e.key: e.value,
      };

  final out = m.section('', rest(b), rest(mine), rest(theirs));

  final live = mine['live'] != null
      ? mine
      : theirs['live'] != null && !(b['live'] != null && _sameWorkout(b['live'], theirs['live']))
          ? theirs
          : null;
  if (live != null) {
    for (final k in liveKeys) {
      if (live.containsKey(k)) out[k] = live[k];
    }
  }
  // Unchanged here it may be another device's, which has ended it since.
  if (mine['recoveryLive'] != null && !sameJson(mine['recoveryLive'], b['recoveryLive'])) out['recoveryLive'] = mine['recoveryLive'];
  if (mine['onboarded'] == true || theirs['onboarded'] == true) out['onboarded'] = true;
  _fixPlans(out, b, mine, theirs);
  return out;
}

/// [now] is what this app writes, [was] what it wrote right after it was given [given]. Adds the fields of [given]
/// that the app does not know and leaves out, and keeps given settings it did not take over. What the app changed or
/// deleted since stays that way.
Map<String, dynamic> keepUnknown(Map<String, dynamic> was, Map<String, dynamic> now, Map<String, dynamic> given) =>
    _keep('', was, now, given) as Map<String, dynamic>;

Object? _keep(String path, Object? was, Object? now, Object? given) {
  if (identical(now, given)) return now;
  if (now is Map && given is Map) {
    final table = _tables.contains(path), old = was is Map ? was : const {};
    final out = <String, dynamic>{};
    for (final e in now.entries) {
      final k = '${e.key}';
      out[k] = !given.containsKey(k) || (path.isEmpty && liveKeys.contains(k))
          ? e.value
          : _keep(path.isEmpty ? k : '$path.$k', old[k], e.value, given[k]);
    }
    // In a table a missing key is a record the app has dropped, not a field it does not know.
    if (!table) {
      for (final e in given.entries) {
        if (now.containsKey(e.key) || old.containsKey(e.key) || (path.isEmpty && liveKeys.contains(e.key))) continue;
        out['${e.key}'] = e.value;
      }
    }
    return out;
  }
  if (now is List && given is List && now.any((x) => x is Map)) {
    final w = _Merge._keyed(path, was is List ? was : const []);
    final g = _Merge._keyed(path, given);
    final keys = _Merge._keyed(path, now).keys.toList();
    // Of several records with one time only an unchanged one is surely the same.
    bool known(int i) {
      final k = keys[i];
      if (!g.containsKey(k) || k.startsWith('=')) return false;
      return k.startsWith('id:') || !g.containsKey('${k.split('#').first}#2') || sameJson(w[k], now[i]);
    }

    return [
      for (var i = 0; i < now.length; i++)
        if (known(i))
          _keep('$path.', w[keys[i]], now[i], g[keys[i]])
        else if (was is List && was.length == given.length && i < was.length && sameJson(was[i], now[i]))
          // Sets have no name of their own: the same one at the same place.
          _keep('$path.', was[i], now[i], given[i])
        else
          now[i],
    ];
  }
  final plain = now is! Map && now is! List && given is! Map && given is! List;
  final dot = path.lastIndexOf('.');
  final setting = _sections.contains(dot < 0 ? '' : path.substring(0, dot));
  return plain && setting && sameJson(was, now) ? given : now;
}

/// Same content, whatever the order of the keys. 60 and 60.0 are the same.
bool sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map) {
    if (b is! Map || a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !sameJson(e.value, b[e.key])) return false;
    }
    return true;
  }
  if (a is List) {
    if (b is! List || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// Like [sameJson], but an added empty field is no difference: another version of the app may write those.
bool _untouched(Object? a, Object? b) {
  if (a is Map && b is Map) {
    for (final k in {...a.keys, ...b.keys}) {
      if (_blank(a[k]) && _blank(b[k])) continue;
      if (!_untouched(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_untouched(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

bool _blank(Object? v) =>
    v == null || v == false || v == '' || v == 0 || (v is List && v.isEmpty) || (v is Map && v.isEmpty);

bool _sameWorkout(Object? a, Object? b) {
  List<Object?> shape(Object? w) => [
        if (w is Map) ...[
          w['r'],
          w['n'],
          for (final e in w['ex'] is List ? w['ex'] as List : const [])
            if (e is Map) e['id'],
        ],
      ];
  return sameJson(shape(a), shape(b));
}

class _Merge {
  _Merge(this.preferMine);

  final bool preferMine;

  Object? _pick(Object? m, Object? t) {
    if (m is Map && t is Map) {
      final a = _changedAt(m), b = _changedAt(t);
      if (a != null && b != null && a != b) return a.isAfter(b) ? m : t;
    }
    return preferMine ? m : t;
  }

  static DateTime? _changedAt(Map x) {
    for (final k in const ['updatedAt', 'editedAt', 'changedAt']) {
      final v = x[k];
      if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt(), isUtc: true);
      if (v is String) {
        final at = DateTime.tryParse(v);
        if (at != null) return at.toUtc();
      }
    }
    return null;
  }

  Map<String, dynamic> section(String path, Map b, Map m, Map t) {
    final out = <String, dynamic>{};
    for (final k in {...m.keys, ...t.keys}) {
      final v = _value(path.isEmpty ? '$k' : '$path.$k', _at(b, k), _at(m, k), _at(t, k));
      if (!identical(v, _gone)) out['$k'] = v;
    }
    return out;
  }

  static Object? _at(Map x, Object? k) => x.containsKey(k) ? x[k] : _gone;

  Object? _value(String path, Object? b, Object? m, Object? t) {
    if (sameJson(m, t)) return m;
    if (sameJson(b, m)) return t;
    if (sameJson(b, t)) return m;

    final missing = identical(m, _gone) || identical(t, _gone);
    final there = identical(m, _gone) ? t : m;
    if (missing) {
      if (!identical(b, _gone) && _untouched(b, there)) return _gone;
      final grouped = there is List || _tables.contains(path) || _sections.contains(path);
      if (!grouped || (there is List && _whole(path, there))) return there;
    }

    if ((m is Map || t is Map) && (m is Map || identical(m, _gone)) && (t is Map || identical(t, _gone))) {
      final bm = b is Map ? b : const {}, mm = m is Map ? m : const {}, tm = t is Map ? t : const {};
      if (_isRecord(path)) return _pick(m, t);
      final out = section(path, bm, mm, tm);
      return missing && out.isEmpty ? _gone : out;
    }
    if ((m is List || t is List) && (m is List || identical(m, _gone)) && (t is List || identical(t, _gone))) {
      final bl = b is List ? b : const [], ml = m is List ? m : const [], tl = t is List ? t : const [];
      if (_whole(path, [...bl, ...ml, ...tl])) return _pick(m, t);
      final out = _list(path, bl, ml, tl);
      return missing && out.isEmpty ? _gone : out;
    }
    return missing ? there : _pick(m, t);
  }

  /// Everything below a table, and the few fixed groups that only make sense together, is one record.
  static bool _isRecord(String path) {
    if (_sections.contains(path) || _tables.contains(path)) return false;
    if (const {'nutrition.goals', 'nutrition.rest', 'nutrition.ramadan', 'recoveryLive'}.contains(path)) return true;
    final dot = path.lastIndexOf('.');
    return dot >= 0 && !_sections.contains(path.substring(0, dot));
  }

  static bool _whole(String path, List all) {
    if (_wholeLists.contains(path)) return true;
    if (all.any((x) => x is! String && x is! Map)) return true;
    final dot = path.lastIndexOf('.');
    if (dot < 0) return false;
    final parent = path.substring(0, dot);
    return parent != 'nutrition.taken' && !_sections.contains(parent);
  }

  List<Object?> _list(String path, List b, List m, List t) {
    final bk = _keyed(path, b), mk = _keyed(path, m), tk = _keyed(path, t);
    final kept = <String, Object?>{};
    final beside = <String, Object?>{};
    for (final k in {...mk.keys, ...tk.keys}) {
      final bv = _at(bk, k), mv = _at(mk, k), tv = _at(tk, k);
      if (identical(bv, _gone) && mv is Map && tv is Map && !k.startsWith('id:') && _strangers(mv, tv)) {
        kept[k] = mv;
        beside[k] = tv;
        continue;
      }
      final v = _record(path, bv, mv, tv);
      if (!identical(v, _gone)) kept[k] = v;
    }
    final out = [
      for (final k in _order(bk.keys.toList(), mk.keys.toList(), tk.keys.toList())) ...[
        if (kept.containsKey(k)) kept[k],
        if (beside.containsKey(k)) beside[k],
      ],
    ];
    return _byTime(out, m, t);
  }

  /// Two new records that only share their time, such as water of a past day, which the app always puts at noon.
  static bool _strangers(Map m, Map t) {
    if (sameJson(m, t)) return false;
    if (m['ex'] is List && t['ex'] is List) {
      Set<Object?> moves(Map s) => {for (final e in s['ex'] as List) if (e is Map) e['id']};
      final a = moves(m), b = moves(t);
      return a.isNotEmpty && b.isNotEmpty && a.intersection(b).isEmpty;
    }
    // A real time names one record; two values are then an edit.
    if (!'${m['at'] ?? m['d']}'.contains('T12:00:00.000')) return false;
    return !m.entries.any((e) => !const {'d', 'at', 's'}.contains(e.key) && !_blank(e.value) && sameJson(e.value, t[e.key]));
  }

  /// In a routine a superset means "together with the next one", so order, sets and chains belong together.
  static const _routineBody = {'ex', 'c', 'j', 's', 'p', 'lad'};

  /// Both sides changed one record. Different fields do not get in each other's way.
  Object? _both(String path, Map b, Map m, Map t) {
    Set<Object?> changed(Map x) => {
          for (final k in {...b.keys, ...x.keys})
            if (!sameJson(_at(b, k), _at(x, k))) k,
        };
    final cm = changed(m), ct = changed(t);
    final winner = _pick(m, t) as Map;
    final oneBody = path == 'routines' && cm.any(_routineBody.contains) && ct.any(_routineBody.contains);
    final out = <String, dynamic>{};
    for (final k in {...m.keys, ...t.keys}) {
      final bv = _at(b, k), mv = _at(m, k), tv = _at(t, k);
      final Object? v;
      if (oneBody && _routineBody.contains(k)) {
        v = _at(winner, k);
      } else if (!ct.contains(k)) {
        v = mv;
      } else if (!cm.contains(k)) {
        v = tv;
      } else if (_named(bv) && _named(mv) && _named(tv)) {
        v = _list('$path.$k', bv as List, mv as List, tv as List);
      } else {
        v = _at(winner, k);
      }
      if (!identical(v, _gone)) out['$k'] = v;
    }
    return out;
  }

  static bool _named(Object? v) => v is List && v.isNotEmpty && v.every((x) => x is Map && x['id'] is String);

  Object? _record(String path, Object? b, Object? m, Object? t) {
    if (sameJson(m, t)) return m;
    if (sameJson(b, m)) return t;
    if (sameJson(b, t)) return m;
    if (identical(m, _gone)) return _untouched(b, t) ? _gone : t;
    if (identical(t, _gone)) return _untouched(b, m) ? _gone : m;
    return b is Map && m is Map && t is Map ? _both(path, b, m, t) : _pick(m, t);
  }

  static Map<String, Object?> _keyed(String path, List items) {
    final out = <String, Object?>{};
    for (final x in items) {
      final key = _keyOf(path, x);
      var k = key;
      // Two records of the same moment are two records.
      for (var n = 2; out.containsKey(k); n++) {
        k = '$key#$n';
      }
      out[k] = x;
    }
    return out;
  }

  static String _keyOf(String path, Object? x) {
    if (x is! Map) return '=$x';
    String? text(String k) => switch (x[k]) { final String v when v.isNotEmpty => v, _ => null };
    final id = x['id'];
    if (id is num) return 'id:$id';
    if (text('id') case final v?) return 'id:$v';
    if (text('i') case final v?) return 'id:$v';
    // All photos of one workout carry its time.
    if (path == 'moments') {
      if (text('f') case final v?) return 'f:$v';
    }
    if (text('d') case final v?) return 'd:$v|${x['k'] ?? ''}';
    if (text('at') case final v?) return 'at:$v';
    if (path == 'nutrition.fast.log') {
      if (text('s') case final v?) return 's:$v';
    }
    return '=${_flat(x)}';
  }

  static String _flat(Object? v) {
    if (v is Map) {
      final keys = [for (final k in v.keys) '$k']..sort();
      return '{${[for (final k in keys) '$k:${_flat(v[k])}'].join(',')}}';
    }
    if (v is List) return '[${v.map(_flat).join(',')}]';
    return v is num && v == v.roundToDouble() ? '${v.round()}' : '$v';
  }

  /// The order of the side that moved things; what only the other side has goes behind its old neighbour.
  List<String> _order(List<String> b, List<String> m, List<String> t) {
    final moved = _moved(b, m) || (!_moved(b, t) && preferMine);
    final main = moved ? m : t, other = moved ? t : m;
    final has = main.toSet();
    final behind = <String, List<String>>{};
    var last = '';
    for (final k in other) {
      if (has.contains(k)) {
        last = k;
      } else {
        (behind[last] ??= []).add(k);
      }
    }
    return [
      ...?behind[''],
      for (final k in main) ...[k, ...?behind[k]],
    ];
  }

  static bool _moved(List<String> from, List<String> to) {
    final both = from.toSet().intersection(to.toSet());
    final a = [for (final k in from) if (both.contains(k)) k];
    final b = [for (final k in to) if (both.contains(k)) k];
    return !sameJson(a, b);
  }

  /// Keeps a list in time order when both sides had it that way.
  static List<Object?> _byTime(List<Object?> out, List m, List t) {
    for (final field in const ['d', 'at', 's']) {
      String? time(Object? x) => x is Map && x[field] is String ? x[field] as String : null;
      if (out.isEmpty || out.any((x) => DateTime.tryParse(time(x) ?? '') == null)) continue;
      bool sorted(List l, int sign) {
        for (var i = 1; i < l.length; i++) {
          if ((time(l[i - 1]) ?? '').compareTo(time(l[i]) ?? '') * sign > 0) return false;
        }
        return true;
      }

      final sign = sorted(m, 1) && sorted(t, 1) ? 1 : (sorted(m, -1) && sorted(t, -1) ? -1 : 0);
      if (sign == 0) return out;
      final at = [for (var i = 0; i < out.length; i++) i]
        ..sort((x, y) {
          final c = time(out[x])!.compareTo(time(out[y])!) * sign;
          return c != 0 ? c : x - y;
        });
      return [for (final i in at) out[i]];
    }
    return out;
  }
}

/// A routine deleted on one side can still be in the other side's plan: planned anew brings it back, an old
/// mention is dropped.
void _fixPlans(Map<String, dynamic> out, Map b, Map mine, Map theirs) {
  Map<Object?, Object?> routines(Map s) => {
        for (final r in s['routines'] is List ? s['routines'] as List : const [])
          if (r is Map) r['id']: r,
      };
  final now = routines(out);
  final lost = {...routines(theirs), ...routines(mine), ...routines(b)}..removeWhere((id, _) => now.containsKey(id));
  if (lost.isEmpty) return;
  final was = routines(b);
  final back = <Object?>{};

  bool planned(Object? before, Object? id) => before is List ? before.contains(id) : before == id;

  for (final table in const ['weeklyPlan', 'planExtras', 'planMoves', 'coachDays']) {
    final days = out[table];
    if (days is! Map) continue;
    final old = b[table];
    final next = <String, dynamic>{};
    for (final e in days.entries) {
      final before = old is Map ? old[e.key] : null;
      final v = e.value;
      bool stays(Object? id) {
        if (!lost.containsKey(id)) return true;
        if (was.containsKey(id) && planned(before, id)) return false;
        back.add(id);
        return true;
      }

      if (v is List) {
        next['${e.key}'] = [for (final id in v) if (stays(id)) id];
      } else if (stays(v)) {
        next['${e.key}'] = v;
      }
    }
    out[table] = next;
  }
  if (back.isNotEmpty) {
    out['routines'] = [...(out['routines'] as List? ?? const []), for (final id in back) lost[id]];
  }
}
