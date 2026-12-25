import 'dart:convert';
import 'dart:math';

import 'package:gymmane_mcp/gymmane_mcp.dart' show TrainingLog;

import '../app_data.dart';

String oneLine(Object? v, int max) {
  final s = '${v ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > max ? s.substring(0, max) : s;
}

/// One line of a lab sheet. It was read from a photo and is part of every later question to the model, so no field
/// has room for a sentence.
Map<String, Object?> labValue(Map v) => {
      'name': oneLine(v['name'], 40),
      'value': v['value'] is num ? v['value'] : oneLine(v['value'], 12),
      'unit': oneLine(v['unit'], 20),
      'range': oneLine(v['range'], 40),
      'flag': const {'low', 'normal', 'high', 'unknown'}.contains(v['flag']) ? v['flag'] : '',
    };

/// Builds the "today" part of the prompt from the app state and the coach documents.
/// This part changes every call, so it goes in the user message, after the cached prefix.
class CoachContext {
  CoachContext({
    required this.state,
    required this.checkins,
    required this.health,
    required this.plans,
    this.habits = const {},
    this.tests = const [],
    this.partnerNote = '',
    DateTime? now,
  }) : now = now ?? DateTime.now();

  final Map<String, dynamic> state;
  final List<Object?> checkins;
  final Map<String, Object?> health;
  final Map<String, Object?> plans;
  final Map<String, Object?> habits;
  final List<Object?> tests;
  final String partnerNote;
  final DateTime now;

  static const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  String get today => '${now.toIso8601String().substring(0, 10)} (${_weekdays[now.weekday - 1]})';

  String render({int workoutDays = 14, bool full = true}) {
    final log = TrainingLog(state, now: now);
    final out = StringBuffer('# Today: $today\n');
    final cutoff = dayCutoffOf(state);
    if (cutoff > 0) out.writeln('In the app of this athlete, times before 0$cutoff:00 count for the day before.');
    out.writeln('\n## Athlete overview\n${log.overview()}');
    out.writeln('\n## Workouts of the last $workoutDays days (every set)\n${log.listWorkouts(days: workoutDays, limit: 30)}');
    if (full) {
      out.writeln('\n## Weekly training summary\n${log.weeks(count: 6)}');
      out.writeln('\n## Personal records\n${log.records(limit: 25)}');
      final names = log.exerciseNames();
      if (names.isNotEmpty) out.writeln('\n## Exercise names already used in the log\n${names.take(120).join(', ')}');
    }
    final ready = readiness();
    if (ready.isNotEmpty) {
      out.writeln('\n## Readiness today: ${ready['score']}/100 (${ready['level']})'
          '${(ready['why'] as List).isEmpty ? '' : ' — lowered by: ${(ready['why'] as List).join(', ')}'}');
    }
    final load = trainingLoad();
    out.writeln('\n## Training load\nHard sets per primary muscle, last 7 days: ${jsonEncode(load['setsPerMuscle7d'])}. '
        'Sessions: ${load['sessions7d']}. Volume 7d ${load['volume7d']} kg vs 28-day weekly average ${load['weeklyAvg28d']} kg '
        '(acute:chronic ${load['acwr'] ?? 'n/a'}; above ~1.3 means a jump in load and injury risk). '
        'Hard sets in the last 3 days: ${load['hardSetsLast3Days']}.');
    final strong = strength(limit: full ? 25 : 12);
    if (strong.isNotEmpty) {
      out.writeln('\n## Estimated 1RM per lift (last 60 days) — base every prescribed load on these');
      for (final x in strong) {
        out.writeln('- ${x['name']}: e1RM ${x['e1rm']} kg (${x['on']}), last top set ${x['lastTop']}');
      }
    }
    final rate = weightRate();
    if (rate != null) out.writeln('\n## Body weight trend: ${rate > 0 ? '+' : ''}$rate kg per week (last 3 weeks)');
    if (tests.isNotEmpty) {
      out.writeln('\n## Fitness tests (newest last)');
      for (final t in tests.whereType<Map>().toList().reversed.take(4).toList().reversed) {
        out.writeln('- ${t['date']}: ${((t['items'] as List?) ?? const []).whereType<Map>().map((i) => '${i['name']} ${i['value']} ${i['unit'] ?? ''}').join(' · ')}');
      }
    }
    final stalled = stalls();
    if (stalled.isNotEmpty) {
      out.writeln('\n## Stalled lifts (best estimated 1RM has not improved for 3+ weeks) — address each one');
      for (final x in stalled) {
        out.writeln('- ${x['name']}: best e1RM ${x['best']} kg on ${x['bestOn']}, last 3 weeks best ${x['recent']} kg, '
            '${x['weeks']} weeks without progress');
      }
    }
    out.writeln('\n## Body weight\n${log.bodyWeight(days: 90)}');
    final measures = _measures();
    if (measures.isNotEmpty) out.writeln('\n## Body measurements and vitals (newest last)\n$measures');
    final recent = _recentCheckins(full ? 10 : 4);
    if (recent.isNotEmpty) out.writeln('\n## Daily check-ins (newest last)\n$recent');
    final h = _health();
    if (h.isNotEmpty) out.writeln('\n## Health records\n$h');
    final n = _nutrition();
    if (n.isNotEmpty) out.writeln('\n## Nutrition\n$n');
    final intake = _intake(full ? 14 : 7);
    if (intake.isNotEmpty) out.writeln('\n## What was eaten and drunk, logged in the app (per day)\n$intake');
    final hab = _habits(full ? 14 : 7);
    if (hab.isNotEmpty) out.writeln('\n## Habits (smoking, caffeine, alcohol, cravings)\n$hab');
    final plan = plans['week'];
    if (plan is Map) {
      out.writeln('\n## Current week plan (created ${plans['weekAt'] ?? '?'})\n${_compactPlan(plan)}');
    }
    if (partnerNote.isNotEmpty) {
      out.writeln('\n## Training partners who agreed to share their days (for this plan only, never put them in memory)\n$partnerNote');
    }
    return out.toString().trim();
  }

  // ---------- analytics: readiness, training load, strength, weight trend ----------

  static double _e1rm(num r, num w) => r <= 0 || w <= 0 ? 0 : (r == 1 ? w.toDouble() : w * (1 + r / 30));

  /// Hard sets per primary muscle in the last 7 days and the acute:chronic workload ratio (volume of the last
  /// 7 days against the weekly average of the last 28).
  Map<String, Object?> trainingLoad() {
    final today = DateTime(now.year, now.month, now.day);
    final d7 = today.subtract(const Duration(days: 6)), d28 = today.subtract(const Duration(days: 27));
    final sets = <String, int>{};
    var vol7 = 0.0, vol28 = 0.0, sessions7 = 0, hard3 = 0;
    for (final s in (state['sessions'] as List?) ?? const []) {
      if (s is! Map) continue;
      final d = DateTime.tryParse('${s['d']}');
      if (d == null || d.isBefore(d28)) continue;
      final recent = !d.isBefore(d7);
      if (recent) sessions7++;
      for (final e in (s['ex'] as List?) ?? const []) {
        if (e is! Map) continue;
        for (final set in (e['s'] as List?) ?? const []) {
          if (set is! Map || set['k'] == 1) continue;
          final v = ((set['r'] as num?) ?? 0) * ((set['w'] as num?) ?? 0);
          vol28 += v;
          if (recent) {
            vol7 += v;
            final m = '${e['p'] ?? 'other'}';
            sets[m] = (sets[m] ?? 0) + 1;
          }
          if (!d.isBefore(today.subtract(const Duration(days: 2)))) hard3++;
        }
      }
    }
    final chronic = vol28 / 4;
    return {
      'setsPerMuscle7d': sets,
      'volume7d': vol7.round(),
      'weeklyAvg28d': chronic.round(),
      'acwr': chronic <= 0 ? null : double.parse((vol7 / chronic).toStringAsFixed(2)),
      'sessions7d': sessions7,
      'hardSetsLast3Days': hard3,
    };
  }

  /// Best estimated 1RM of each lift in the last 60 days, with the top set of the last session.
  List<Map<String, Object?>> strength({int limit = 25}) {
    final from = now.subtract(const Duration(days: 60));
    final best = <String, (double, String)>{};
    final last = <String, (DateTime, String)>{};
    for (final s in (state['sessions'] as List?) ?? const []) {
      if (s is! Map) continue;
      final d = DateTime.tryParse('${s['d']}');
      if (d == null || d.isBefore(from)) continue;
      for (final e in (s['ex'] as List?) ?? const []) {
        if (e is! Map) continue;
        final name = '${e['n'] ?? e['id']}';
        Map? top;
        var topE = 0.0;
        for (final set in (e['s'] as List?) ?? const []) {
          if (set is! Map || set['k'] == 1) continue;
          final r = (set['r'] as num?) ?? 0, w = (set['w'] as num?) ?? 0;
          if (r > 15) continue;
          final v = _e1rm(r, w);
          if (v > topE) {
            topE = v;
            top = set;
          }
        }
        if (top == null) continue;
        if (topE > (best[name]?.$1 ?? 0)) best[name] = (topE, '${s['d']}'.substring(0, 10));
        if (last[name] == null || d.isAfter(last[name]!.$1)) {
          last[name] = (d, '${top['r']}x${top['w']}${top['e'] == null ? '' : ' @${top['e']}'}');
        }
      }
    }
    final out = [
      for (final e in best.entries)
        {'name': e.key, 'e1rm': double.parse(e.value.$1.toStringAsFixed(1)), 'on': e.value.$2, 'lastTop': last[e.key]?.$2},
    ]..sort((a, b) => (b['e1rm'] as double).compareTo(a['e1rm'] as double));
    return out.take(limit).toList();
  }

  /// Body weight change per week over the last [days] (least squares), or null.
  double? weightRate({int days = 21}) => weightTrend(days: days)?.perWeek;

  /// [weightRate] with the days between the first and the last weighing it is made from.
  ({double perWeek, double days})? weightTrend({int days = 21}) {
    final from = now.subtract(Duration(days: days));
    // One point per day, the newest: the app may hold several weighings of a day, and a check-in weight is
    // saved in the app too.
    final byDay = <String, (DateTime, double)>{};
    for (final b in (state['bodyweight'] as List?) ?? const []) {
      if (b is! Map || b['kg'] is! num) continue;
      final d = DateTime.tryParse('${b['d']}'), day = appDayKey(b['d'], state);
      if (d == null || day == null || (byDay[day]?.$1.isAfter(d) ?? false)) continue;
      byDay[day] = (d, (b['kg'] as num).toDouble());
    }
    for (final c in checkins.whereType<Map>()) {
      final d = DateTime.tryParse('${c['date']}');
      if (d == null || c['weight'] is! num) continue;
      byDay.putIfAbsent('${c['date']}', () => (d, (c['weight'] as num).toDouble()));
    }
    final pts = [
      for (final (d, kg) in byDay.values)
        if (!d.isBefore(from)) (d.difference(from).inHours / 24, kg),
    ];
    if (pts.length < 4) return null;
    final n = pts.length.toDouble();
    final sx = pts.fold(0.0, (a, p) => a + p.$1), sy = pts.fold(0.0, (a, p) => a + p.$2);
    final sxx = pts.fold(0.0, (a, p) => a + p.$1 * p.$1), sxy = pts.fold(0.0, (a, p) => a + p.$1 * p.$2);
    final den = n * sxx - sx * sx;
    if (den == 0) return null;
    return (
      perWeek: double.parse(((n * sxy - sx * sy) / den * 7).toStringAsFixed(2)),
      days: pts.map((p) => p.$1).reduce(max) - pts.map((p) => p.$1).reduce(min),
    );
  }

  /// Readiness 0-100 from today's check-in against the athlete's own baselines and recent training load.
  Map<String, Object?> readiness() {
    final list = checkins.whereType<Map>().toList();
    final todayKey = now.toIso8601String().substring(0, 10);
    final c = list.where((x) => x['date'] == todayKey).firstOrNull;
    if (c == null) return {};
    double? avg(String k) {
      final before = list.reversed.where((x) => '${x['date']}'.compareTo(todayKey) < 0);
      final v = [
        for (final x in before.take(14))
          if (x[k] is num) (x[k] as num).toDouble(),
      ];
      return v.length < 3 ? null : v.reduce((a, b) => a + b) / v.length;
    }

    var score = 100.0;
    final why = <String>[];
    void minus(double v, String reason) {
      if (v <= 0) return;
      score -= v;
      why.add(reason);
    }

    final sleep = (c['sleepH'] as num?)?.toDouble();
    if (sleep != null) minus((7.5 - sleep) * 8, 'خواب کم (${sleep}h)');
    final q = (c['sleepQ'] as num?)?.toDouble();
    if (q != null) minus((3 - q) * 6, 'کیفیت خواب پایین');
    final energy = (c['energy'] as num?)?.toDouble();
    if (energy != null) {
      if (energy >= 7) score += (energy - 6) * 2;
      minus((5 - energy) * 4, 'انرژی کم');
    }
    final stress = (c['stress'] as num?)?.toDouble();
    if (stress != null) minus((stress - 5) * 4, 'استرس بالا');
    final sore = (c['soreness'] as num?)?.toDouble();
    if (sore != null) minus((sore - 5) * 4, 'کوفتگی زیاد');
    final pains = [for (final p in (c['pain'] as List?) ?? const []) if (p is Map) ((p['level'] as num?) ?? 0).toDouble()];
    if (pains.isNotEmpty) minus(pains.reduce(max) * 3, 'درد');
    final rhr = (c['rhr'] as num?)?.toDouble(), rhrAvg = avg('rhr');
    if (rhr != null && rhrAvg != null) minus((rhr - rhrAvg - 4) * 2.5, 'ضربان استراحت بالاتر از معمول');
    final hrv = (c['hrv'] as num?)?.toDouble(), hrvAvg = avg('hrv');
    if (hrv != null && hrvAvg != null && hrvAvg > 0) minus((hrvAvg - hrv) / hrvAvg * 100 - 8, 'HRV پایین‌تر از معمول');
    final acwr = trainingLoad()['acwr'] as double?;
    if (acwr != null) minus((acwr - 1.3) * 40, 'بار تمرین این هفته خیلی بیشتر از معمول');
    final s = score.clamp(0, 100).round();
    return {
      'score': s,
      'level': s >= 75 ? 'high' : s >= 50 ? 'normal' : 'low',
      'why': why,
    };
  }

  /// Lifts whose best estimated 1RM of the last 3 weeks is not above the best before them.
  List<Map<String, Object?>> stalls({int weeks = 3}) {
    final today = DateTime(now.year, now.month, now.day);
    final cut = today.subtract(Duration(days: weeks * 7));
    final from = today.subtract(const Duration(days: 12 * 7));
    final before = <String, (double, String)>{};
    final recent = <String, double>{};
    final recentWeeks = <String, Set<int>>{};
    for (final s in (state['sessions'] as List?) ?? const []) {
      if (s is! Map) continue;
      final d = DateTime.tryParse('${s['d']}');
      if (d == null || d.isBefore(from)) continue;
      for (final e in (s['ex'] as List?) ?? const []) {
        if (e is! Map) continue;
        final name = '${e['n'] ?? e['id']}';
        var best = 0.0;
        for (final set in (e['s'] as List?) ?? const []) {
          if (set is! Map || set['k'] == 1) continue;
          final r = (set['r'] as num?)?.toDouble() ?? 0, w = (set['w'] as num?)?.toDouble() ?? 0;
          if (r <= 0 || w <= 0 || r > 15) continue;
          final e1 = r == 1 ? w : w * (1 + r / 30);
          if (e1 > best) best = e1;
        }
        if (best <= 0) continue;
        if (d.isBefore(cut)) {
          if (best > (before[name]?.$1 ?? 0)) before[name] = (best, '${s['d']}'.substring(0, 10));
        } else {
          if (best > (recent[name] ?? 0)) recent[name] = best;
          (recentWeeks[name] ??= {}).add(today.difference(DateTime(d.year, d.month, d.day)).inDays ~/ 7);
        }
      }
    }
    final out = <Map<String, Object?>>[];
    recent.forEach((name, r) {
      final b = before[name];
      if (b == null || (recentWeeks[name]?.length ?? 0) < 2) return;
      if (r <= b.$1 * 1.005) {
        final since = DateTime.tryParse(b.$2);
        out.add({
          'name': name,
          'best': double.parse(b.$1.toStringAsFixed(1)),
          'bestOn': b.$2,
          'recent': double.parse(r.toStringAsFixed(1)),
          'weeks': since == null ? weeks : today.difference(since).inDays ~/ 7,
        });
      }
    });
    out.sort((a, b) => (b['weeks'] as int).compareTo(a['weeks'] as int));
    return out;
  }

  /// Totals per day of the app's food and water log, and today's items one by one.
  String _intake(int days) {
    final n = state['nutrition'];
    if (n is! Map) return '';
    final from = dayKey(DateTime(now.year, now.month, now.day - (days - 1)));
    final totals = <String, List<double>>{}; // kcal, p, c, f, waterMl, items
    final todayItems = <String>[];
    final todayKey = dayKey(now), itemsKey = appDayKey(now, state); // differ shortly after midnight
    for (final e in (n['log'] as List?) ?? const []) {
      if (e is! Map) continue;
      final at = DateTime.tryParse('${e['at']}')?.toLocal();
      final key = appDayKey(e['at'], state);
      if (at == null || key == null || key.compareTo(from) < 0) continue;
      final x = ((e['x'] as num?) ?? 1).toDouble();
      final m = (e['m'] as Map?) ?? const {};
      final t = totals[key] ??= [0, 0, 0, 0, 0, 0];
      t[0] += ((m['k'] as num?) ?? 0) * x;
      t[1] += ((m['p'] as num?) ?? 0) * x;
      t[2] += ((m['c'] as num?) ?? 0) * x;
      t[3] += ((m['f'] as num?) ?? 0) * x;
      t[4] += ((e['w'] as num?) ?? 0) * x;
      t[5] += 1;
      if (key == itemsKey) {
        final g = ((e['g'] as num?) ?? 0) * x;
        todayItems.add('${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')} ${e['n']}'
            '${g > 0 ? ' ${g.round()}g' : ''} (${(((m['k'] as num?) ?? 0) * x).round()} kcal)');
      }
    }
    for (final w in (n['water'] as List?) ?? const []) {
      if (w is! Map) continue;
      final key = appDayKey(w['at'], state);
      if (key == null || key.compareTo(from) < 0) continue;
      (totals[key] ??= [0, 0, 0, 0, 0, 0])[4] += ((w['ml'] as num?) ?? 0).toDouble();
    }
    if (totals.isEmpty) return '';
    final keys = totals.keys.toList()..sort();
    final out = StringBuffer();
    for (final k in keys) {
      final t = totals[k]!;
      out.writeln('- $k: ${t[0].round()} kcal · P ${t[1].round()} g · C ${t[2].round()} g · F ${t[3].round()} g · '
          'water ${(t[4] / 1000).toStringAsFixed(1)} L · ${t[5].round()} items logged');
    }
    if (todayItems.isNotEmpty) out.writeln('${itemsKey == todayKey ? 'Today' : itemsKey}, item by item: ${todayItems.join('; ')}');
    return out.toString().trim();
  }

  String _habits(int count) {
    final days = ((habits['days'] as Map?) ?? const {}).cast<String, Object?>();
    final q = habits['quit'];
    final out = StringBuffer();
    if (q is Map && q['active'] == true) {
      out.writeln('Quitting smoking: method ${q['method']}, quit date ${q['quitDate']}, baseline ${q['perDay']} per day.');
    }
    final keys = days.keys.toList()..sort();
    for (final k in keys.length > count ? keys.sublist(keys.length - count) : keys) {
      final d = (days[k] as Map?) ?? const {};
      final cravings = (d['cravings'] as List?)?.whereType<Map>().toList() ?? const [];
      final parts = [
        if (d['cig'] != null) 'cigarettes ${d['cig']}',
        if (cravings.isNotEmpty)
          'cravings ${cravings.length} (${cravings.map((c) => '${c['level']}/10${'${c['trigger'] ?? ''}'.isEmpty ? '' : ' ${c['trigger']}'}').join(', ')})',
        if (d['caffeine'] != null) 'caffeine drinks ${d['caffeine']}',
        if (d['alcohol'] != null) 'alcohol ${d['alcohol']}',
        if (d['sugar'] != null) 'sweets ${d['sugar']}',
        if (d['fastfood'] != null) 'fast food ${d['fastfood']}',
        if ('${d['note'] ?? ''}'.isNotEmpty) 'note "${d['note']}"',
      ];
      if (parts.isNotEmpty) out.writeln('- $k: ${parts.join(' · ')}');
    }
    return out.toString().trim();
  }

  String _measures() {
    final list = (state['measures'] as List?) ?? const [];
    final byKey = <String, List<Map>>{};
    for (final m in list) {
      if (m is Map && m['k'] is String) (byKey[m['k'] as String] ??= []).add(m);
    }
    final out = StringBuffer();
    byKey.forEach((key, items) {
      items.sort((a, b) => '${a['d']}'.compareTo('${b['d']}'));
      final last = items.length > 6 ? items.sublist(items.length - 6) : items;
      out.writeln('- $key: ${last.map((m) {
        final d = '${m['d']}'.substring(0, 10);
        final low = m['lo'] == null ? '' : '/${m['lo']}';
        final pulse = m['p'] == null ? '' : ' pulse ${m['p']}';
        final sides = m['l'] == null ? '' : ' (L ${m['l']} R ${m['r']})';
        return '$d ${m['v']}$low$sides$pulse';
      }).join(' · ')}');
    });
    return out.toString().trim();
  }

  String _recentCheckins(int count) {
    final list = checkins.whereType<Map>().toList();
    final last = list.length > count ? list.sublist(list.length - count) : list;
    return last.map((c) {
      final parts = <String>[
        '${c['date']}',
        if (c['weight'] != null) 'weight ${c['weight']} kg',
        if (c['sleepH'] != null) 'sleep ${c['sleepH']} h',
        if (c['sleepQ'] != null) 'sleep quality ${c['sleepQ']}/5',
        if (c['energy'] != null) 'energy ${c['energy']}/10',
        if (c['stress'] != null) 'stress ${c['stress']}/10',
        if (c['soreness'] != null) 'soreness ${c['soreness']}/10',
        if (c['gymName'] != null) 'gym ${c['gymName']}',
        if ((c['pain'] as List?)?.isNotEmpty ?? false)
          'pain: ${(c['pain'] as List).whereType<Map>().map((p) => '${p['area']} ${p['level']}/10${(p['note'] ?? '') == '' ? '' : ' (${p['note']})'}').join(', ')}',
        if ((c['note'] ?? '') != '') 'note: "${c['note']}"',
      ];
      return '- ${parts.join(' · ')}';
    }).join('\n');
  }

  /// Texts of the health records of one [kind] that are not over.
  static List<String> healthItems(Map health, String kind) => [
        for (final x in health['items'] is List ? health['items'] as List : const [])
          if (x is Map && x['kind'] == kind && x['ended'] == null && oneLine(x['text'], 1000).isNotEmpty) oneLine(x['text'], 1000),
      ];

  static String allergyRule(Map health) {
    final v = ['${health['allergies'] ?? ''}'.trim(), ...healthItems(health, 'allergy')].where((x) => x.isNotEmpty).join('; ');
    return v.isEmpty ? '' : 'Allergies and intolerances (never suggest these foods or supplements): $v';
  }

  String _health() {
    final out = StringBuffer();
    String text(String old, List<String> kinds) =>
        ['${health[old] ?? ''}'.trim(), for (final k in kinds) ...healthItems(health, k)].where((x) => x.isNotEmpty).join('; ');
    final history = text('history', const ['condition', 'surgery']);
    if (history.isNotEmpty) out.writeln('Medical / injury history: $history');
    final meds = text('medication', const ['medicine']);
    if (meds.isNotEmpty) out.writeln('Medication: $meds');
    final allergies = allergyRule(health);
    if (allergies.isNotEmpty) out.writeln(allergies);
    final notes = text('notes', const ['note']);
    if (notes.isNotEmpty) out.writeln('Health notes: $notes');
    final tests = (health['blood'] as List?)?.whereType<Map>().toList() ?? const [];
    for (final t in tests.length > 3 ? tests.sublist(tests.length - 3) : tests) {
      final values = (t['values'] as List?)?.whereType<Map>().map(labValue).map((v) {
            final flag = const {null, '', 'normal'}.contains(v['flag']) ? '' : ' [${v['flag']}]';
            return '${v['name']} ${v['value']} ${v['unit']}$flag';
          }).join(', ') ??
          '';
      out.writeln('Blood test ${oneLine(t['date'], 10)}: $values');
    }
    return out.toString().trim();
  }

  String _nutrition() {
    final n = state['nutrition'];
    if (n is! Map) return '';
    final out = StringBuffer();
    final goals = n['goals'];
    if (goals is Map && n['goalsSet'] == true) out.writeln('App nutrition goals: ${jsonEncode(goals)}');
    if (n['wGoal'] is num) out.writeln('Weight goal: ${n['wGoal']} kg (${n['wAim'] ?? ''})');
    final supps = (n['supps'] as List?)?.whereType<Map>().map((s) => s['name'] ?? s['n']).whereType<String>().toList();
    if (supps != null && supps.isNotEmpty) out.writeln('Supplements in the app: ${supps.join(', ')}');
    return out.toString().trim();
  }

  static String _compactPlan(Map plan) {
    final out = StringBuffer();
    for (final d in (plan['days'] as List?) ?? const []) {
      if (d is! Map) continue;
      final ex = (d['exercises'] as List?)?.whereType<Map>().map((e) {
            final sets = (e['sets'] as List?)?.whereType<Map>().where((s) => s['kind'] != 'warmup').toList() ?? [];
            final first = sets.isEmpty ? null : sets.first;
            final reps = first == null
                ? ''
                : ' ${sets.length}x${first['reps']}${(first['reps_max'] ?? 0) > 0 ? '-${first['reps_max']}' : ''}'
                    '${(first['weight_kg'] ?? 0) > 0 ? ' @${first['weight_kg']}kg' : ''}';
            return '${e['name']}$reps';
          }).join('; ') ??
          '';
      final cardio = (d['cardio'] as List?)?.whereType<Map>().map((c) => '${c['name']} ${c['minutes']}min').join('; ') ?? '';
      out.writeln('- day ${d['weekday']} ${d['type']}: $ex${cardio.isEmpty ? '' : ' | cardio: $cardio'}');
    }
    return out.toString().trim();
  }
}
