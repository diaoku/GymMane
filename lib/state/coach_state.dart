import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../catalog/exercise_catalog.dart' show kEquipment;
import '../models/nutrition.dart' show NutritionGoals;
import '../models/place.dart';
import '../models/profile.dart' show kDefaultName;
import '../services/coach_api.dart';
import '../services/coach_menu.dart';
import '../services/fa_number.dart';
import '../services/local_store.dart';
import '../services/server/server_link.dart';
import 'fit_state.dart';

/// New daily targets that wait for the person's yes.
class GoalProposal {
  const GoalProposal(this.from, this.to, this.reason);

  final NutritionGoals from;
  final NutritionGoals to;

  /// One line in Persian; empty when the numbers come with a new week plan.
  final String reason;
}

/// State of the AI coach screens. Everything lives on the server; this keeps the last answers.
class CoachState extends ChangeNotifier {
  CoachState._();

  @visibleForTesting
  CoachState.fresh();

  static final CoachState instance = CoachState._();

  final CoachApi api = CoachApi.instance;

  bool get available => api.available;

  Map<String, dynamic> settings = {};
  Map<String, dynamic> usage = {};

  Map<String, dynamic>? _checkin;

  /// Today's check-in. Yesterday's one does not count when the app stays open past midnight.
  Map<String, dynamic>? get checkin => _checkin?['date'] == _today ? _checkin : null;
  set checkin(Map<String, dynamic>? v) => _checkin = v;

  bool get checkedInToday => checkin != null;

  Map<String, dynamic> plans = {};
  Map<String, dynamic> meals = {};
  List<Map<String, dynamic>> gyms = [];
  List<Map<String, dynamic>> chat = [];

  /// Consultation conversations (without messages), newest first, and the one that is open.
  List<Map<String, dynamic>> threads = [];
  String? threadId;
  String threadTitle = '';
  String threadSummary = '';
  List<Map<String, dynamic>> stalled = [];
  List<Map<String, dynamic>> board = [];
  Map<String, dynamic> memory = {};
  Map<String, dynamic> health = {};
  Map<String, dynamic> reports = {};

  /// What is running right now, by key (week, today, meals, chat, posture, ...).
  final Set<String> busy = {};
  String? error;

  /// Facts the coach just added to memory, shown as a small toast.
  List<Map<String, dynamic>> lastMemory = [];
  bool loaded = false;

  Map<String, dynamic>? get week => plans['week'] as Map<String, dynamic>?;

  /// The session shown on the Today tab: single, am or pm.
  String slot = slotAt(DateTime.now());

  /// The hours between midnight and the start of the app's day still belong to the evening.
  @visibleForTesting
  static String slotAt(DateTime at) => at.hour >= dayCutoffHour && at.hour < 14 ? 'am' : 'pm';

  /// Today's sessions decided by the coach, by slot.
  Map<String, dynamic> get todaySessions {
    final t = plans['today'];
    if (t is Map<String, dynamic> && t['date'] == _today && t['sessions'] is Map<String, dynamic>) {
      return t['sessions'] as Map<String, dynamic>;
    }
    return const {};
  }

  /// Planned days for today from the week (one, or two on double-session days).
  List<Map<String, dynamic>> get plannedTodayAll {
    final wd = todayDate().weekday;
    return [
      for (final d in (week?['days'] as List?) ?? const [])
        if (d is Map<String, dynamic> && d['weekday'] == wd) d,
    ];
  }

  bool get doubleToday =>
      plannedTodayAll.any((d) => d['slot'] == 'am' || d['slot'] == 'pm') ||
      todaySessions.containsKey('am') ||
      todaySessions.containsKey('pm');

  String get activeSlot => doubleToday ? (slot == 'single' ? 'am' : slot) : 'single';

  /// The slot the server knows [activeSlot] by: a day planned with one session keeps 'single' for it
  /// after an evening session was added.
  String get _planSlot {
    if (activeSlot != 'am') return activeSlot;
    bool has(String s) => todaySessions.containsKey(s) || plannedTodayAll.any((d) => _slotOf(d) == s);
    return !has('am') && has('single') ? 'single' : 'am';
  }

  Map<String, dynamic>? get today => todaySessions[_planSlot] as Map<String, dynamic>?;

  Map<String, dynamic>? get plannedToday {
    final all = plannedTodayAll;
    return all.where((d) => _slotOf(d) == activeSlot).firstOrNull ?? (activeSlot == 'pm' ? null : all.firstOrNull);
  }

  void pickSlot(String s) {
    slot = s;
    notifyListeners();
  }

  String? get todayGymId => checkin?['gymId'] as String?;

  bool get hasKey {
    final p = settings['provider'];
    final providers = settings['providers'];
    return providers is Map && providers[p] is Map && providers[p]['hasKey'] == true;
  }

  /// Why the AI cannot be used now (cap reached, switched off for this person...), in the server's words.
  /// Null when it can. Everything else of the app goes on.
  String? get aiBlocked => usage['blocked'] == null ? null : '${usage['message'] ?? 'هوش مصنوعی فعلاً در دسترس نیست.'}';

  static String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  /// The app's own day: it can start later than midnight.
  static String get _today => _day(todayDate());

  static String _slotOf(Map d) => const {'am', 'pm'}.contains(d['slot']) ? d['slot'] as String : 'single';

  /// Null when [key] is already running or the job failed. A [quiet] one leaves [error] alone.
  Future<T?> _run<T>(String key, Future<T> Function() job, {bool quiet = false}) async {
    if (busy.contains(key)) return null;
    busy.add(key);
    if (!quiet) error = null;
    // Screens start loads from initState, while a frame is being built: notify after it.
    await Future<void>.delayed(Duration.zero);
    notifyListeners();
    try {
      return await job();
    } on CoachFailure catch (e) {
      if (const {'budget', 'ai_off', 'no_cap'}.contains(e.code)) {
        usage = {...usage, 'blocked': e.code, 'message': e.message};
      }
      if (!quiet) error = e.message;
      return null;
    } catch (e) {
      if (!quiet) error = 'خطای غیرمنتظره: $e';
      return null;
    } finally {
      busy.remove(key);
      notifyListeners();
    }
  }

  /// [_run] that tells whether the job was done.
  Future<bool> _ok(String key, Future<void> Function() job, {bool quiet = false}) async =>
      await _run(key, () async {
        await job();
        return true;
      }, quiet: quiet) ??
      false;

  /// For what is not worth an error on the screen: the next load tries it again.
  Future<void> _quietly(Future<void> Function() job) async {
    try {
      await job();
    } catch (e) {
      debugPrint('coach: $e');
    }
  }

  void _memory(Object? list) {
    lastMemory = [for (final m in (list as List?) ?? const []) if (m is Map<String, dynamic>) m];
    if (lastMemory.any((m) => m['kind'] == 'gym')) unawaited(_quietly(_reloadGyms));
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  /// Shows a message set directly on [error] (refreshes the screen).
  void clearErrorLater() => notifyListeners();

  Future<void>? _loading;

  /// When the last load was answered, and the app's day it was for.
  DateTime? loadedAt;
  String loadedDay = '';

  /// Counts what was changed from here, so an answer that was read before a change does not undo it.
  int _changes = 0;

  /// Loads everything; a second call while one is running waits for the same one.
  Future<void> load({bool quiet = false}) => _loading ??= _load(quiet);

  /// Loads again when a new day began or the last load is older than 10 minutes.
  Future<void> refresh() async {
    if (!available) return;
    final at = loadedAt;
    if (loaded && at != null && loadedDay == _today && DateTime.now().difference(at).inMinutes < 10) return;
    await load(quiet: loaded);
  }

  Future<void> _load(bool quiet) async {
    try {
      var answered = false;
      await _run('load', () async {
        final day = _today;
        late Map<String, dynamic> s;
        for (var i = 0; i < 3; i++) {
          final before = _changes;
          s = await api.status(date: day);
          if (before == _changes) break;
        }
        settings = (s['settings'] as Map<String, dynamic>?) ?? {};
        usage = (s['usage'] as Map<String, dynamic>?) ?? {};
        checkin = s['checkin'] as Map<String, dynamic>?;
        plans = (s['plans'] as Map<String, dynamic>?) ?? {};
        gyms = _maps(s['gyms']);
        onboarded = s['onboarded'] == true;
        readiness = (s['readiness'] as Map<String, dynamic>?) ?? {};
        person = '${s['person'] ?? ''}';
        if (loadedDay != day) slot = slotAt(DateTime.now());
        loadedAt = DateTime.now();
        loadedDay = day;
        loaded = answered = true;
        // A new person still carries the app's placeholder name: use the name they joined with.
        if (fit.profile.name == kDefaultName && person.isNotEmpty && person != kDefaultName) {
          fit.updateProfile(name: person);
        }
        syncPlan();
        _loadTargets();
        _watchOrder();
      }, quiet: quiet);
      if (!answered) return;
      await Future.wait([
        _quietly(() async {
          try {
            await api.people();
            admin = true;
          } on CoachFailure catch (e) {
            if (e.code == 'not_admin') admin = false;
          }
        }),
        _quietly(_loadMeals),
        _quietly(() async => stalled = _maps(await api.stalls())),
        _quietly(mergePlaces),
        if (_habitsDay.isNotEmpty && _habitsDay != _today) _quietly(_readHabits),
      ]);
      notifyListeners();
    } finally {
      _loading = null;
    }
  }

  static List<Map<String, dynamic>> _maps(Object? list) =>
      [for (final x in (list as List?) ?? const []) if (x is Map<String, dynamic>) x];

  // ---------- the coach's plan in the app ----------

  bool _waiting = false;

  /// Writes the coach's sessions of the next seven days into the app's own plan. Writing the same plan
  /// again changes nothing. A day moved by hand stays, unless [force] (a new week).
  void syncPlan({bool force = false}) {
    if (!available) return;
    _keepSessions();
    // Also with [force] only the routine of the open workout waits; the days themselves are already written.
    final done = fit.writeCoachDays(_datedSessions(), force: force);
    if (done) {
      if (_waiting) fit.removeListener(_afterWorkout);
      _waiting = false;
    } else {
      // Something belongs to the workout on the screen: try again when it is closed.
      if (!_waiting) fit.addListener(_afterWorkout);
      _waiting = true;
    }
  }

  /// The coach's own description of a session in the app's plan, or null while it is not loaded.
  Map<String, dynamic>? sessionDay(String routineId) {
    for (final list in _datedSessions().values) {
      for (final s in list) {
        if (s.id == routineId) return s.day;
      }
    }
    return null;
  }

  // One browser can hold several people, and the app opens offline before the server says who this is.
  static String get _sessionsNote => 'coach_sessions:${ServerLink.person ?? ''}';

  static List<String> _namesIn(Map<String, dynamic> day) => [
        for (final key in const ['exercises', 'cardio'])
          for (final e in _maps(day[key]))
            if ('${e['name_fa'] ?? ''}'.trim() case final name when name.isNotEmpty) name,
      ];

  /// Title, minutes and Persian exercise names of the sessions, which a routine has no place for, so they are there offline too.
  void _keepSessions() {
    final all = {
      for (final list in _datedSessions().values)
        for (final s in list) s.id: ['${s.day['title'] ?? ''}'.trim(), (s.day['duration_min'] as num?)?.round() ?? 0, _namesIn(s.day)],
    };
    if (all.isNotEmpty) Store.instance.setNote(_sessionsNote, jsonEncode(all));
  }

  /// Title, planned minutes and Persian exercise names of a coach session; empty and 0 when they are not known.
  ({String title, int minutes, List<String> names}) sessionFacts(String routineId) {
    if (sessionDay(routineId) case final day?) {
      return (title: '${day['title'] ?? ''}'.trim(), minutes: (day['duration_min'] as num?)?.round() ?? 0, names: _namesIn(day));
    }
    try {
      final kept = (jsonDecode(Store.instance.note(_sessionsNote) ?? '{}') as Map)[routineId];
      if (kept case [final String title, final int minutes, final List names]) {
        return (title: title, minutes: minutes, names: [for (final n in names) '$n']);
      }
    } catch (_) {}
    return (title: '', minutes: 0, names: const []);
  }

  /// The coach turned today's planned session into rest: its words about it (can be empty), else null.
  String? get restAdvice {
    for (final s in todaySessions.values) {
      if (s is Map && s['verdict'] == 'rest') return '${s['message_fa'] ?? ''}'.trim();
    }
    return null;
  }

  bool _retrying = false;

  void _afterWorkout() {
    if (_retrying || fit.sessionOpen || fit.isSessionComplete) return;
    _retrying = true;
    // Not inside the app's own change, which may not be finished yet.
    scheduleMicrotask(() {
      _retrying = false;
      if (_waiting) syncPlan();
    });
  }

  /// The sessions by date. Empty without a plan, because a date with an empty list means rest.
  Map<DateTime, List<({String id, Map<String, dynamic> day})>> _datedSessions() {
    final days = _maps(week?['days']);
    final start = todayDate();
    final decided = todaySessions;
    return {
      for (var i = 0; i < 7; i++)
        if (days.isNotEmpty || (i == 0 && decided.isNotEmpty))
          shiftDays(start, i): _sessionsOf(shiftDays(start, i).weekday, days, i == 0 ? decided : const {}),
    };
  }

  List<({String id, Map<String, dynamic> day})> _sessionsOf(
      int weekday, List<Map<String, dynamic>> days, Map<String, dynamic> decided) {
    final bySlot = <String, Map<String, dynamic>>{};
    for (final d in days) {
      if (d['weekday'] == weekday) bySlot.putIfAbsent(_slotOf(d), () => d);
    }
    // Older versions could adjust a day's only session under the name 'am'.
    if (decided.containsKey('am') && !bySlot.containsKey('am')) bySlot.remove('single');
    for (final MapEntry(key: slot, :value) in decided.entries) {
      final day = value is Map ? value['day'] : null;
      if (day is! Map<String, dynamic>) continue;
      if (value['verdict'] == 'rest') {
        bySlot.remove(slot);
      } else {
        bySlot[slot] = day;
      }
    }
    return [
      for (final slot in const ['single', 'am', 'pm'])
        if (bySlot[slot] case final day?)
          (id: coachRoutineId(weekday, slot), day: {...day, 'weekday': weekday, 'slot': slot}),
    ];
  }

  Future<void> newWeek({String note = ''}) => _newWeek(note);

  Future<bool> _newWeek(String note) => _ok('week', () async {
        final r = await _planCall(() => api.newWeek(note: note));
        plans = {...plans, 'week': r['plan'], 'weekAt': DateTime.now().toUtc().toIso8601String()}..remove('today');
        syncPlan(force: true);
        _loadTargets();
        _memory(r['memory']);
      });

  Future<void> adjustToday({String note = '', String? forceSlot}) => _adjustToday(note, forceSlot ?? _planSlot);

  /// The adjustment that is running, and what to do after it: the words by slot.
  (String, String, Object?)? _adjusting;
  final Map<String, String> _adjustNext = {};

  /// One at a time. A call while another one runs is done after it, because that one started without the new
  /// check-in or words; the same call again (a double tap) is not.
  Future<bool> _adjustToday(String note, String slot) async {
    final now = (note, slot, _checkin);
    if (_adjusting != null) {
      if (_adjusting != now) {
        // The server starts from the planned session again, so the words of the running one still count.
        final (running, runs, _) = _adjusting!;
        final earlier = _adjustNext[slot] ?? (runs == slot ? running : '');
        _adjustNext[slot] = {earlier, note}.where((x) => x.isNotEmpty).join('\n');
      }
      return false;
    }
    try {
      _adjusting = now;
      final ok = await _adjust(note, slot);
      while (_adjustNext.isNotEmpty) {
        final next = _adjustNext.keys.first, words = _adjustNext.remove(next)!;
        _adjusting = (words, next, _checkin);
        await _adjust(words, next);
      }
      return ok;
    } finally {
      _adjusting = null;
    }
  }

  Future<bool> _adjust(String note, String slot) => _ok('today', () async {
        final r = await _planCall(() => api.adjustToday(note: note, gymId: todayGymId, slot: slot, date: _today));
        plans = {...plans, 'today': r['today']};
        syncPlan();
        _memory(r['memory']);
      });

  /// A build takes minutes. When the phone lost the connection the server may have finished it: load again soon.
  Future<Map<String, dynamic>> _planCall(Future<Map<String, dynamic>> Function() call) async {
    try {
      return await call();
    } on CoachFailure catch (e) {
      if (e.code == 'network') loadedAt = null;
      rethrow;
    } finally {
      _changes++;
    }
  }

  // ---------- menu ----------

  bool get hasMenu => _maps((meals['week'] as Map?)?['days']).isNotEmpty;

  bool _mealsLoaded = false;

  /// The calorie goal changed after the menu was written: offer a new one. Nothing is rebuilt by itself.
  bool menuOutdated = false;

  void keepMenu() {
    menuOutdated = false;
    notifyListeners();
  }

  /// Counts new menus, so one that was read before does not replace them.
  int _menus = 0;

  Future<void> _loadMeals() async {
    final before = _menus;
    final m = await api.meals();
    if (before == _menus) meals = m;
    _mealsLoaded = true;
    _mirrorMenu();
  }

  void _mirrorMenu({bool replaceOwn = false}) {
    if (meals['week'] case final Map<String, dynamic> menu) {
      fit.mirrorCoachMenu(coachMealPlans(menu), replaceOwn: replaceOwn);
    }
  }

  /// [replaceOwn] also gives the coach the weekdays that have the person's own meal plan: ask first.
  Future<void> newMeals({String note = '', bool replaceOwn = false}) => _newMeals(note, replaceOwn: replaceOwn);

  Future<bool> _newMeals(String note, {bool replaceOwn = false}) => _ok('meals', () async {
        final r = await _planCall(() => api.newMeals(note: note));
        meals = {'week': r['meals'], 'at': DateTime.now().toUtc().toIso8601String()};
        _menus++;
        _mealsLoaded = true;
        menuOutdated = false;
        _mirrorMenu(replaceOwn: replaceOwn);
        _memory(r['memory']);
      });

  // ---------- daily targets ----------

  /// The week targets the person already answered (or never had to), so they are asked about only once.
  static const _targetsNote = 'coach_targets';

  static String _targetsText(Map n) =>
      jsonEncode([for (final k in const ['kcal', 'protein_g', 'carbs_g', 'fat_g', 'water_l']) n[k]]);

  static void _answered(Map n) => Store.instance.setNote(_targetsNote, _targetsText(n));

  NutritionGoals _goalsOf(Map n) {
    int v(Object? x, int now, [num by = 1]) => x is num && x.isFinite && x > 0 ? (x * by).round() : now;
    final g = fit.activeGoals;
    return g.copyWith(
      kcal: v(n['kcal'], g.kcal),
      protein: v(n['protein_g'], g.protein),
      carbs: v(n['carbs_g'], g.carbs),
      fat: v(n['fat_g'], g.fat),
      waterMl: v(n['water_l'], g.waterMl, 1000),
    );
  }

  static bool _sameGoals(NutritionGoals a, NutritionGoals b) => jsonEncode(a.toJson()) == jsonEncode(b.toJson());

  /// Makes the coach's targets the app's goals. Only for a person without goals of their own, or after a yes.
  void applyTargets(Map<String, dynamic> n) {
    final to = _goalsOf(n);
    if (!fit.nutritionGoalsSet || !_sameGoals(to, fit.activeGoals)) fit.setNutritionGoals(to);
    _answered(n);
  }

  Map<String, dynamic>? get _weekTargets => week?['nutrition'] as Map<String, dynamic>?;

  void _loadTargets() {
    final n = _weekTargets;
    // The server writes its correction into the week before anybody said yes, so then the week is no source.
    if (n != null && !fit.nutritionGoalsSet && !_adjusted) applyTargets(n);
    final adj = plans['calorieAdjust'];
    if (!_adjusted || adj is! Map<String, dynamic> || adj['applied'] == true) return;
    // Answered here, but the server did not hear it; or the goal is already this number.
    if (_adjustAnswered(adj) || (fit.nutritionGoalsSet && (adj['to'] as num).round() == fit.activeGoals.kcal)) {
      unawaited(_settle(adj));
    }
  }

  static const _adjustNote = 'coach_adjust';

  static bool _adjustAnswered(Map adj) => Store.instance.note(_adjustNote) == '${adj['at']}';

  /// Whether the last calorie correction is newer than the week plan.
  bool get _adjusted {
    final adj = plans['calorieAdjust'];
    if (adj is! Map || adj['to'] is! num) return false;
    final at = DateTime.tryParse('${adj['at']}'), week = DateTime.tryParse('${plans['weekAt']}');
    return at == null || week == null || !week.isAfter(at);
  }

  Map<String, dynamic>? get _pendingAdjust {
    final adj = plans['calorieAdjust'];
    return _adjusted && adj is Map<String, dynamic> && adj['applied'] != true && !_adjustAnswered(adj) ? adj : null;
  }

  /// The week's targets, while they differ from the goals and wait for an answer.
  Map<String, dynamic>? get _openTargets {
    final n = _weekTargets;
    if (n == null || _adjusted || _sameGoals(_goalsOf(n), fit.activeGoals)) return null;
    return Store.instance.note(_targetsNote) == _targetsText(n) ? null : n;
  }

  /// New targets to ask about. They never replace the person's goals by themselves.
  GoalProposal? get goalProposal {
    final from = fit.activeGoals;
    if (_openTargets case final n?) return GoalProposal(from, _goalsOf(n), '');
    final adj = _pendingAdjust;
    if (adj == null) return null;
    final was = adj['from'];
    var to = _goalsOf({'kcal': adj['to'], 'carbs_g': adj['carbs'], 'fat_g': adj['fat']});
    if (was is num && was.round() != from.kcal) {
      // The numbers were made for the goals of the week. An own goal moves by the same step, 70% of it carbs
      // and 30% fat like on the server; else a cut could raise it.
      final step = (adj['to'] as num) - was;
      to = _goalsOf({
        'kcal': from.kcal + step,
        'carbs_g': from.carbs + step * 0.7 / 4,
        'fat_g': math.max(20, from.fat + step * 0.3 / 9),
      });
    }
    return to.kcal == from.kcal ? null : GoalProposal(from, to, _adjustReason(adj));
  }

  /// The server's own sentence says the change is already made, so this one is built from its numbers.
  static String _adjustReason(Map adj) {
    String kg(num v) => v == 0
        ? 'بدون تغییر'
        : '${'${v.abs()}'.split('').map((c) => c == '.' ? '٫' : '۰۱۲۳۴۵۶۷۸۹'[int.parse(c)]).join()} کیلو '
            '${v > 0 ? 'افزایش' : 'کاهش'} در هفته';
    final rate = adj['rate'], wanted = adj['wanted'];
    return rate is num && wanted is num ? 'روند وزن: ${kg(rate)}؛ هدف: ${kg(wanted)}.' : '';
  }

  /// The person said yes to [goalProposal].
  Future<void> acceptGoals() async {
    final p = goalProposal;
    if (p == null) return;
    final targets = _openTargets, adj = _pendingAdjust;
    fit.setNutritionGoals(p.to);
    if (targets != null) _answered(targets);
    menuOutdated = hasMenu;
    if (adj != null) calorieNote = adj;
    notifyListeners();
    if (adj != null) await _settle(adj);
  }

  Future<void> declineGoals() async {
    final targets = _openTargets, adj = _pendingAdjust;
    if (targets != null) _answered(targets);
    notifyListeners();
    if (adj != null) await _settle(adj);
  }

  Future<void> _settle(Map<String, dynamic> adj) async {
    Store.instance.setNote(_adjustNote, '${adj['at']}');
    await _quietly(() async {
      await api.caloriesApplied();
      adj['applied'] = true;
      _changes++;
    });
    notifyListeners();
  }

  // ---------- check-in ----------

  /// Saves today's check-in. The form shows the last known weight, so a weight equal to it was not measured
  /// today and is left out, unless [weighed] says that the person entered it. Returns whether it was saved.
  Future<bool> saveCheckin(Map<String, Object?> body, {bool weighed = false}) => _ok('checkin', () async {
        final day = todayDate();
        final earlier = checkin?['weight'] as num?;
        final shown = earlier ?? fit.latestBodyweightKg;
        final typed = body['weight'];
        final fresh = typed is num && typed > 0 && (_newWeight(typed, shown) || (weighed && typed != earlier));
        final kg = fresh ? typed : earlier;
        checkin = await api.checkin({...body, 'date': _day(day)}
          ..remove('weight')
          ..addAll({'weight': ?kg}));
        _changes++;
        if (fresh) fit.setBodyweightOn(day, typed.toDouble());
        await _quietly(() async {
          final s = await api.status(date: _day(day));
          if (s['readiness'] case final Map<String, dynamic> r) readiness = r;
        });
      });

  /// Fields are filled with the last weight rounded to 0.1, so that one is not a new measurement.
  static bool _newWeight(num typed, num? last) => last == null || (typed - last).abs() > 0.051;

  /// Until the old screens are gone: the plan is in the app by itself, this only makes sure and counts it.
  ({int routines, int added, List<String> missed})? applyToRoutines({bool onlyToday = false}) {
    syncPlan();
    final ids = {
      for (final e in _datedSessions().entries)
        if (!onlyToday || e.key == todayDate())
          for (final s in e.value) s.id,
    };
    final list = [for (final id in ids) ?fit.routineById(id)];
    if (list.isEmpty) return null;
    return (routines: list.length, added: list.fold(0, (n, r) => n + r.exerciseIds.length), missed: const []);
  }

  Future<void> loadChat() => loadThreads();

  Future<void> loadThreads() => _run('threads', () async {
        threads = [for (final t in await api.threads()) if (t is Map<String, dynamic>) t];
      });

  Future<void> openThread(String? id) => _run('thread', () async {
        // Until the answer is here the old one stays open, so nothing is written into the wrong one.
        final t = id == null ? const <String, dynamic>{} : await api.thread(id);
        _keepUnsent();
        threadId = id;
        chat = id == null ? [] : _messagesOf(id, t);
        threadTitle = '${t['title'] ?? ''}';
        threadSummary = '${t['summary'] ?? ''}';
      });

  /// Messages that did not reach the server, by conversation. They come back when it is opened again; those
  /// without one, because it could not be made either, come back in the next new one.
  final Map<String?, List<Map<String, dynamic>>> _unsent = {};

  void _keepUnsent() {
    final failed = [for (final m in chat) if (m['failed'] == true) m];
    if (failed.isNotEmpty) (_unsent[threadId] ??= []).addAll(failed);
  }

  /// The messages of [thread] from the server, then the unsent ones. When the connection broke after the server
  /// had stored a message, it is no longer unsent.
  List<Map<String, dynamic>> _messagesOf(String id, Map<String, dynamic> thread) {
    final list = _maps(thread['messages']);
    final mine = [for (final m in list.reversed) if (m['role'] == 'me') '${m['text']}'.trim()].take(3);
    return [
      ...list,
      for (final m in _unsent.remove(id) ?? const <Map<String, dynamic>>[])
        if (!mine.contains('${m['text']}'.trim())) m,
    ];
  }

  Future<void> newThread({String title = ''}) => _run('thread', () async {
        final t = await api.newThread(title: title);
        _keepUnsent();
        threadId = t['id'] as String?;
        threadTitle = '${t['title'] ?? ''}';
        threadSummary = '';
        chat = [...?_unsent.remove(null)];
        threads = [for (final x in await api.threads()) if (x is Map<String, dynamic>) x];
      });

  Future<void> deleteThread(String id) => _run('threads', () async {
        await api.deleteThread(id);
        if (threadId == id) {
          threadId = null;
          chat = [];
        }
        threads = [for (final x in await api.threads()) if (x is Map<String, dynamic>) x];
      });

  Future<void> renameThread(String id, String title) => _run('threads', () async {
        await api.renameThread(id, title);
        if (threadId == id) threadTitle = title;
        threads = [for (final x in await api.threads()) if (x is Map<String, dynamic>) x];
      });

  Map<String, dynamic> habits = {};

  /// The app's day the server's [habits] are for, since its 'today' belongs to one day.
  String _habitsDay = '';

  /// False until this person finished the first questionnaire.
  bool onboarded = true;
  Map<String, dynamic> _readiness = {};
  String _readinessDay = '';

  /// Today's readiness. Empty on a new day until the server answered.
  Map<String, dynamic> get readiness => _readinessDay == _today ? _readiness : const {};
  set readiness(Map<String, dynamic> v) {
    _readiness = v;
    _readinessDay = _today;
  }
  String person = '';
  bool admin = false;

  /// The calorie change the person just agreed to, shown once.
  Map<String, dynamic>? calorieNote;

  Future<void> saveIntake(Map<String, Object?> body) => _saveIntake(body);

  Future<bool> _saveIntake(Map<String, Object?> body) => _ok('intake', () async {
        await api.intake(body);
        _changes++;
        onboarded = true;
      });

  bool _finishing = false;

  /// Saves the questionnaire and builds the first week and menu. It lives here and not in the page, because
  /// the page is gone as soon as the answers are saved. When saving fails, [error] says why.
  Future<void> finishIntake(Map<String, Object?> body) async {
    if (_finishing) return;
    _finishing = true;
    try {
      if (!await _saveIntake(body)) return;
      _copyToProfile((body['answers'] as Map?) ?? const {});
      // The coach reads the effort of each set. It can be switched off again in the settings.
      if (!fit.logRpe) fit.setEffortMode(fit.effortScale);
      // An answer that was asked for before the questionnaire was saved is too old.
      await _loading;
      final before = loadedAt;
      await load();
      if (!identical(before, loadedAt)) await buildFirstPlan();
    } finally {
      _finishing = false;
      notifyListeners();
    }
  }

  /// Sex, age, height and weight also go to the app's own profile, so every screen agrees.
  void _copyToProfile(Map a) {
    num? n(String key) => parseFaNum('${a[key] ?? ''}');
    final age = n('سن'), height = n('قد (سانتی‌متر)'), weight = n('وزن (کیلو)');
    fit.updateProfile(
      sex: a['جنسیت'] == 'زن' ? 'female' : a['جنسیت'] == 'مرد' ? 'male' : null,
      ageDelta: age == null ? null : age.round() - fit.profile.age,
      heightDelta: height == null ? null : height - fit.profile.heightCm,
    );
    if (weight != null && weight >= 25 && weight <= 350 && _newWeight(weight, fit.latestBodyweightKg)) {
      fit.setBodyweightOn(todayDate(), weight.toDouble());
    }
  }

  bool _building = false;

  // When the first plan was ordered. Kept on the phone, because the server goes on when the app is closed.
  static String get _orderNote => 'coach_first_plan:${ServerLink.person ?? ''}';

  /// Longer than any build takes. After that the person can order again.
  static const _orderPatience = Duration(minutes: 10);

  /// This app ordered it and knows how it ended.
  bool _ordered = false;
  Timer? _orderCheck;

  /// The first plan was ordered before the app was closed, and the server can still be writing it.
  bool get _orderRuns {
    if (_ordered || !loaded || !onboarded || week != null) return false;
    final at = DateTime.tryParse(Store.instance.note(_orderNote) ?? '');
    return at != null && DateTime.now().difference(at).abs() < _orderPatience;
  }

  void _watchOrder() {
    _orderCheck?.cancel();
    _orderCheck = null;
    // Nothing runs here, so an order without an answer is one the server may still be writing.
    if (!_building) _ordered = false;
    if (week != null && (Store.instance.note(_orderNote) ?? '').isNotEmpty) {
      Store.instance.setNote(_orderNote, '');
      // The app was closed before it could ask for the menu, which comes after the week.
      if (!_ordered) unawaited(buildFirstPlan());
      return;
    }
    if (!_orderRuns) return;
    _orderCheck = Timer(const Duration(seconds: 30), () async {
      if (!available) return;
      await load(quiet: true);
      _watchOrder();
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _orderCheck?.cancel();
    super.dispose();
  }

  /// True from saving the questionnaire until the first week and menu are written.
  bool get buildingFirstPlan => _building || _finishing || _orderRuns;

  /// The questionnaire is done but there is no week plan yet: show a button for [buildFirstPlan].
  bool get needsFirstPlan => loaded && onboarded && week == null && !buildingFirstPlan;

  /// The first plan waits for an AI key.
  bool get firstPlanNeedsKey => needsFirstPlan && !hasKey;

  /// Builds what is still missing of the first week and menu, so trying again does not pay twice.
  Future<void> buildFirstPlan() async {
    if (_building || _orderRuns || !loaded || !onboarded) return;
    if (!hasKey) return notifyListeners();
    _building = true;
    notifyListeners();
    try {
      // A build that lost its connection may be finished on the server: look before paying again.
      if (loadedAt == null) {
        await load();
        if (loadedAt == null) return;
        if (week == null) {
          _ordered = false;
          _watchOrder();
          if (_orderCheck != null) return;
        }
      }
      if (week == null) {
        _ordered = true;
        Store.instance.setNote(_orderNote, DateTime.now().toIso8601String());
        final done = await _newWeek('اولین برنامه بعد از پرسشنامه');
        // Without an answer the server can still be writing: the note stays for the next start.
        if (loadedAt != null) Store.instance.setNote(_orderNote, '');
        if (!done) return;
      }
      if (!_mealsLoaded) await _quietly(_loadMeals);
      // Unknown is not the same as none: a menu that exists is not written again.
      if (_mealsLoaded && !hasMenu) await _newMeals('اولین منو بعد از پرسشنامه');
    } finally {
      _building = false;
      notifyListeners();
    }
  }

  /// The last answer of the server, and the taps it does not know yet, in order.
  Map<String, dynamic> _habitBase = {};
  final List<Map<String, Object?>> _taps = [];
  Future<void>? _sendingTaps;

  /// Counts the taps the server answered, so a list that was read before one does not undo it.
  int _tapped = 0;

  Future<void> loadHabits({bool quiet = false}) => _run('habits', _readHabits, quiet: quiet);

  Future<void> _readHabits() async {
    late Map<String, dynamic> h;
    for (var i = 0; i < 3; i++) {
      final before = _tapped;
      h = await api.habits();
      if (before == _tapped) break;
    }
    _setHabits(h);
  }

  void _setHabits(Map<String, dynamic> doc) {
    _habitsDay = _today;
    _habitBase = doc;
    _showHabits();
  }

  /// [habits] is what the server said plus the taps still on their way.
  void _showHabits() {
    if (_taps.isEmpty) {
      habits = _habitBase;
      return;
    }
    final days = {...((_habitBase['days'] as Map?) ?? const {}).cast<String, dynamic>()};
    final now = {...((_habitBase['today'] as Map?) ?? const {}).cast<String, dynamic>()};
    for (final tap in _taps) {
      final day = {...((days[tap['date']] as Map?) ?? const {}).cast<String, dynamic>()};
      for (final MapEntry(:key, :value) in tap.entries) {
        if (value is! num) continue;
        day[key] = (((day[key] as num?) ?? 0) + value).clamp(0, 200);
        if (key == 'cig' && tap['date'] == _today && now['smoked'] is num) {
          now['smoked'] = ((now['smoked'] as num) + value).clamp(0, 200);
        }
      }
      days['${tap['date']}'] = day;
    }
    habits = {..._habitBase, 'days': days, if (now.isNotEmpty) 'today': now};
  }

  /// Counts at once on the screen; the calls go out one after another, so no fast tap is lost.
  Future<void> logHabit(Map<String, Object?> body) {
    if (_taps.isEmpty) _habitBase = habits;
    _taps.add({...body, 'date': body['date'] ?? _today});
    _showHabits();
    notifyListeners();
    return _sendingTaps ??= _sendTaps();
  }

  Future<void> _sendTaps() async {
    String? failure;
    while (_taps.isNotEmpty) {
      final tap = _taps.first;
      final ok = await _ok('habit', () async {
        final h = await api.logHabit(tap);
        _tapped++;
        _taps.remove(tap);
        _setHabits({..._habitBase, ...h});
      });
      if (ok) continue;
      failure ??= error;
      _taps.remove(tap);
      _showHabits();
    }
    _sendingTaps = null;
    if (failure != null) error = failure;
    notifyListeners();
  }

  Future<void> startQuit(Map<String, Object?> body) => _run('quit', () async {
        await _sendingTaps;
        final r = await api.startQuit(body);
        _memory(r['memory']);
        await _readHabits();
      });

  Future<void> stopQuit() => _run('quit', () async {
        await _sendingTaps;
        await api.stopQuit();
        await _readHabits();
      });

  Future<Map<String, dynamic>?> craving(int level, String trigger) => _run('craving', () async {
        final r = await api.craving({'level': level, 'trigger': trigger});
        await _quietly(_readHabits);
        return r;
      });

  /// Opens the dedicated quit-smoking consultation in the chat tab.
  Future<bool> openSmokingConsult() => _ok('thread', () async {
        final id = '${(await api.smokingConsult())['id']}';
        final full = await api.thread(id);
        _keepUnsent();
        threadId = id;
        chat = _messagesOf(id, full);
        threadTitle = '${full['title'] ?? ''}';
        threadSummary = '${full['summary'] ?? ''}';
      });

  Future<Map<String, dynamic>?> foodText(String text) => _run('food', () async {
        final r = await api.foodText(text);
        _memory(r['memory']);
        return r;
      });

  Future<void> loadStalls() => _run('stalls', () async {
        stalled = [for (final x in await api.stalls()) if (x is Map<String, dynamic>) x];
      });

  Future<void> loadBoard() => _run('board', () async {
        board = [for (final x in await api.board()) if (x is Map<String, dynamic>) x];
      });

  Future<void> newBlock({int weeks = 8, String note = ''}) => _run('block', () async {
        final r = await api.newBlock(weeks: weeks, note: note);
        _changes++;
        plans = {...plans, 'block': r['block']};
        _memory(r['memory']);
      });

  Future<Map<String, dynamic>?> foodPhoto(List<String> photos, {String note = ''}) => _run('food', () async {
        final r = await api.foodPhoto(photos, note: note, consent: true);
        _memory(r['memory']);
        return r;
      });

  /// Week of the current block (1-based), or null.
  int? get blockWeek {
    final b = plans['block'];
    if (b is! Map) return null;
    final start = DateTime.tryParse('${b['start']}');
    if (start == null) return null;
    final w = daysBetween(start, todayDate()) ~/ 7 + 1;
    return w >= 1 && w <= ((b['weeks'] as List?) ?? const []).length ? w : null;
  }

  /// Text that waits in the chat field until the person sends it.
  String? draft;

  /// Opens the chat with [text] ready to send. It costs nothing before the person sends it.
  void ask(String text) {
    if (!available) return;
    draft = text;
    notifyListeners();
    fit.goCoachPage('chat');
  }

  Future<Map<String, dynamic>?> send(String text, {List<String> photos = const [], bool consent = false}) async {
    if (busy.contains('chat')) return null;
    final m = <String, dynamic>{
      'role': 'me',
      'text': text,
      'at': DateTime.now().toUtc().toIso8601String(),
      'photos': photos,
      'consent': consent,
    };
    chat.add(m);
    return _deliver(m);
  }

  /// Sends a message again that is marked with `failed`.
  Future<Map<String, dynamic>?> resend(Map<String, dynamic> message) async {
    if (message['failed'] != true || busy.contains('chat')) return null;
    message.remove('failed');
    return _deliver(message);
  }

  Future<Map<String, dynamic>?> _deliver(Map<String, dynamic> m) async {
    // The person can open another conversation before the answer comes.
    final open = chat;
    var id = threadId;
    final reply = <String, dynamic>{'role': 'coach'};
    notifyListeners();
    final text = '${m['text']}';
    final r = await _run('chat', () async {
      if (id == null) {
        // Without an id the server would continue the newest conversation.
        id = (await api.newThread())['id'] as String?;
        if (identical(open, chat)) threadId = id;
      }
      final r = await api.chat(text,
          threadId: id, photos: [for (final p in (m['photos'] as List?) ?? const []) '$p'], consent: m['consent'] == true);
      if (identical(open, chat)) {
        threadId = r['threadId'] as String? ?? threadId;
        threadTitle = '${r['title'] ?? threadTitle}';
      }
      open.add(reply
        ..addAll({
          'text': r['reply_fa'] ?? '',
          'at': DateTime.now().toUtc().toIso8601String(),
          'redFlag': r['red_flag'],
          'memory': r['memory'],
        }));
      _memory(r['memory']);
      return r;
    });
    if (r == null) {
      m['failed'] = true;
      if (!identical(open, chat)) {
        // Opened again meanwhile, or kept until it is.
        id != null && threadId == id ? chat.add(m) : (_unsent[id] ??= []).add(m);
      }
      notifyListeners();
      return null;
    }
    if (!identical(open, chat) && threadId != null && threadId == id) unawaited(openThread(id));
    await _quietly(() async => threads = _maps(await api.threads()));
    notifyListeners();
    await _act((r['actions'] as List?) ?? const [], text, reply);
    return r;
  }

  /// Does what the reply promised and stores on it what changed: 'week', 'today', 'meals'.
  Future<void> _act(List actions, String note, Map<String, dynamic> reply) async {
    String? failure;
    Future<void> step(String action, String key, Future<bool> Function() job) async {
      if (!actions.contains(action)) return;
      if (busy.contains(key)) {
        failure ??= 'همین حالا یک برنامه در حال ساخت است. چند لحظه‌ی دیگر دوباره بگو.';
      } else if (await job()) {
        reply['changed'] = [...((reply['changed'] as List?) ?? const []), key];
      } else {
        failure ??= error;
      }
    }

    // A new week drops today's version on the server, so it goes first.
    await step('new_week', 'week', () => _newWeek(note));
    await step('update_today', 'today', () => _adjustToday(note, _planSlot));
    await step('new_meals', 'meals', () => _newMeals(note));
    if (failure != null) error = failure;
    notifyListeners();
  }

  Future<Map<String, dynamic>?> bodyAnalysis(Map<String, String> photos, {String note = ''}) => _run('body', () async {
        final r = await api.bodyAnalysis(photos, note: note, consent: true);
        _memory(r['memory']);
        reports = await api.reports();
        return r;
      });

  Future<void> loadHealth() => _run('health', () async {
        health = await api.health();
      });

  Future<bool> saveHealth(Map<String, Object?> body) => _ok('health', () async {
        health = await api.saveHealth(body);
      });

  Future<Map<String, dynamic>?> bloodTest({String text = '', List<String> photos = const []}) => _run('blood', () async {
        final r = await api.bloodTest(text: text, photos: photos, consent: photos.isNotEmpty);
        _memory(r['memory']);
        health = await api.health();
        return r;
      });

  Future<void> loadReports() => _run('reports', () async {
        reports = await api.reports();
      });

  Future<void> weeklyReport() => _run('report', () async {
        final r = await api.weeklyReport();
        _memory(r['memory']);
        reports = await api.reports();
      });

  Future<void> loadMemory() => _run('memory', () async {
        memory = await api.memory();
      });

  Future<bool> editMemory(Map<String, Object?> body) => _ok('memory', () async {
        memory = await api.editMemory(body);
      });

  // ---------- places ----------

  Future<void>? _placeJob;

  /// One at a time: the server only takes the whole list.
  Future<void> _inPlaces(Future<void> Function() job) async {
    while (_placeJob != null) {
      await _placeJob;
    }
    final done = Completer<void>();
    _placeJob = done.future;
    try {
      await job();
    } finally {
      _placeJob = null;
      done.complete();
    }
  }

  Future<void> _reloadGyms() => _inPlaces(() async {
        gyms = _maps(await api.gyms());
        _changes++;
        await _merge();
        notifyListeners();
      });

  /// Makes the app's places and the coach's gyms the same list, by id and then by name.
  Future<void> mergePlaces() => _inPlaces(_merge);

  Future<void> _merge() async {
    if (_takeGyms().isEmpty) return;
    // The server replaces its whole list, and this copy may be old.
    gyms = _maps(await api.gyms());
    final unknown = _takeGyms();
    _changes++;
    if (unknown.isEmpty) return;
    gyms = _maps(await api.saveGyms([...gyms, for (final p in unknown) _gymOf(p)]));
    _changes++;
    _takeGyms();
  }

  /// Copies what the coach knows into the places. Returns the places the server has never seen: [GymPlace.kind]
  /// is only set here, so one that has it was removed on the server and is not sent back.
  List<GymPlace> _takeGyms() {
    final open = [...fit.places];
    GymPlace? take(bool Function(GymPlace) test) {
      final p = open.where(test).firstOrNull;
      open.remove(p);
      return p;
    }

    final matched = {for (final g in gyms) g: take((p) => p.id == g['id'])};
    for (final g in gyms) {
      final id = '${g['id'] ?? ''}', name = '${g['name'] ?? ''}'.trim();
      if (id.isEmpty || name.isEmpty) continue;
      final p = matched[g] ?? take((p) => _sameName(p.name, name));
      List<String> texts(Object? v) => [for (final x in (v as List?) ?? const []) '$x'];
      final kind = '${g['kind'] ?? 'gym'}', extra = texts(g['extra']);
      fit.upsertPlace(
        GymPlace(
          id: id,
          name: p?.name ?? name,
          equipment: p?.equipment ?? _gearOf(kind, extra),
          plates: p?.plates ?? const {},
          bar: p?.bar,
          dumbbells: p?.dumbbells ?? const [],
          kind: kind,
          missing: texts(g['missing']),
          extra: extra,
          notes: '${g['notes'] ?? ''}',
        ),
        replacing: p?.id,
      );
    }
    return [for (final p in open) if (p.kind.isEmpty) p];
  }

  static bool _sameName(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  /// Equipment for the exercise filter of a place that only the coach knew.
  static Set<String> _gearOf(String kind, List<String> extra) {
    if (kind == 'gym') return kEquipment.toSet();
    const words = {
      'Dumbbell': ['دمبل', 'dumbbell'],
      'Barbell': ['هالتر', 'barbell'],
      'Kettlebell': ['کتل', 'kettlebell'],
      'Band': ['کش', 'band'],
      'Rings': ['حلقه', 'rings'],
      'Cable': ['سیم‌کش', 'سیم کش', 'سیمکش', 'cable'],
    };
    final text = extra.join(' ').toLowerCase();
    final cable = words['Cable']!.any(text.contains);
    final rest = words['Cable']!.fold(text, (t, w) => t.replaceAll(w, ' '));
    return {
      'Bodyweight',
      if (cable) 'Cable',
      for (final e in words.entries)
        if (e.key != 'Cable' && e.value.any(rest.contains)) e.key,
    };
  }

  /// The server reads a gym as fully equipped, so what an app place lacks has to be said.
  static Map<String, Object?> _gymOf(GymPlace p) {
    final gym = p.equipment.any(const {'Machine', 'Cable'}.contains);
    const vague = {'Bodyweight', 'Weighted', 'Other'};
    return {
      'id': p.id,
      'name': p.name,
      'kind': gym ? 'gym' : 'home',
      'missing': [if (gym) for (final e in kEquipment) if (!vague.contains(e) && !p.equipment.contains(e)) e],
      'extra': [if (!gym) for (final e in p.equipment) if (!vague.contains(e)) e],
      'notes': p.notes,
    };
  }

  /// Saves the edited list. [known] are the ids that were there when the editing began: one of those that is
  /// missing now was removed, any other was added meanwhile and stays. One without an id keeps the id it
  /// already has on the server. Returns whether it was saved.
  Future<bool> saveGyms(List<Map<String, Object?>> list, {Set<Object?>? known}) => _ok('gyms', () => _inPlaces(() async {
        final before = known ?? {for (final g in gyms) g['id']};
        final now = _maps(await api.gyms());
        final taken = {for (final g in list) ?g['id']};
        final next = [
          for (final g in list)
            if (g['id'] == null)
              {
                ...g,
                'id': ?now
                    .where((x) => _sameName('${x['name']}', '${g['name']}') && taken.add(x['id']))
                    .firstOrNull?['id'],
              }
            else
              g,
        ];
        gyms = _maps(await api.saveGyms([
          ...next,
          for (final x in now)
            if (!before.contains(x['id']) && !taken.contains(x['id'])) x,
        ]));
        _changes++;
        await _merge();
      }));

  Future<bool> saveSettings(Map<String, Object?> body) => _ok('settings', () async {
        settings = await api.saveSettings(body);
        _changes++;
        usage = await api.usage();
      });
}

final coach = CoachState.instance;
