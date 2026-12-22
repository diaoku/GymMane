import 'package:flutter/foundation.dart';

import '../services/coach_api.dart';
import '../services/coach_plan.dart';
import '../models/profile.dart' show kDefaultName;
import 'fit_state.dart';

/// State of the AI coach screens. Everything lives on the server; this keeps the last answers.
class CoachState extends ChangeNotifier {
  CoachState._();
  static final CoachState instance = CoachState._();

  final CoachApi api = CoachApi.instance;

  bool get available => api.available;

  Map<String, dynamic> settings = {};
  Map<String, dynamic> usage = {};
  Map<String, dynamic>? checkin;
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
  String slot = DateTime.now().hour < 14 ? 'am' : 'pm';

  /// Today's sessions decided by the coach, by slot.
  Map<String, dynamic> get todaySessions {
    final t = plans['today'];
    if (t is Map<String, dynamic> && t['date'] == _day(DateTime.now()) && t['sessions'] is Map<String, dynamic>) {
      return t['sessions'] as Map<String, dynamic>;
    }
    return const {};
  }

  /// Planned days for today from the week (one, or two on double-session days).
  List<Map<String, dynamic>> get plannedTodayAll {
    final wd = DateTime.now().weekday;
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

  Map<String, dynamic>? get today => todaySessions[activeSlot] as Map<String, dynamic>?;

  Map<String, dynamic>? get plannedToday {
    final all = plannedTodayAll;
    return all.where((d) => (d['slot'] ?? 'single') == activeSlot).firstOrNull ?? (activeSlot == 'pm' ? null : all.firstOrNull);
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

  static String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<T?> _run<T>(String key, Future<T> Function() job) async {
    if (busy.contains(key)) return null;
    busy.add(key);
    error = null;
    // Screens start loads from initState, while a frame is being built: notify after it.
    await Future<void>.delayed(Duration.zero);
    notifyListeners();
    try {
      return await job();
    } on CoachFailure catch (e) {
      error = e.message;
      return null;
    } catch (e) {
      error = 'خطای غیرمنتظره: $e';
      return null;
    } finally {
      busy.remove(key);
      notifyListeners();
    }
  }

  void _memory(Object? list) {
    lastMemory = [for (final m in (list as List?) ?? const []) if (m is Map<String, dynamic>) m];
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  /// Shows a message set directly on [error] (refreshes the screen).
  void clearErrorLater() => notifyListeners();

  Future<void> load() => _run('load', () async {
        final s = await api.status();
        settings = (s['settings'] as Map<String, dynamic>?) ?? {};
        usage = (s['usage'] as Map<String, dynamic>?) ?? {};
        checkin = s['checkin'] as Map<String, dynamic>?;
        plans = (s['plans'] as Map<String, dynamic>?) ?? {};
        gyms = [for (final g in (s['gyms'] as List?) ?? const []) if (g is Map<String, dynamic>) g];
        onboarded = s['onboarded'] == true;
        readiness = (s['readiness'] as Map<String, dynamic>?) ?? {};
        person = '${s['person'] ?? ''}';
        // A new person still carries the app's placeholder name: use the name they joined with.
        if (fit.profile.name == kDefaultName && person.isNotEmpty) fit.updateProfile(name: person);
        _applyCalories();
        try {
          await api.people();
          admin = true;
        } catch (_) {
          admin = false;
        }
        meals = await api.meals();
        try {
          stalled = [for (final x in await api.stalls()) if (x is Map<String, dynamic>) x];
        } catch (_) {}
        loaded = true;
      });

  Future<void> saveCheckin(Map<String, Object?> body) => _run('checkin', () async {
        checkin = await api.checkin(body);
        readiness = await api.readiness();
        final w = body['weight'];
        if (w is num && w > 0) fit.addBodyweight(w.toDouble());
      });

  Future<void> newWeek({String note = ''}) => _run('week', () async {
        final r = await api.newWeek(note: note);
        plans['week'] = r['plan'];
        plans['weekAt'] = DateTime.now().toUtc().toIso8601String();
        plans.remove('today');
        _memory(r['memory']);
      });

  Future<void> adjustToday({String note = '', String? forceSlot}) => _run('today', () async {
        final r = await api.adjustToday(note: note, gymId: todayGymId, slot: forceSlot ?? activeSlot);
        plans['today'] = r['today'];
        _memory(r['memory']);
      });

  Future<void> newMeals({String note = ''}) => _run('meals', () async {
        final r = await api.newMeals(note: note);
        meals = {'week': r['meals'], 'at': DateTime.now().toUtc().toIso8601String()};
        _memory(r['memory']);
      });

  /// Adds the week (or only today) to the app's routines. Returns how many exercises were added.
  ({int routines, int added, List<String> missed})? applyToRoutines({bool onlyToday = false}) {
    Map<String, dynamic>? source;
    int? weekday;
    if (onlyToday) {
      final day = (today?['day'] as Map<String, dynamic>?) ?? plannedToday;
      if (day == null) return null;
      source = {'days': [day]};
      weekday = (day['weekday'] as num?)?.toInt();
    } else {
      source = week;
    }
    if (source == null) return null;
    final plans = coachRoutines(source, onlyWeekday: weekday, group: onlyToday ? 'مربی · امروز' : 'مربی · این هفته');

    if (plans.isEmpty) return null;
    final r = fit.applyPlan(plans, schedule: !onlyToday);
    return (routines: r.routines, added: r.added, missed: r.missed);
  }

  Future<void> loadChat() => loadThreads();

  Future<void> loadThreads() => _run('threads', () async {
        threads = [for (final t in await api.threads()) if (t is Map<String, dynamic>) t];
      });

  Future<void> openThread(String? id) => _run('thread', () async {
        threadId = id;
        if (id == null) {
          chat = [];
          threadTitle = '';
          threadSummary = '';
          return;
        }
        final t = await api.thread(id);
        chat = [for (final m in (t['messages'] as List?) ?? const []) if (m is Map<String, dynamic>) m];
        threadTitle = '${t['title'] ?? ''}';
        threadSummary = '${t['summary'] ?? ''}';
      });

  Future<void> newThread({String title = ''}) => _run('thread', () async {
        final t = await api.newThread(title: title);
        threadId = t['id'] as String?;
        threadTitle = '${t['title'] ?? ''}';
        threadSummary = '';
        chat = [];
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

  /// False until this person finished the first questionnaire.
  bool onboarded = true;
  Map<String, dynamic> readiness = {};
  String person = '';
  bool admin = false;

  /// The last automatic calorie change, shown once.
  Map<String, dynamic>? calorieNote;

  Future<void> saveIntake(Map<String, Object?> body) => _run('intake', () async {
        await api.intake(body);
        onboarded = true;
      });

  /// Applies a calorie correction the coach made to the app's nutrition goals, once.
  void _applyCalories() {
    final adj = plans['calorieAdjust'];
    if (adj is! Map || adj['applied'] == true || adj['to'] is! num) return;
    final g = fit.activeGoals;
    fit.setNutritionGoals(g.copyWith(
      kcal: (adj['to'] as num).round(),
      carbs: (adj['carbs'] as num?)?.round() ?? g.carbs,
      fat: (adj['fat'] as num?)?.round() ?? g.fat,
    ));
    adj['applied'] = true;
    calorieNote = adj.cast<String, dynamic>();
    api.caloriesApplied();
  }

  Future<void> loadHabits() => _run('habits', () async {
        habits = await api.habits();
      });

  Future<void> logHabit(Map<String, Object?> body) => _run('habit', () async {
        final h = await api.logHabit(body);
        habits = {...habits, ...h};
      });

  Future<void> startQuit(Map<String, Object?> body) => _run('quit', () async {
        final r = await api.startQuit(body);
        _memory(r['memory']);
        habits = await api.habits();
      });

  Future<void> stopQuit() => _run('quit', () async {
        await api.stopQuit();
        habits = await api.habits();
      });

  Future<Map<String, dynamic>?> craving(int level, String trigger) => _run('craving', () async {
        final r = await api.craving({'level': level, 'trigger': trigger});
        habits = await api.habits();
        return r;
      });

  /// Opens the dedicated quit-smoking consultation in the chat tab.
  Future<void> openSmokingConsult() => _run('thread', () async {
        final t = await api.smokingConsult();
        threadId = t['id'] as String?;
        final full = await api.thread('$threadId');
        chat = [for (final m in (full['messages'] as List?) ?? const []) if (m is Map<String, dynamic>) m];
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
        plans['block'] = r['block'];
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
    final w = DateTime.now().difference(start).inDays ~/ 7 + 1;
    return w >= 1 && w <= ((b['weeks'] as List?) ?? const []).length ? w : null;
  }

  Future<Map<String, dynamic>?> send(String text, {List<String> photos = const [], bool consent = false}) {
    chat.add({'role': 'me', 'text': text, 'at': DateTime.now().toUtc().toIso8601String(), 'photos': photos});
    notifyListeners();
    return _run('chat', () async {
      final r = await api.chat(text, threadId: threadId, photos: photos, consent: consent);
      threadId = r['threadId'] as String? ?? threadId;
      threadTitle = '${r['title'] ?? threadTitle}';
      threads = [for (final x in await api.threads()) if (x is Map<String, dynamic>) x];
      chat.add({'role': 'coach', 'text': r['reply_fa'] ?? '', 'redFlag': r['red_flag'], 'memory': r['memory']});
      _memory(r['memory']);
      final actions = (r['actions'] as List?) ?? const [];
      if (actions.contains('update_today')) {
        await api.adjustToday(note: text, gymId: todayGymId, slot: activeSlot).then((t) => plans['today'] = t['today']);
      }
      if (actions.contains('new_week')) {
        final w = await api.newWeek(note: text);
        plans['week'] = w['plan'];
      }
      if (actions.contains('new_meals')) {
        final m = await api.newMeals(note: text);
        meals = {'week': m['meals']};
      }
      return r;
    });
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

  Future<void> saveHealth(Map<String, Object?> body) => _run('health', () async {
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

  Future<void> editMemory(Map<String, Object?> body) => _run('memory', () async {
        memory = await api.editMemory(body);
      });

  Future<void> saveGyms(List<Map<String, Object?>> list) => _run('gyms', () async {
        gyms = [for (final g in await api.saveGyms(list)) if (g is Map<String, dynamic>) g];
      });

  Future<void> saveSettings(Map<String, Object?> body) => _run('settings', () async {
        settings = await api.saveSettings(body);
        usage = await api.usage();
      });
}

final coach = CoachState.instance;
