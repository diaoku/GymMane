import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'numbers.dart';

/// Places of the app state where an empty value says something else than a missing one. An empty day of
/// `planMoves` is a rest day, a missing one the normal week. `*` stands for one key or any list element.
const emptyMatters = {
  'planMoves.*',
  'coachDays.*',
  'exSecondary.*',
  'nutrition.trackers',
  'nutrition.trkKnown',
  'nutrition.shakes',
  'detailedMuscles.assignments.*.targets',
};

final _emptyMatters = [for (final p in emptyMatters) p.split('.')];

bool emptyMattersAt(List<String> path) => _emptyMatters.any((p) {
      if (p.length != path.length) return false;
      for (var i = 0; i < p.length; i++) {
        if (p[i] != '*' && p[i] != path[i]) return false;
      }
      return true;
    });

const _none = Object();

/// One text for equal content: sorted keys, 5.0 as 5, and empty fields left out except at [emptyMatters].
/// `false` and `0` are values. [path] is where [v] sits in the app state.
String canonicalJson(Object? v, {List<String> path = const []}) {
  final out = StringBuffer();
  final x = _slim(v, path);
  _write(identical(x, _none) ? null : x, out);
  return out.toString();
}

bool sameContent(Object? a, Object? b, {List<String> path = const []}) =>
    identical(a, b) || canonicalJson(a, path: path) == canonicalJson(b, path: path);

/// Short fingerprint of the content, the same in app and server.
String contentHash(Object? v, {List<String> path = const []}) =>
    sha256.convert(utf8.encode(canonicalJson(v, path: path))).toString().substring(0, 20);

Object? _slim(Object? v, List<String> path) {
  if (v == null) return _none;
  if (v is bool || v is num) return v;
  if (v is String) return v.isEmpty ? _none : v;
  if (v is Map) {
    final out = <String, Object?>{};
    for (final e in v.entries) {
      final x = _slim(e.value, [...path, '${e.key}']);
      if (!identical(x, _none)) out['${e.key}'] = x;
    }
    return out.isEmpty && !emptyMattersAt(path) ? _none : out;
  }
  if (v is List) {
    if (v.isEmpty && !emptyMattersAt(path)) return _none;
    // Elements are never dropped: their position means something.
    return [
      for (final e in v)
        switch (_slim(e, [...path, '*'])) { final x when !identical(x, _none) => x, _ => e is num || e is bool ? e : null },
    ];
  }
  throw ArgumentError.value(v, 'v', 'not JSON');
}

void _write(Object? v, StringBuffer out) {
  switch (v) {
    case null:
      out.write('null');
    case bool():
      out.write(v ? 'true' : 'false');
    case num():
      out.write(numText(v));
    case String():
      out.write(jsonEncode(v));
    case Map():
      final keys = [for (final k in v.keys) '$k']..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out
          ..write(jsonEncode(keys[i]))
          ..write(':');
        _write(v[keys[i]], out);
      }
      out.write('}');
    case List():
      out.write('[');
      for (var i = 0; i < v.length; i++) {
        if (i > 0) out.write(',');
        _write(v[i], out);
      }
      out.write(']');
    default:
      throw ArgumentError.value(v, 'v', 'not JSON');
  }
}
