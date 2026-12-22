import 'numbers.dart';

enum DayStatus {
  normal,
  light,
  rest,
  sick,
  travel,
  injured;

  static DayStatus? of(Object? name) => values.asNameMap()[name];
}

enum TrainingRule {
  /// The plan as it is.
  asPlanned,

  /// The light version of the plan.
  light,

  /// Moves without machines.
  noMachines,

  /// Only moves the open injuries allow.
  safeOnly,

  none,
}

enum MenuRule { asPlanned, restTargets }

/// All kinds of notifications.
enum Reminder { checkin, training, meals, water, supplements, sleep, missed, recap, evening, report, smoking, blood, tests }

/// What a day status means everywhere. App and server both ask this table and decide nothing themselves.
class DayRule {
  const DayRule({
    required this.training,
    required this.menu,
    this.silent = const {},
    required this.calorieQuestion,
    this.quietDaysAfter = 0,
    required this.countsForReadiness,
    required this.countsForAdherence,
    required this.countsForBoard,
    required this.comeback,
    required this.mirror,
    required this.askWhenOver,
  });

  final TrainingRule training;
  final MenuRule menu;

  /// Reminders that make no sense on such a day. All others stay on.
  final Set<Reminder> silent;
  final bool calorieQuestion;

  /// Days after the last such day in which no calorie change is proposed either.
  final int quietDaysAfter;

  /// Whether a day without training is judged at all. False leaves the day out without a mark.
  final bool countsForReadiness;
  final bool countsForAdherence;
  final bool countsForBoard;

  /// Whether a comeback may be prepared while the status is active.
  final bool comeback;

  /// The value of the app's older `daysOff` map, null when the day is not in it.
  final String? mirror;

  /// Whether the next morning asks once if it is over.
  final bool askWhenOver;
}

const dayRules = {
  DayStatus.normal: DayRule(
    training: TrainingRule.asPlanned,
    menu: MenuRule.asPlanned,
    calorieQuestion: true,
    countsForReadiness: true,
    countsForAdherence: true,
    countsForBoard: true,
    comeback: true,
    mirror: null,
    askWhenOver: false,
  ),
  DayStatus.light: DayRule(
    training: TrainingRule.light,
    menu: MenuRule.asPlanned,
    calorieQuestion: true,
    countsForReadiness: true,
    countsForAdherence: true,
    countsForBoard: true,
    comeback: true,
    mirror: null,
    askWhenOver: false,
  ),
  DayStatus.rest: DayRule(
    training: TrainingRule.none,
    menu: MenuRule.restTargets,
    silent: {Reminder.training, Reminder.missed, Reminder.recap},
    calorieQuestion: true,
    countsForReadiness: false,
    countsForAdherence: false,
    countsForBoard: false,
    comeback: true,
    mirror: 'rest',
    askWhenOver: false,
  ),
  // Water and medicine stay on.
  DayStatus.sick: DayRule(
    training: TrainingRule.none,
    menu: MenuRule.restTargets,
    silent: {Reminder.training, Reminder.missed, Reminder.recap, Reminder.tests},
    calorieQuestion: false,
    quietDaysAfter: 7,
    countsForReadiness: false,
    countsForAdherence: false,
    countsForBoard: false,
    comeback: false,
    mirror: 'sick',
    askWhenOver: true,
  ),
  DayStatus.travel: DayRule(
    training: TrainingRule.noMachines,
    menu: MenuRule.restTargets,
    silent: {Reminder.missed, Reminder.recap, Reminder.tests},
    calorieQuestion: false,
    quietDaysAfter: 7,
    countsForReadiness: false,
    countsForAdherence: false,
    countsForBoard: false,
    comeback: false,
    mirror: 'travel',
    askWhenOver: true,
  ),
  DayStatus.injured: DayRule(
    training: TrainingRule.safeOnly,
    menu: MenuRule.restTargets,
    silent: {Reminder.missed, Reminder.recap, Reminder.tests},
    calorieQuestion: true,
    countsForReadiness: false,
    countsForAdherence: false,
    countsForBoard: false,
    comeback: true,
    mirror: 'injury',
    askWhenOver: true,
  ),
};

/// One stored status: `{id, from, to, status, note, changedAt}`. Days are inclusive.
class DayRecord {
  const DayRecord({required this.id, required this.from, required this.to, required this.status, this.note = '', required this.changedAt});

  final String id;
  final String from;
  final String to;
  final DayStatus status;
  final String note;

  /// UTC, ISO text. The later one wins where two records cover the same day.
  final String changedAt;

  bool covers(String day) => from.compareTo(day) <= 0 && day.compareTo(to) <= 0;

  Map<String, Object?> toJson() =>
      {'id': id, 'from': from, 'to': to, 'status': status.name, if (note.isNotEmpty) 'note': note, 'changedAt': changedAt};

  static DayRecord? fromJson(Object? j) {
    if (j is! Map) return null;
    final status = DayStatus.of(j['status']), from = '${j['from']}', to = '${j['to'] ?? j['from']}';
    if (status == null || parseDay(from) == null || parseDay(to) == null || to.compareTo(from) < 0) return null;
    return DayRecord(
        id: '${j['id'] ?? ''}', from: from, to: to, status: status, note: '${j['note'] ?? ''}', changedAt: '${j['changedAt'] ?? ''}');
  }
}

List<DayRecord> dayRecords(Object? raw) => [for (final x in raw is List ? raw : const []) ?DayRecord.fromJson(x)];

/// The record that decides about [day], or null. Every device gets the same answer, whatever the order.
DayRecord? dayRecordOn(Iterable<DayRecord> records, String day) {
  DayRecord? best;
  for (final r in records) {
    if (!r.covers(day)) continue;
    if (best == null) {
      best = r;
      continue;
    }
    final a = DateTime.tryParse(r.changedAt), b = DateTime.tryParse(best.changedAt);
    final later = a == null || b == null ? r.changedAt.compareTo(best.changedAt) : a.compareTo(b);
    if (later > 0 || (later == 0 && r.id.compareTo(best.id) > 0)) best = r;
  }
  return best;
}

DayStatus statusOn(Iterable<DayRecord> records, String day) => dayRecordOn(records, day)?.status ?? DayStatus.normal;

DayRule ruleOn(Iterable<DayRecord> records, String day) => dayRules[statusOn(records, day)]!;

/// The older `daysOff` map for the original pages. Entries of [old] on days without a record stay as they are.
Map<String, String> mirrorDaysOff(List<DayRecord> records, Map<Object?, Object?> old) {
  final out = {
    for (final e in old.entries)
      if (e.key is String && e.value is String) e.key as String: e.value as String,
  };
  final days = <String>{
    for (final r in records)
      for (var i = 0, n = daysBetween(r.from, r.to); i <= n && i <= 1000; i++) addDays(r.from, i),
  };
  for (final day in days) {
    final reason = ruleOn(records, day).mirror;
    if (reason == null) {
      out.remove(looseDay(day));
    } else {
      out[looseDay(day)] = reason;
    }
  }
  return out;
}

/// Days marked off before there were status records. The ids and times are the same on every device, and the time
/// is old, also for a planned journey, so that any later choice wins.
List<DayRecord> recordsFromDaysOff(Map<Object?, Object?> daysOff) {
  final found = <String, DayStatus>{};
  for (final e in daysOff.entries) {
    final day = strictDay('${e.key}');
    final status = switch (e.value) {
      'sick' => DayStatus.sick,
      'travel' => DayStatus.travel,
      'injury' => DayStatus.injured,
      'rest' => DayStatus.rest,
      _ => null,
    };
    if (day != null && status != null) found[day] = status;
  }
  return [
    for (final day in found.keys.toList()..sort())
      DayRecord(id: 'off-$day', from: day, to: day, status: found[day]!, changedAt: '2000-01-01T00:00:00.000Z'),
  ];
}

/// At least this many days with food logged, of the last 14, before a calorie change may be proposed.
const loggedDaysNeeded = 10;

/// Whether a calorie change may be proposed on [day]: not during illness or travel, not in the week after, and not
/// without enough logged food.
bool mayAskCalories(Iterable<DayRecord> records, String day, {required int loggedDaysOf14}) {
  if (loggedDaysOf14 < loggedDaysNeeded) return false;
  for (var back = 0; back <= 7; back++) {
    final rule = ruleOn(records, addDays(day, -back));
    if (!rule.calorieQuestion && back <= rule.quietDaysAfter) return false;
  }
  return true;
}

/// Reminders that stay on for a day.
Set<Reminder> remindersOn(DayStatus status) => Reminder.values.toSet().difference(dayRules[status]!.silent);
