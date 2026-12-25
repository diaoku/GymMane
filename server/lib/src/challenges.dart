import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'app_data.dart';
import 'serial.dart';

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

  final _writes = Serial();

  /// The file was there but could not be read. It is put aside before anything is written over it.
  bool _damaged = false;

  Future<void> open() async {
    list = [];
    _damaged = false;
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    try {
      list = [for (final c in jsonDecode(utf8.decode(bytes)) as List) if (c is Map<String, Object?>) c];
    } catch (_) {
      _damaged = true;
    }
  }

  /// One change after the other, on a copy: what could not be saved is not shown either.
  Future<T> _change<T>(T Function(List<Map<String, Object?>> next) edit) => _writes.run(() async {
        final next = [for (final c in list) {...c}];
        final result = edit(next);
        if (_damaged) await file.copy('${file.path}.broken-${DateTime.now().millisecondsSinceEpoch}');
        await writeWhole(file, jsonEncode(next));
        _damaged = false;
        list = next;
        return result;
      });

  static final _r = Random.secure();

  Future<Map<String, Object?>> create(Map<String, Object?> body, String by) {
    num? number(String k) => body[k] is num && (body[k] as num).isFinite ? body[k] as num : null;
    final kind = kinds.containsKey(body['kind']) ? body['kind'] as String : 'workouts';
    final days = (number('days') ?? 30).toInt().clamp(3, 120);
    final start = DateTime.tryParse('${body['start'] ?? ''}') ?? DateTime.now();
    final title = '${body['title'] ?? ''}'.trim();
    final c = <String, Object?>{
      'id': '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_r.nextInt(1 << 20).toRadixString(36)}',
      'title': title.isEmpty ? '${kinds[kind]!.$1} · $days روز' : title,
      'kind': kind,
      'target': number('target') ?? (kind == 'water' ? 3 : kind == 'steps' ? 10000 : kind == 'protein' ? 150 : kind == 'sleep' ? 7 : 1),
      'start': dayKey(start),
      'days': days,
      'by': by,
      'members': [by],
    };
    return _change((next) {
      next.add(c);
      return c;
    });
  }

  Future<void> join(String id, String who, {bool leave = false}) async {
    if (!list.any((x) => x['id'] == id)) return;
    await _change((next) {
      final c = next.where((x) => x['id'] == id).firstOrNull;
      if (c == null) return;
      final members = membersOf(c);
      if (leave) {
        members.remove(who);
      } else if (!members.contains(who)) {
        members.add(who);
      }
      c['members'] = members;
      if (members.isEmpty) next.remove(c);
    });
  }

  static List<String> membersOf(Map c) => [for (final m in (c['members'] as List?) ?? const []) '$m'];

  /// Whether [day] counts as done for this challenge, from one member's app state, check-ins and habits.
  static bool dayDone(Map c, DateTime day, Map<String, dynamic> state, List<Object?> checkins, Map habits) =>
      dayResult(c, day, state, checkins, habits) ?? false;

  /// Like [dayDone], or null when nothing was logged that could tell: such a day is open, not done.
  static bool? dayResult(Map c, DateTime day, Map<String, dynamic> state, List<Object?> checkins, Map habits) {
    final key = dayKey(day);
    final target = ((c['target'] as num?) ?? 1).toDouble();
    Map? checkinOn(String date) => checkins.whereType<Map>().where((x) => x['date'] == date).firstOrNull;
    final checkin = checkinOn(key);
    final days = habits['days'], logged = days is Map ? days[key] : null;
    final hd = logged is Map ? logged : const {};
    bool sameDay(Object? iso) => appDayKey(iso, state) == key;
    final n = state['nutrition'] is Map ? state['nutrition'] as Map : const {};
    Iterable<Map> entries(String list) => (n[list] is List ? n[list] as List : const []).whereType<Map>().where((e) => sameDay(e['at']));
    double number(Object? v, [double or = 0]) => v is num ? v.toDouble() : or;
    bool? none(Object? count) => count is num ? count == 0 && day.isBefore(DateTime.now()) : null;
    switch (c['kind']) {
      case 'workouts':
        final sessions = state['sessions'];
        return (sessions is List ? sessions : const []).whereType<Map>().where((s) => sessionDayKey(s, state) == key).length >= target;
      case 'checkins':
        return checkin != null;
      case 'water':
        final water = entries('water'), food = entries('log');
        if (water.isEmpty && food.isEmpty) return null;
        var ml = 0.0;
        for (final w in water) {
          ml += number(w['ml']);
        }
        for (final e in food) {
          ml += entryWaterMl(e);
        }
        return ml >= target * 1000;
      case 'steps':
        // The check-in asks for yesterday's steps.
        final steps = checkinOn(dayKey(DateTime(day.year, day.month, day.day + 1)))?['steps'];
        return steps is num ? steps >= target : null;
      case 'smokefree':
        return none(hd['cig']);
      case 'protein':
        final food = entries('log');
        if (food.isEmpty) return null;
        var p = 0.0;
        for (final e in food) {
          final m = e['m'];
          p += number(m is Map ? m['p'] : null) * number(e['x'], 1);
        }
        return p >= target;
      case 'nosugar':
        return none(hd['sugar']);
      case 'sleep':
        final hours = checkin?['sleepH'];
        return hours is num ? hours >= target : null;
    }
    return false;
  }
}
