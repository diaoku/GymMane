import 'dart:math';

import 'package:coach_core/coach_core.dart' show Tone, calorieFloor, dayRules, faNum, mayAskCalories, say, statusOn;

import '../app_data.dart';
import 'coach_store.dart';
import 'context.dart';

/// The question whether the daily calories should change. It is only a record in the document `proposals`; nothing
/// else changes. After a yes the app sets its own goals, the only calorie target there is.
///
/// `{id, kind: 'calories', at, status: open|yes|no|old, text_fa, reason_fa, rate, wanted, from: {kcal, protein, carbs,
/// fat}, to: {...}, answeredAt}`
abstract final class Calories {
  static const kind = 'calories';

  /// Days between two questions, and after a no.
  static const every = 7, afterNo = 14;

  /// Days without any question after the last one of illness or travel, that day included.
  static const quietDays = 14;

  /// A day with less food logged than this, or than half of the goal, was not logged completely.
  static const believable = 800;

  static List<Map<String, Object?>> of(List<Object?> list) =>
      [for (final p in list) if (p is Map<String, Object?> && p['kind'] == kind) p];

  /// The goals the person set in the app, or null.
  static Map<String, int>? goalsOf(Map state) {
    final n = state['nutrition'];
    final g = n is Map && n['goalsSet'] == true ? n['goals'] : null;
    if (g is! Map || g['k'] is! num || (g['k'] as num) <= 0) return null;
    int v(String k) => g[k] is num ? (g[k] as num).round() : 0;
    return {'kcal': v('k'), 'protein': v('p'), 'carbs': v('c'), 'fat': v('f')};
  }

  /// Days with a believable amount of food among the 14 before [day].
  static int loggedDays(Map state, String day, int goal) {
    final n = state['nutrition'];
    final log = n is Map ? n['log'] : null;
    final d = DateTime.parse(day);
    final sums = {for (var i = 1; i <= 14; i++) dayKey(DateTime(d.year, d.month, d.day - i)): 0.0};
    for (final e in log is List ? log : const []) {
      if (e is! Map) continue;
      final m = e['m'], x = e['x'], key = appDayKey(e['at'], state);
      if (m is! Map || m['k'] is! num || !sums.containsKey(key)) continue;
      sums[key!] = sums[key]! + (m['k'] as num) * (x is num ? x : 1);
    }
    final enough = max(believable, goal / 2);
    return sums.values.where((k) => k >= enough).length;
  }

  /// A new question for [day], or null when there is none to ask. [profile] are the answers of the questionnaire.
  static Map<String, Object?>? find(CoachContext ctx, Map<String, Object?> profile, String day) {
    final state = ctx.state, goals = goalsOf(state);
    if (goals == null) return null;
    final records = dayRecordsOf(state);
    if (!mayAskCalories(records, day, loggedDaysOf14: loggedDays(state, day, goals['kcal']!))) return null;
    final d = DateTime.parse(day);
    for (var i = 0; i < quietDays; i++) {
      if (!dayRules[statusOn(records, dayKey(DateTime(d.year, d.month, d.day - i)))]!.calorieQuestion) return null;
    }
    final wanted = _wanted(profile), trend = ctx.weightTrend();
    // A trend of a few days is mostly water.
    if (wanted == null || trend == null || trend.days < 14) return null;
    final rate = trend.perWeek, gap = rate - wanted;
    if (gap.abs() < 0.15) return null;
    // Half of the gap, at most 300 kcal, and never below the floor.
    final from = goals['kcal']!;
    var to = ((from + (-gap * 7700 / 7 * 0.5).clamp(-300, 300)) / 10).round() * 10;
    if (to < from && to < calorieFloor) to = min(from, calorieFloor);
    final step = to - from;
    if (step.abs() < 50) return null;
    final reason = _reason(rate, wanted, (trend.days / 7).round(), toneOf(profile));
    return {
      'id': CoachStore.newId(),
      'kind': kind,
      'at': '',
      'status': 'open',
      'reason_fa': reason,
      'text_fa': say('calories.ask', toneOf(profile), {'reason': reason, 'old': from, 'now': to}),
      'rate': rate,
      'wanted': wanted,
      'from': goals,
      'to': {
        ...goals,
        'kcal': to,
        'carbs': max(0, goals['carbs']! + (step * 0.7 / 4).round()),
        'fat': max(min(20, goals['fat']!), goals['fat']! + (step * 0.3 / 9).round()),
      },
    };
  }

  static double? _wanted(Map<String, Object?> profile) {
    final raw = latinDigits('${profile['تغییر وزن هفتگی (کیلو)'] ?? profile['weeklyChange'] ?? ''}')
        .replaceAll('٫', '.')
        .replaceAll('−', '-');
    return double.tryParse(raw.replaceAll(RegExp(r'[^0-9.\-+]'), ''));
  }

  static String _reason(double rate, double wanted, int weeks, Tone tone) {
    if (rate.abs() < 0.1 && wanted.abs() >= 0.1) return say(wanted < 0 ? 'calories.flat' : 'calories.gain', tone, {'n': weeks});
    if (rate.sign == wanted.sign && rate.abs() > wanted.abs()) return say('calories.fast', tone, {'kg': rate.abs()});
    String kg(double v) => v.abs() < 0.05 ? 'بدون تغییر' : '${faNum(v.abs())} کیلو ${v < 0 ? 'کاهش' : 'افزایش'}';
    return say('calories.trend', tone, {'now': kg(rate), 'goal': kg(wanted)});
  }

  static DateTime? _date(Object? v) => DateTime.tryParse('$v');

  static bool _recent(Object? at, DateTime now, int days) {
    final d = _date(at);
    return d != null && now.difference(d) < Duration(days: days);
  }

  /// Whether nothing new may be asked at [now]: something was asked this week, or refused not long ago.
  static bool quiet(List<Object?> list, DateTime now) => of(list).any((p) =>
      _recent(p['at'], now, every) || (p['status'] == 'no' && _recent(p['answeredAt'], now, afterNo)));

  /// The question that waits for an answer. It is only good for a week, and only while the same question would still
  /// be asked: the same goals and wish, no illness or journey since, and weighings that say about the same.
  static Map<String, Object?>? openIn(List<Object?> list, CoachContext ctx, Map<String, Object?> profile, String day, DateTime now) {
    final p = of(list).where((p) => p['status'] == 'open').lastOrNull;
    if (p == null || !_recent(p['at'], now, every)) return null;
    final again = find(ctx, profile, day), from = p['from'], to = p['to'];
    if (again == null || from is! Map || to is! Map || to['kcal'] is! num || again['wanted'] != p['wanted']) return null;
    final goals = again['from'] as Map;
    if (goals.keys.any((k) => goals[k] != from[k])) return null;
    final was = to['kcal'] as num, today = (again['to'] as Map)['kcal'] as num, kcal = from['kcal'] as num;
    return (was - kcal).sign == (today - kcal).sign && (was - today).abs() <= 100 ? p : null;
  }
}

/// How the coach talks to this person: the answer of the questionnaire.
Tone toneOf(Map<String, Object?> profile) => Tone.of(profile['سبک مربی']);
