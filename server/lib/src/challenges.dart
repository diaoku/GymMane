import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'app_data.dart';

/// Group challenges between members (no group shopping or purchases): everyone joins on their own.
class Challenges {
  Challenges(String dataDir) : file = File('$dataDir${Platform.pathSeparator}challenges.json');

  final File file;
  List<Map<String, Object?>> list = [];

  /// kind → (Persian label, unit, how a day counts as done).
  static const kinds = {
    'workouts': ('جلسه‌ی تمرین', 'جلسه در روز', 'at least the target number of workouts logged that day'),
    'checkins': ('چک‌این روزانه', 'روز', 'a check-in that day'),
    'water': ('آب', 'لیتر در روز', 'water logged that day at least the target in liters'),
    'steps': ('قدم', 'قدم در روز', "steps of that day, typed in the next day's check-in, at least the target"),
    'smokefree': ('بدون سیگار', 'روز', 'zero cigarettes logged that day'),
    'protein': ('پروتئین', 'گرم در روز', 'protein logged that day at least the target in grams'),
    'nosugar': ('بدون شیرینی', 'روز', 'zero sweets logged that day'),
    'sleep': ('خواب کافی', 'ساعت در شب', 'sleep hours in the check-in at least the target'),
  };

  Future<void> open() async {
    if (!await file.exists()) return;
    try {
      list = [for (final c in jsonDecode(await file.readAsString()) as List) if (c is Map<String, Object?>) c];
    } catch (_) {}
  }

  Future<void> save() async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(list), flush: true);
    await tmp.rename(file.path);
  }

  static final _r = Random.secure();

  Future<Map<String, Object?>> create(Map<String, Object?> body, String by) async {
    final kind = kinds.containsKey(body['kind']) ? body['kind'] as String : 'workouts';
    final days = ((body['days'] as num?) ?? 30).toInt().clamp(3, 120);
    final start = DateTime.tryParse('${body['start'] ?? ''}') ?? DateTime.now();
    final c = <String, Object?>{
      'id': '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_r.nextInt(1 << 20).toRadixString(36)}',
      'title': '${body['title'] ?? ''}'.trim().isEmpty ? '${kinds[kind]!.$1} · $days روز' : '${body['title']}'.trim(),
      'kind': kind,
      'target': (body['target'] as num?) ?? (kind == 'water' ? 3 : kind == 'steps' ? 10000 : kind == 'protein' ? 150 : kind == 'sleep' ? 7 : 1),
      'start': start.toIso8601String().substring(0, 10),
      'days': days,
      'by': by,
      'members': [by],
    };
    list.add(c);
    await save();
    return c;
  }

  Future<void> join(String id, String who, {bool leave = false}) async {
    final c = list.where((x) => x['id'] == id).firstOrNull;
    if (c == null) return;
    final members = [for (final m in (c['members'] as List?) ?? const []) '$m'];
    if (leave) {
      members.remove(who);
    } else if (!members.contains(who)) {
      members.add(who);
    }
    c['members'] = members;
    if (members.isEmpty) list.remove(c);
    await save();
  }

  /// Whether [day] counts as done for this challenge, from one member's app state, check-ins and habits.
  static bool dayDone(Map c, DateTime day, Map<String, dynamic> state, List<Object?> checkins, Map habits) {
    final key = dayKey(day);
    final target = ((c['target'] as num?) ?? 1).toDouble();
    Map? checkinOn(String date) => checkins.whereType<Map>().where((x) => x['date'] == date).firstOrNull;
    final checkin = checkinOn(key);
    final hd = (((habits['days'] as Map?) ?? const {})[key] as Map?) ?? const {};
    bool sameDay(Object? iso) => appDayKey(iso, state) == key;
    final n = state['nutrition'] is Map ? state['nutrition'] as Map : const {};
    switch (c['kind']) {
      case 'workouts':
        return ((state['sessions'] as List?) ?? const []).whereType<Map>().where((s) => sessionDayKey(s, state) == key).length >= target;
      case 'checkins':
        return checkin != null;
      case 'water':
        var ml = 0.0;
        for (final w in (n['water'] as List?) ?? const []) {
          if (w is Map && sameDay(w['at'])) ml += ((w['ml'] as num?) ?? 0).toDouble();
        }
        for (final e in (n['log'] as List?) ?? const []) {
          if (e is Map && sameDay(e['at'])) ml += entryWaterMl(e);
        }
        return ml >= target * 1000;
      case 'steps':
        // The check-in asks for yesterday's steps.
        final next = checkinOn(dayKey(DateTime(day.year, day.month, day.day + 1)));
        return ((next?['steps'] as num?) ?? 0) >= target;
      case 'smokefree':
        return day.isBefore(DateTime.now()) && ((hd['cig'] as num?) ?? 0) == 0;
      case 'protein':
        var p = 0.0;
        for (final e in (n['log'] as List?) ?? const []) {
          if (e is Map && sameDay(e['at'])) p += (((e['m'] as Map?)?['p'] as num?) ?? 0) * ((e['x'] as num?) ?? 1);
        }
        return p >= target;
      case 'nosugar':
        return day.isBefore(DateTime.now()) && ((hd['sugar'] as num?) ?? 0) == 0;
      case 'sleep':
        return ((checkin?['sleepH'] as num?) ?? 0) >= target;
    }
    return false;
  }
}
