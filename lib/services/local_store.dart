import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/workout.dart';
import 'server/server_link.dart';

class Store {
  Store._();
  static final Store instance = Store._();

  static const _key = 'gymmane_v1';
  SharedPreferences? _prefs;

  Future<void> init() async {
    final person = ServerLink.person;
    if (_prefs == null && person != null) SharedPreferences.setPrefix('flutter.$person.');
    _prefs ??= await SharedPreferences.getInstance();
    if (kIsWeb) await ServerLink.instance.connect(_prefs!, legacy: _prefs!.getString(_key));
  }

  Map<String, dynamic> load() {
    final link = ServerLink.instance;
    return decodeState(link.keeps ? link.takeStart() : _prefs?.getString(_key));
  }

  /// Whether the state goes through [ServerLink], which then has to know what the app made of it: see [adopted].
  bool get linked => ServerLink.instance.keeps;

  /// The app has taken the state it was given; [data] is that state as the app writes it.
  void adopted(Map<String, dynamic> data, {Map<String, String> raw = const {}}) =>
      ServerLink.instance.adopted(_text(data, raw), data);

  static Map<String, dynamic> decodeState(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  String? note(String key) => _prefs?.getString('gm_$key');

  void setNote(String key, String value) => _prefs?.setString('gm_$key', value);

  Future<void> save(Map<String, dynamic> data, {Map<String, String> raw = const {}}) async {
    try {
      final text = _text(data, raw);
      final link = ServerLink.instance;
      if (link.keeps) {
        link.save(text, data.keys);
        return;
      }
      await _prefs?.setString(_key, text);
    } catch (e) {
      debugPrint('Store.save failed: $e');
    }
  }

  static String _text(Map<String, dynamic> data, Map<String, String> raw) {
    var text = encode(data);
    for (final e in raw.entries) {
      text = text.replaceFirst(jsonEncode(rawMark(e.key)), e.value);
    }
    return text;
  }

  static String rawMark(String tag) => '\u0000$tag\u0000';

  static String encode(Object? data) {
    try {
      return jsonEncode(data);
    } on JsonUnsupportedObjectError {
      return jsonEncode(finite(data));
    }
  }

  static Object? finite(Object? v) => switch (v) {
        double d when !d.isFinite => 0.0,
        Map m => {for (final e in m.entries) '${e.key}': finite(e.value)},
        List l => [for (final x in l) finite(x)],
        _ => v,
      };

  String exportJson(Map<String, dynamic> data) =>
      const JsonEncoder.withIndent('  ').convert(finite(data));

  String exportCsv(List<LoggedSession> sessions) {
    final rows = StringBuffer(
        'date,exercise,muscle,set,reps,weight_kg,volume_kg,est_1rm_kg,distance_km,duration_s,set_type,rpe,rir,note\n');
    final ordered = [...sessions]..sort((a, b) => a.date.compareTo(b.date));
    for (final s in ordered) {
      final day = s.date.toIso8601String().split('T').first;
      for (final e in s.exercises) {
        for (var i = 0; i < e.sets.length; i++) {
          final st = e.sets[i];
          rows.writeln([
            day,
            _csv(e.name),
            e.primary,
            i + 1,
            st.reps,
            _num(st.weight),
            _num(st.volume),
            _num(st.oneRm),
            st.km == null ? '' : _num(st.km!),
            st.sec ?? '',
            st.kind.name,
            st.rpe == null ? '' : _num(st.rpe!),
            st.rir == null ? '' : _num(st.rir!),
            _csv(st.note),
          ].join(','));
        }
      }
    }
    return rows.toString();
  }

  static String _csv(String v) =>
      v.contains(RegExp('[",\n]')) ? '"${v.replaceAll('"', '""')}"' : v;

  static String _num(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  Map<String, dynamic>? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
