import 'package:coach_core/coach_core.dart' show countLoggedSets;

import '../app_data.dart';
import 'coach_store.dart';
import 'prompts.dart' show primaryMuscles;

/// What one person lets the others see (in `coach/settings.json`). Everything is off until they switch it on.
///
/// Training partners are pairs: each side keeps its own answer about the other, and only two yes make a pair.
class Sharing {
  const Sharing(this.raw);

  final Map<String, Object?> raw;

  /// An older version had one switch for everything. Whoever had it on stays on the board, with training only.
  bool get board => raw['board'] is bool ? raw['board'] == true : raw['sharePartner'] == true;

  bool get bodyFat => raw['shareBodyFat'] == true;

  bool get weightChange => raw['shareWeightChange'] == true;

  /// `{typed, to, on}`: what the person wrote, the web name it belonged to at that moment (or null), and yes or no.
  List<Map<String, Object?>> get partners =>
      [for (final p in raw['partners'] is List ? raw['partners'] as List : const []) if (p is Map<String, Object?>) p];

  bool agreesWith(String name) => partners.any((p) => p['to'] == name && p['on'] == true);

  bool answered(String name) => partners.any((p) => p['to'] == name);

  /// Open and agreed ones together, so that nobody writes down the whole server.
  static const maxPartners = 10;

  /// Changes the switches of [raw] that are in [body]. Values of another type change nothing.
  static void change(Map<String, Object?> raw, Map<String, Object?> body) {
    final board = body['board'] ?? body['sharePartner'];
    if (board is bool) {
      raw['board'] = board;
      raw.remove('sharePartner');
    }
    if (body['bodyFat'] is bool) raw['shareBodyFat'] = body['bodyFat'];
    if (body['weightChange'] is bool) raw['shareWeightChange'] = body['weightChange'];
  }

  /// Notes a yes or no about [typed], who is [to] when somebody of this name exists. Nothing shows which it was.
  /// False when there is no room for another one.
  static bool setPartner(Map<String, Object?> raw, String typed, String? to, {required bool on}) {
    bool same(Map<String, Object?> p) => nameKey(p['typed']) == nameKey(typed) || (to != null && p['to'] == to);
    final all = Sharing(raw).partners;
    // Typed again while the other one cannot be found: it stays the person it was.
    if (on) to ??= all.where((p) => same(p) && p['on'] == true).firstOrNull?['to'] as String?;
    final gone = {for (final p in all) if (same(p)) p['to']}..remove(null);
    final rest = [for (final p in all) if (!same(p)) p];
    if (on) {
      if (rest.where((p) => p['on'] == true).length >= maxPartners) return false;
      rest.add({'typed': typed, 'to': to, 'on': true});
    } else {
      // The no is kept, so that the other side's question is not shown again.
      for (final name in {...gone, ?to}) {
        rest.add({'typed': '', 'to': name, 'on': false});
      }
    }
    raw['partners'] = rest;
    return true;
  }

  /// [row] without what is not switched on.
  Map<String, Object?> visible(Map<String, Object?> row) => Map.of(row)
    ..removeWhere((k, _) => (k == 'bodyFat' && !bodyFat) || (k == 'weightChange30' && !weightChange));
}

/// The numbers other people may see of one person: training, and a body value only when it is switched on. Never food,
/// health, smoking, notes, day status or chat. Every value that leaves for another person is listed here.
Future<Map<String, Object?>> boardRow({
  required String name,
  required Sharing sharing,
  required CoachStore store,
  required Map<String, dynamic> state,
  DateTime? at,
}) async {
  final now = at ?? DateTime.now();
  final day7 = now.subtract(const Duration(days: 7)), day30 = now.subtract(const Duration(days: 30));
  DateTime? date(Object? v) => DateTime.tryParse('$v')?.toLocal();
  List<Object?> list(Object? v) => v is List ? v : const [];
  final sessions = list(state['sessions']).whereType<Map>().toList();
  final row = <String, Object?>{
    'name': name,
    'adherence': await _adherence(store, state, sessions, now),
    'sessions7': sessions.where((s) => date(s['d'])?.isAfter(day7) ?? false).length,
  };

  final best = <String, double>{}, bestNew = <String, double>{};
  for (final s in sessions) {
    final d = date(s['d']);
    if (d == null) continue;
    for (final e in list(s['ex']).whereType<Map>()) {
      final sets = list(e['s']);
      final counts = countLoggedSets(sets, smallSession: s['sm'] == true);
      for (final (i, set) in sets.indexed) {
        if (set is! Map || !counts[i].records) continue;
        final r = set['r'], w = set['w'];
        if (r is! num || w is! num || r <= 0 || w <= 0 || r > 15) continue;
        final e1 = w * (1 + r / 30), key = '${e['id'] ?? e['n']}';
        final target = d.isAfter(day30) ? bestNew : best;
        if (e1 > (target[key] ?? 0)) target[key] = e1;
      }
    }
  }
  row['prs30'] = bestNew.entries.where((e) => best.containsKey(e.key) && e.value > best[e.key]!).length;

  if (sharing.bodyFat) {
    final reports = list((await store.readMap('reports'))['body']).whereType<Map>();
    final v = reports.lastOrNull?['body_fat_pct'];
    row['bodyFat'] = v is num ? v : null;
  }
  if (sharing.weightChange) {
    final weights = [
      for (final b in list(state['bodyweight']).whereType<Map>())
        if (date(b['d']) case final d? when b['kg'] is num && d.isAfter(day30)) (d, (b['kg'] as num).toDouble()),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    row['weightChange30'] =
        weights.length < 2 ? null : double.parse((weights.last.$2 - weights.first.$2).toStringAsFixed(1));
  }
  return row;
}

/// Workouts done of those planned in the last seven days, in percent; null when none was planned. Days off, sick,
/// injured or travelling are left out, and nothing in the answer says so.
Future<int?> _adherence(CoachStore store, Map<String, dynamic> state, List<Map> sessions, DateTime now) async {
  final plans = await store.readMap('plans');
  final off = dayRecordsOf(state);
  final history = plans['history'];
  final weeks = <(String, Object?)>[
    for (final h in history is List ? history : const [])
      if (h is Map) (appDayKey(h['at'], state) ?? '', h['week']),
    (appDayKey(plans['weekAt'], state) ?? '', plans['week']),
  ];
  var planned = 0, done = 0;
  for (var back = 0; back < 7; back++) {
    final date = DateTime(now.year, now.month, now.day - back), day = dayKey(date);
    final trained = sessions.where((s) => sessionDayKey(s, state) == day).length;
    done += trained;
    if (!ruleOnDay(off, day).countsForBoard) continue;
    final week = weeks.where((w) => w.$1.compareTo(day) <= 0).lastOrNull?.$2;
    final days = week is Map && week['days'] is List ? week['days'] as List : const [];
    final n = days.whereType<Map>().where((d) => d['weekday'] == date.weekday && d['type'] != 'rest').length;
    // Today is not over: what is still planned for it is not missing.
    planned += back == 0 && trained < n ? trained : n;
  }
  return planned == 0 ? null : (done / planned * 100).clamp(0, 100).round();
}

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _types = {'strength', 'cardio', 'corrective', 'mixed', 'rest'};

/// The week of a training partner for the other one's week plan: day, kind of session and muscles, all from fixed
/// lists. A title or any other free text never gets through.
String partnerWeek(Object? week) {
  final days = week is Map ? week['days'] : null;
  final out = <String>[];
  for (final d in days is List ? days : const []) {
    if (d is! Map) continue;
    final weekday = d['weekday'];
    if (weekday is! num || weekday != weekday.round() || weekday < 1 || weekday > 7 || !_types.contains(d['type'])) continue;
    final moves = d['exercises'];
    final used = {for (final e in moves is List ? moves : const []) if (e is Map) e['muscle']};
    final muscles = primaryMuscles.where(used.contains).join(', ');
    out.add('${_weekdays[weekday.toInt() - 1]} ${d['type']}${muscles.isEmpty ? '' : ' ($muscles)'}');
  }
  return out.join(' · ');
}

