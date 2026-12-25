/// Small readers for the app's saved state, with the same rules as the app itself.
library;

import 'package:coach_core/coach_core.dart' show DayRecord, DayRule, dayRecords, recordsFromDaysOff, ruleOn;

final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}(T.*)?$');

String dayKey(DateTime d) => d.toIso8601String().substring(0, 10);

/// A real date from the client as 'YYYY-MM-DD', or null. DateTime alone would turn 2026-02-31 into March.
String? parseDayKey(Object? v) {
  if (v is! String || !_dayPattern.hasMatch(v)) return null;
  final key = v.substring(0, 10);
  final d = DateTime.tryParse(key);
  return d != null && dayKey(d) == key ? key : null;
}

/// Hours after midnight that still belong to the day before (the app's "day starts" setting).
int dayCutoffOf(Map state) {
  final v = state['dayCutoff'];
  return v is num ? v.toInt().clamp(0, 6) : 0;
}

/// The app's day of a saved time (dayOf in the app), or null. Exactly midnight means the day itself.
String? appDayKey(Object? at, Map state) {
  final d = DateTime.tryParse('$at')?.toLocal();
  return d == null ? null : _appDay(d, state);
}

/// The app's day of a workout: the day it started, while `d` is the time it ended (LoggedSession.dayKey).
String? sessionDayKey(Map s, Map state) {
  final end = DateTime.tryParse('${s['d']}')?.toLocal(), dur = s['dur'];
  return end == null ? null : _appDay(end.subtract(Duration(seconds: dur is num ? dur.toInt() : 0)), state);
}

String _appDay(DateTime d, Map state) {
  final midnight = d.hour == 0 && d.minute == 0 && d.second == 0 && d.millisecond == 0 && d.microsecond == 0;
  final early = d.hour < dayCutoffOf(state) && !midnight;
  return dayKey(DateTime(d.year, d.month, early ? d.day - 1 : d.day));
}

/// Day statuses in the state: the app's records, and older days off that were only marked in `daysOff`.
List<DayRecord> dayRecordsOf(Map state) {
  final off = state['daysOff'];
  return [...recordsFromDaysOff(off is Map ? off : const {}), ...dayRecords(state['dayStatus'])];
}

DayRule ruleOnDay(List<DayRecord> records, String day) => ruleOn(records, day);

/// One spelling of a person's name: Arabic letters and digits, marks, spaces and case make no difference.
String nameKey(Object? name) => latinDigits('${name ?? ''}')
    .replaceAll(RegExp('[يى]'), 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll(RegExp('[\\s\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff\u0640\u064b-\u0652]+'), '')
    .toLowerCase();

/// Persian and Arabic digits as 0-9; everything else stays.
String latinDigits(String s) => s.replaceAllMapped(RegExp('[۰-۹٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) & 0xF}');

/// Water inside logged food and drinks (FoodEntry.waterMl in the app).
int entryWaterMl(Map e) {
  final w = e['w'], x = e['x'];
  if (w is! num || w <= 0) return 0;
  return (w * (x is num && x > 0 ? x : 1)).round();
}

/// Meal slots with an entry on [day] in the food log.
Set<String> mealsLoggedOn(Map state, String day) {
  final n = state['nutrition'];
  final log = n is Map ? n['log'] : null;
  return {
    if (log is List)
      for (final e in log)
        if (e is Map && appDayKey(e['at'], state) == day) '${e['ml'] ?? 'snacks'}',
  };
}

const _units = {
  'capsule': 'کپسول',
  'pill': 'قرص',
  'scoop': 'اسکوپ',
  'g': 'گرم',
  'mg': 'میلی‌گرم',
  'ml': 'میلی‌لیتر',
  'drop': 'قطره',
  'iu': 'واحد',
  'serving': 'وعده',
};

String _amount(num v) => v == v.roundToDouble() ? '${v.round()}' : '${(v * 100).round() / 100}';

/// Supplement.dueOn in the app.
bool _suppDue(Map s, DateTime day) {
  DateTime? date(Object? v) {
    final d = v is String ? DateTime.tryParse(v) : null;
    return d == null ? null : DateTime.utc(d.year, d.month, d.day);
  }

  int number(Object? v, int fallback) => v is num ? v.toInt() : fallback;

  final d = DateTime.utc(day.year, day.month, day.day);
  final start = date(s['f']), end = date(s['u']);
  if (start != null && d.isBefore(start)) return false;
  if (end != null && d.isAfter(end)) return false;
  var rule = s;
  final past = s['h'];
  for (final era in past is List ? past : const []) {
    final until = era is Map ? date(era['u']) : null;
    if (until != null && !d.isAfter(until)) {
      rule = era as Map;
      break;
    }
  }
  final every = number(rule['e'], 1), days = number(rule['w'], 0) & 0xFE;
  if (every > 1) return d.difference(start ?? d).inDays % every == 0;
  return days == 0 || days & (1 << d.weekday) != 0;
}

/// The app's supplements with a reminder time that are due on [day], [at] in minutes of the day.
List<({int at, String name, String label, bool taken})> supplementsDue(Map state, DateTime day) {
  final n = state['nutrition'];
  if (n is! Map || n['betaOff'] == true) return const [];
  final supps = n['supps'], archived = n['suppArch'], takenDays = n['taken'];
  if (supps is! List) return const [];
  final taken = takenDays is Map ? takenDays[dayKey(day)] : null;
  final out = <({int at, String name, String label, bool taken})>[];
  for (final s in supps) {
    if (s is! Map || '${s['n'] ?? ''}'.trim().isEmpty) continue;
    if (archived is List && archived.contains(s['id'])) continue;
    final at = s['at'] ?? n['suppAt'];
    if (at is! num || !_suppDue(s, day)) continue;
    final name = '${s['n']}'.trim(), q = s['q'];
    final dose = q is num && q > 0 ? '${_amount(q)} ${_units[s['un']] ?? ''}'.trim() : '${s['d'] ?? ''}'.trim();
    out.add((
      at: at.toInt().clamp(0, 24 * 60 - 1),
      name: name,
      label: dose.isEmpty ? name : '$name $dose',
      taken: taken is List && taken.contains(s['id']),
    ));
  }
  return out;
}
