import 'dart:convert';
import 'dart:math';

import '../app_data.dart';
import '../media_store.dart';
import '../state_store.dart';
import 'coach_store.dart';
import 'context.dart';
import 'llm.dart';
import 'memory.dart';
import 'prompts.dart';
import 'push.dart';

/// API keys and defaults that come from the server environment.
class CoachKeys {
  const CoachKeys({this.jarvis, this.anthropic, this.openai, this.gemini, this.provider, this.budgetUsd, this.budgetToman});

  final String? jarvis;
  final String? anthropic;
  final String? openai;
  final String? gemini;
  final String? provider;
  final double? budgetUsd;
  final double? budgetToman;

  factory CoachKeys.fromEnvironment(Map<String, String> env) {
    String? read(String k) {
      final v = env[k]?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    return CoachKeys(
      jarvis: read('GYMMANE_AI_KEY_JARVIS') ?? read('JARVIS_API_KEY'),
      anthropic: read('GYMMANE_AI_KEY_ANTHROPIC') ?? read('ANTHROPIC_API_KEY'),
      openai: read('GYMMANE_AI_KEY_OPENAI') ?? read('OPENAI_API_KEY'),
      gemini: read('GYMMANE_AI_KEY_GEMINI') ?? read('GEMINI_API_KEY'),
      provider: read('GYMMANE_AI_PROVIDER'),
      budgetUsd: double.tryParse(read('GYMMANE_AI_BUDGET_USD') ?? ''),
      budgetToman: double.tryParse(read('GYMMANE_AI_BUDGET_TOMAN') ?? ''),
    );
  }

  String? of(String provider) => switch (provider) {
        'jarvis' => jarvis,
        'anthropic' => anthropic,
        'openai' => openai,
        'gemini' => gemini,
        _ => null,
      };
}

class CoachError implements Exception {
  CoachError(this.code, this.message, {this.status = 400});

  final String code;
  final String message;
  final int status;
}

/// Per-person settings, kept in `coach/settings.json`.
class CoachSettings {
  CoachSettings(this.raw);

  final Map<String, Object?> raw;

  String get provider => '${raw['provider'] ?? ''}';

  String model(String task) {
    final models = (raw['models'] as Map?) ?? const {};
    final list = providerModels[provider] ?? const <String>[];
    final m = '${models[task] ?? ''}';
    if (m.isNotEmpty) return m;
    final d = taskDefaults[provider]?[task];
    if (d != null) return d;
    return list.isEmpty ? '' : list.first;
  }

  /// Monthly spending limit in USD (Claude, OpenAI, Gemini), 0 = no limit.
  double get budgetUsd => (raw['budgetUsd'] as num?)?.toDouble() ?? 0;

  /// Monthly spending limit in toman (Jarvis), 0 = no limit.
  double get budgetToman => (raw['budgetToman'] as num?)?.toDouble() ?? 0;

  /// Toman per million tokens on Jarvis (plans differ).
  double get tomanPerMillion => (raw['tomanPerMillion'] as num?)?.toDouble() ?? jarvisTomanPerMillion;

  /// A second model checks week plans and meal plans before they are saved.
  bool get review => raw['review'] != false;

  bool get sharePartner => raw['sharePartner'] == true;

  String? storedKey(String provider) {
    final keys = raw['keys'];
    final k = keys is Map ? keys[provider] : null;
    return k is String && k.isNotEmpty ? k : null;
  }

  /// What the browser may see: never the keys themselves.
  Map<String, Object?> public(CoachKeys env) {
    final keys = (raw['keys'] as Map?) ?? const {};
    return {
      'provider': provider,
      'models': {for (final t in CoachTask.all) t: model(t)},
      'budgetUsd': budgetUsd,
      'budgetToman': budgetToman,
      'tomanPerMillion': tomanPerMillion,
      'review': review,
      'sharePartner': sharePartner,
      'labels': modelLabels,
      'providers': {
        for (final p in providerModels.keys)
          p: {
            'models': providerModels[p],
            'currency': p == 'jarvis' ? 'IRT' : 'USD',
            'hasKey': env.of(p) != null || (keys[p] is String && (keys[p] as String).isNotEmpty),
            'fromServer': env.of(p) != null,
          },
      },
    };
  }
}

abstract final class CoachTask {
  static const plan = 'plan'; // week plan, day adjust, report
  static const meals = 'meals'; // meal plans and macros
  static const chat = 'chat'; // chat and quick answers
  static const vision = 'vision'; // body photos and blood test photos
  static const review = 'review'; // second opinion on plans and meals
  static const all = [plan, meals, chat, vision, review];
}

/// Another person on the same server whose coach may share a short note.
typedef PartnerNotes = Future<String> Function(String self);

/// Leaderboard numbers of the other people who share with their partner.
typedef PartnerBoard = Future<List<Map<String, Object?>>> Function(String self);

/// The AI coach of one person.
class Coach {
  Coach({
    required this.store,
    required this.state,
    required this.media,
    required this.env,
    this.partnerNotes,
    this.partnerBoard,
    this.providerFor,
    this.person = '',
  });

  final PartnerBoard? partnerBoard;

  final CoachStore store;
  final StateStore state;
  final MediaFiles media;
  final CoachKeys env;
  final PartnerNotes? partnerNotes;
  final String person;

  /// Lets tests swap the network provider.
  final LlmProvider Function(String provider, String key)? providerFor;

  Future<void> open() => store.open();

  /// Set by the server once its VAPID keys are loaded.
  WebPush? push;

  // ---------- settings and usage ----------

  Future<CoachSettings> settings() async {
    final raw = await store.readMap('settings');
    if ('${raw['provider'] ?? ''}'.isEmpty) {
      raw['provider'] = env.provider ??
          (env.jarvis != null
              ? 'jarvis'
              : env.anthropic != null
                  ? 'anthropic'
                  : env.openai != null
                      ? 'openai'
                      : env.gemini != null
                          ? 'gemini'
                          : 'jarvis');
    }
    if (raw['budgetUsd'] == null && env.budgetUsd != null) raw['budgetUsd'] = env.budgetUsd;
    if (raw['budgetToman'] == null && env.budgetToman != null) raw['budgetToman'] = env.budgetToman;
    return CoachSettings(raw);
  }

  Future<Map<String, Object?>> updateSettings(Map<String, Object?> body) async {
    final s = await settings();
    final raw = Map<String, Object?>.of(s.raw);
    if (body['provider'] is String && providerModels.containsKey(body['provider'])) raw['provider'] = body['provider'];
    if (body['models'] is Map) {
      final models = Map<String, Object?>.of((raw['models'] as Map?)?.cast<String, Object?>() ?? {});
      (body['models'] as Map).forEach((k, v) {
        if (CoachTask.all.contains(k) && v is String && v.length < 80) models['$k'] = v.trim();
      });
      raw['models'] = models;
    }
    if (body['budgetUsd'] is num) raw['budgetUsd'] = (body['budgetUsd'] as num).toDouble().clamp(0, 10000);
    if (body['budgetToman'] is num) raw['budgetToman'] = (body['budgetToman'] as num).toDouble().clamp(0, 1e10);
    if (body['tomanPerMillion'] is num && (body['tomanPerMillion'] as num) > 0) {
      raw['tomanPerMillion'] = (body['tomanPerMillion'] as num).toDouble();
    }
    if (body['review'] is bool) raw['review'] = body['review'];
    if (body['sharePartner'] is bool) raw['sharePartner'] = body['sharePartner'];
    if (body['keys'] is Map) {
      final keys = Map<String, Object?>.of((raw['keys'] as Map?)?.cast<String, Object?>() ?? {});
      (body['keys'] as Map).forEach((k, v) {
        if (!providerModels.containsKey(k) || v is! String) return;
        if (v.trim().isEmpty) {
          keys.remove(k);
        } else {
          keys['$k'] = v.trim();
        }
      });
      raw['keys'] = keys;
    }
    await store.write('settings', raw);
    return CoachSettings(raw).public(env);
  }

  Future<Map<String, Object?>> usage() async {
    final list = (await store.readList('usage')).whereType<Map>().toList();
    final month = DateTime.now().toUtc().toIso8601String().substring(0, 7);
    var spent = 0.0, toman = 0.0, calls = 0, tokens = 0;
    final byOp = <String, int>{};
    for (final u in list) {
      if (!'${u['at']}'.startsWith(month)) continue;
      spent += (u['usd'] as num?)?.toDouble() ?? 0;
      toman += (u['toman'] as num?)?.toDouble() ?? 0;
      final t = ((u['in'] as num?) ?? 0) + ((u['out'] as num?) ?? 0) + ((u['cr'] as num?) ?? 0) + ((u['cw'] as num?) ?? 0);
      tokens += t.toInt();
      calls++;
      byOp['${u['op']}'] = (byOp['${u['op']}'] ?? 0) + t.toInt();
    }
    final s = await settings();
    return {
      'month': month,
      'usd': spent,
      'toman': toman,
      'tokens': tokens,
      'calls': calls,
      'byOp': byOp,
      'budgetUsd': s.budgetUsd,
      'budgetToman': s.budgetToman,
      'currency': s.provider == 'jarvis' ? 'IRT' : 'USD',
    };
  }

  // ---------- the model call ----------

  Future<(Map<String, Object?>, List<MemoryChange>)> _ask({
    required String op,
    required String task,
    required String instruction,
    required Map<String, Object?> schema,
    String context = '',
    List<LlmMessage> history = const [],
    List<LlmImage> images = const [],
    String effort = 'high',
    String? gymId,
    bool remember = true,
    String system = coachSystem,
  }) async {
    final s = await settings();
    final provider = s.provider;
    final key = env.of(provider) ?? s.storedKey(provider);
    if (key == null) {
      throw CoachError('no_key', 'هنوز کلید API برای $provider تنظیم نشده. از تنظیمات مربی کلید را وارد کنید.', status: 412);
    }
    final u = await usage();
    if (provider == 'jarvis' && s.budgetToman > 0 && (u['toman'] as double) >= s.budgetToman) {
      throw CoachError('budget', 'سقف هزینه‌ی این ماه (${s.budgetToman.toStringAsFixed(0)} تومان) پر شده است.', status: 402);
    }
    if (provider != 'jarvis' && s.budgetUsd > 0 && (u['usd'] as double) >= s.budgetUsd) {
      throw CoachError('budget', 'سقف هزینه‌ی این ماه (${s.budgetUsd} دلار) پر شده است.', status: 402);
    }
    final memory = await CoachMemory.load(store);
    final gyms = await Gym.load(store);
    final llm = providerFor?.call(provider, key) ??
        switch (provider) {
          'jarvis' => OpenAiProvider(key, base: jarvisBase, name: 'jarvis', gateway: true),
          'openai' => OpenAiProvider(key),
          'gemini' => GeminiProvider(key),
          _ => AnthropicProvider(key),
        };
    final model = s.model(task);
    // The full context has the allergies already; the short requests must know them too.
    if (context.isEmpty) context = CoachContext.allergyRule(await store.readMap('health'));
    final request = LlmRequest(
      model: model,
      system: system,
      stableContext: '${memory.render()}\n\n${Gym.render(gyms, gymId)}',
      messages: [
        ...history,
        LlmMessage('user', [if (context.isNotEmpty) context, '# Task\n$instruction'].join('\n\n'), images: images),
      ],
      schema: schema,
      effort: effort,
      maxTokens: 32000,
    );
    final reply = await llm.complete(request);
    final price = priceOf(model, provider: provider, tomanPerMillion: s.tomanPerMillion);
    await store.append('usage', {
      'at': DateTime.now().toUtc().toIso8601String(),
      'op': op,
      'model': reply.model.isEmpty ? model : reply.model,
      ...reply.usage.toJson(),
      if (price.currency == 'IRT') 'toman': price.cost(reply.usage) else 'usd': price.cost(reply.usage),
    }, keep: 5000);
    if (reply.refused) throw CoachError('refused', 'مدل به این درخواست پاسخ نداد. لطفاً متن را تغییر دهید.', status: 422);
    final json = reply.json;
    if (json is! Map<String, Object?>) throw CoachError('bad_answer', 'پاسخ مدل قابل خواندن نبود؛ دوباره امتحان کنید.', status: 502);
    if (!remember) return (json, <MemoryChange>[]);
    final changes = [
      ...memory.apply(json['memory'], src: op),
      ...Gym.apply(gyms, json['gyms']),
    ];
    if (changes.any((c) => c.kind != 'gym')) await memory.save(store);
    if (changes.any((c) => c.kind == 'gym')) await Gym.save(store, gyms);
    return (json, changes);
  }

  /// [date] is the athlete's own day ('YYYY-MM-DD'); it can differ from the server's around midnight.
  Future<CoachContext> _context({String? date}) async {
    final text = state.current.text;
    Map<String, dynamic> map = {};
    if (text != null) {
      try {
        map = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {}
    }
    final s = await settings();
    return CoachContext(
      state: map,
      checkins: await store.readList('checkins'),
      health: await store.readMap('health'),
      plans: await store.readMap('plans'),
      habits: await store.readMap('habits'),
      tests: ((await store.readMap('reports'))['tests'] as List?) ?? const [],
      partnerNote: s.sharePartner && partnerNotes != null ? await partnerNotes!(person) : '',
      now: date == null || date == _day(DateTime.now()) ? null : DateTime.parse('${date}T23:59:00'),
    );
  }

  static String _day(DateTime d) => dayKey(d);

  // ---------- check-in ----------

  /// Saves today's check-in. One per day: a second one on the same day replaces the first.
  Future<Map<String, Object?>> checkin(Map<String, Object?> body) async {
    final gyms = await Gym.load(store);
    final gym = gyms.where((g) => g.id == body['gymId']).firstOrNull;
    num? n(String k, num lo, num hi) {
      final v = body[k];
      return v is num && v >= lo && v <= hi ? v : null;
    }

    final entry = <String, Object?>{
      'date': parseDayKey(body['date']) ?? _day(DateTime.now()),
      'at': DateTime.now().toUtc().toIso8601String(),
      'weight': ?n('weight', 25, 350),
      'sleepH': ?n('sleepH', 0, 24),
      'sleepQ': ?n('sleepQ', 1, 5),
      'energy': ?n('energy', 1, 10),
      'stress': ?n('stress', 1, 10),
      'soreness': ?n('soreness', 1, 10),
      'rhr': ?n('rhr', 25, 140),
      'hrv': ?n('hrv', 5, 300),
      'steps': ?n('steps', 0, 100000),
      if (gym != null) 'gymId': gym.id,
      if (gym != null) 'gymName': gym.name,
      'pain': [
        for (final p in (body['pain'] as List?) ?? const [])
          if (p is Map && '${p['area'] ?? ''}'.isNotEmpty)
            {'area': '${p['area']}', 'level': (p['level'] as num?)?.clamp(0, 10) ?? 5, 'note': '${p['note'] ?? ''}'},
      ],
      'note': '${body['note'] ?? ''}'.trim(),
      'shots': [for (final s in (body['shots'] as List?) ?? const []) if (MediaFiles.validName('$s')) '$s'],
    };
    final list = (await store.readList('checkins')).whereType<Map>().where((c) => c['date'] != entry['date']).toList();
    await store.write('checkins', [...list, entry]..sort((a, b) => '${a['date']}'.compareTo('${b['date']}')));
    return entry;
  }

  Future<Map<String, Object?>?> todayCheckin({String? date}) async {
    final today = date ?? _day(DateTime.now());
    return (await store.readList('checkins')).whereType<Map<String, Object?>>().where((c) => c['date'] == today).firstOrNull;
  }

  // ---------- plans ----------

  /// Sends a finished plan to the review model; when it finds real problems the main model fixes them.
  Future<(Map<String, Object?>, Map<String, Object?>?)> _reviewed({
    required String op,
    required String what,
    required Map<String, Object?> draft,
    required Map<String, Object?> schema,
    required String context,
    required String instruction,
    required String task,
    String? gymId,
  }) async {
    final s = await settings();
    if (!s.review) return (draft, null);
    Map<String, Object?> review;
    try {
      (review, _) = await _ask(
        op: '$op-review',
        task: CoachTask.review,
        effort: 'high',
        gymId: gymId,
        remember: false,
        system: reviewSystem,
        context: context,
        instruction: '''
Review this $what written by the head coach for this athlete. Original request to the head coach:
"""$instruction"""

The $what (JSON):
${jsonEncode(_withoutOps(draft))}''',
        schema: reviewSchema,
      );
    } on CoachError {
      rethrow;
    } catch (_) {
      return (draft, null);
    }
    final fixes = [for (final f in (review['must_fix'] as List?) ?? const []) '$f'];
    if (review['approved'] == true || fixes.isEmpty) return (draft, review);
    final (fixed, _) = await _ask(
      op: '$op-fix',
      task: task,
      effort: 'high',
      gymId: gymId,
      remember: false,
      context: context,
      instruction: '''
$instruction

You already wrote the draft below. A second senior coach reviewed it and asks for these fixes:
${fixes.map((f) => '- $f').join('\n')}
Return the complete corrected $what (same schema). Keep everything that was not criticised.

Draft:
${jsonEncode(_withoutOps(draft))}''',
      schema: schema,
    );
    fixed['memory'] = draft['memory'];
    if (draft.containsKey('gyms')) fixed['gyms'] = draft['gyms'];
    return (fixed, {...review, 'fixed': true});
  }

  static Map<String, Object?> _withoutOps(Map<String, Object?> json) =>
      Map.of(json)..remove('memory')..remove('gyms');

  Future<String> _sessionsPerDay() async {
    final m = await CoachMemory.load(store);
    return '${m.profile['جلسه در روز'] ?? m.profile['sessionsPerDay'] ?? ''}';
  }

  Future<String> _blockNote() async {
    final block = (await store.readMap('plans'))['block'] as Map?;
    final w = blockWeek(block, DateTime.now());
    if (block == null || w == null) return '';
    final week = ((block['weeks'] as List?) ?? const []).whereType<Map>().where((x) => x['week'] == w).firstOrNull;
    return 'This is week $w of the training block "${block['name_fa']}" (goal: ${block['goal_fa']}). '
        'Follow this week of the block: ${jsonEncode(week)}';
  }

  Future<Map<String, Object?>> newWeek({String note = ''}) async {
    final ctx = await _context();
    final checkin = await todayCheckin();
    final perDay = await _sessionsPerDay();
    final context = ctx.render();
    final instruction = '''
Build the training plan for the next 7 days starting today (${ctx.today}). Include every weekday (rest days too)
with weekday numbers 1=Monday … 7=Sunday. The athletes train almost every day: combine strength, cardio and
corrective work so that recovery stays good, and keep in mind the partner note if there is one.
Sessions per day wanted by the athlete: ${perDay.isEmpty ? 'one, unless they asked for two' : perDay}. When a day has two
sessions, return two entries for that weekday with slot "am" and "pm" (for example strength in one and cardio
or a weak-point/corrective session in the other) and keep at least ~6 hours between them; otherwise use slot "single".
Base every load on the logged sets and progress it. Set daily nutrition targets for this week.
${await _blockNote()}
${note.isEmpty ? '' : 'The athlete says: "$note"'}''';
    final (draft, changes) = await _ask(
      op: 'week',
      task: CoachTask.plan,
      effort: 'high',
      gymId: checkin?['gymId'] as String?,
      context: context,
      instruction: instruction,
      schema: weekPlanSchema,
    );
    final (json, review) = await _reviewed(
      op: 'week',
      what: 'week training plan',
      draft: draft,
      schema: weekPlanSchema,
      context: context,
      instruction: instruction,
      task: CoachTask.plan,
      gymId: checkin?['gymId'] as String?,
    );
    if (review != null) json['review'] = review;
    final plans = await store.readMap('plans');
    final history = [...((plans['history'] as List?) ?? const []), if (plans['week'] != null) {'at': plans['weekAt'], 'week': plans['week']}];
    plans
      ..['week'] = json
      ..['weekAt'] = DateTime.now().toUtc().toIso8601String()
      ..['history'] = history.length > 12 ? history.sublist(history.length - 12) : history
      ..remove('today');
    await store.write('plans', plans);
    return {'plan': json, 'memory': [for (final c in changes) c.toJson()]};
  }

  /// Adjusts one of today's sessions ([slot]: single, am or pm) to the check-in, the gym and the athlete's words.
  Future<Map<String, Object?>> adjustToday({String note = '', String? gymId, String slot = 'single', String? date}) async {
    if (!const {'single', 'am', 'pm'}.contains(slot)) slot = 'single';
    final today = date ?? _day(DateTime.now());
    final ctx = await _context(date: today);
    final checkin = await todayCheckin(date: today);
    final plans = await store.readMap('plans');
    final weekday = DateTime.parse(today).weekday;
    final days = ((plans['week'] as Map?)?['days'] as List?)?.whereType<Map>().where((d) => d['weekday'] == weekday).toList() ?? [];
    final planned = days.where((d) => (d['slot'] ?? 'single') == slot).firstOrNull ?? (slot == 'single' ? days.firstOrNull : null);
    Map<String, Object?> decided(Map<String, Object?> plans) {
      final t = plans['today'];
      return t is Map && t['date'] == today && t['sessions'] is Map ? {...(t['sessions'] as Map).cast<String, Object?>()} : {};
    }

    final other = decided(plans).entries.where((e) => e.key != slot).map((e) => '${e.key}: ${jsonEncode((e.value as Map?)?['day'])}').join('\n');
    final label = switch (slot) { 'am' => 'the first (morning) session', 'pm' => 'the second (evening) session', _ => "today's session" };
    final (json, changes) = await _ask(
      op: 'today',
      task: CoachTask.plan,
      effort: 'medium',
      gymId: gymId ?? checkin?['gymId'] as String?,
      context: ctx.render(workoutDays: 10, full: false),
      instruction: '''
Decide $label. ${planned == null ? 'There is no plan for it yet: create one that fits the week.' : 'Planned:\n${jsonEncode(planned)}'}
${other.isEmpty ? '' : 'Already decided for today (do not overload the same muscles twice):\n$other\n'}Workouts already logged today are in the log above: count them.
Adjust it to today's check-in (sleep, energy, stress, pain, soreness), to the gym marked TODAY (its missing
equipment) and to the athlete's words. Keep it as planned when nothing calls for a change. Use slot "$slot".
${checkin == null ? 'No check-in today.' : ''}${note.isEmpty ? '' : '\nThe athlete says: "$note"'}''',
      schema: dayAdjustSchema,
    );
    // Read again: the other session may have been decided while the AI was answering.
    final fresh = await store.readMap('plans');
    final current = <String, Object?>{'date': today, 'sessions': {...decided(fresh), slot: json}};
    fresh['today'] = current;
    await store.write('plans', fresh);
    return {'today': current, 'memory': [for (final c in changes) c.toJson()]};
  }

  Future<Map<String, Object?>> plans() async => store.readMap('plans');

  // ---------- meals ----------

  Future<Map<String, Object?>> newMeals({String note = ''}) async {
    final ctx = await _context();
    final context = ctx.render(workoutDays: 7, full: false);
    final instruction = '''
Write a 7-day meal plan (weekday 1=Monday … 7=Sunday) with Iranian food that fits the training of each day of
the current week plan (more carbs around hard sessions, and around both sessions on double days), the nutrition
targets, body weight trend, goals, blood tests and every food fact in memory. Give grams and accurate macros
for every item (raw or cooked weight stated in the name), make each day's totals match the targets within 5%,
short recipes for cooked dishes and a personal shopping list for the week for this athlete only. Keep it practical for cooking at home.
${note.isEmpty ? '' : 'The athlete says: "$note"'}''';
    final (draft, changes) = await _ask(
      op: 'meals',
      task: CoachTask.meals,
      effort: 'high',
      context: context,
      instruction: instruction,
      schema: mealWeekSchema,
    );
    final (json, review) = await _reviewed(
      op: 'meals',
      what: 'meal plan',
      draft: draft,
      schema: mealWeekSchema,
      context: context,
      instruction: instruction,
      task: CoachTask.meals,
    );
    if (review != null) json['review'] = review;
    final meals = await store.readMap('meals');
    meals
      ..['week'] = json
      ..['at'] = DateTime.now().toUtc().toIso8601String();
    await store.write('meals', meals);
    return {'meals': json, 'memory': [for (final c in changes) c.toJson()]};
  }

  Future<Map<String, Object?>> meals() async => store.readMap('meals');

  // ---------- chat ----------

  // ---------- consultation threads ----------

  static const _keepMessages = 24;
  static const _foldAt = 40;

  Future<List<Map<String, Object?>>> _threads() async {
    final doc = await store.readMap('threads');
    var list = [for (final t in (doc['threads'] as List?) ?? const []) if (t is Map<String, Object?>) t];
    if (list.isEmpty) {
      final old = (await store.readList('chat')).whereType<Map<String, Object?>>().toList();
      if (old.isNotEmpty) {
        list = [
          {
            'id': CoachStore.newId(),
            'title': 'گفتگوی اصلی',
            'created': old.first['at'] ?? DateTime.now().toUtc().toIso8601String(),
            'updated': old.last['at'] ?? DateTime.now().toUtc().toIso8601String(),
            'summary': '',
            'messages': old,
          },
        ];
        await _saveThreads(list);
      }
    }
    return list;
  }

  Future<void> _saveThreads(List<Map<String, Object?>> list) => store.write('threads', {'threads': list});

  /// Conversations without their messages, newest first.
  Future<List<Map<String, Object?>>> threads() async {
    final list = await _threads();
    list.sort((a, b) => '${b['updated']}'.compareTo('${a['updated']}'));
    return [
      for (final t in list)
        {
          'id': t['id'],
          'title': t['title'],
          'topic': t['topic'],
          'updated': t['updated'],
          'count': ((t['messages'] as List?) ?? const []).length + ((t['archived'] as List?) ?? const []).length,
          'last': ((t['messages'] as List?) ?? const []).whereType<Map>().lastOrNull?['text'],
        },
    ];
  }

  Future<Map<String, Object?>> newThread({String title = '', String topic = ''}) async {
    final list = await _threads();
    final now = DateTime.now().toUtc().toIso8601String();
    final t = <String, Object?>{
      'id': CoachStore.newId(),
      'title': title.trim().isEmpty ? 'گفتگوی جدید' : title.trim(),
      'created': now,
      'updated': now,
      'summary': '',
      if (topic.isNotEmpty) 'topic': topic,
      'messages': <Object?>[],
    };
    await _saveThreads([...list, t]);
    return t;
  }

  Future<Map<String, Object?>> thread(String id) async {
    final t = (await _threads()).where((x) => x['id'] == id).firstOrNull;
    if (t == null) throw CoachError('no_thread', 'این گفتگو پیدا نشد.', status: 404);
    return t;
  }

  Future<void> renameThread(String id, String title) async {
    final list = await _threads();
    for (final t in list) {
      if (t['id'] == id && title.trim().isNotEmpty) t['title'] = title.trim();
    }
    await _saveThreads(list);
  }

  Future<void> deleteThread(String id) async {
    await _saveThreads([for (final t in await _threads()) if (t['id'] != id) t]);
  }

  /// Old single-chat API: the newest conversation.
  Future<List<Object?>> chatLog({int limit = 100}) async {
    final list = await threads();
    if (list.isEmpty) return const [];
    final msgs = ((await thread('${list.first['id']}'))['messages'] as List?) ?? const [];
    return msgs.length > limit ? msgs.sublist(msgs.length - limit) : msgs;
  }

  /// Every conversation knows the whole memory, all the athlete's data and a summary of the other
  /// conversations, so no conversation starts from zero.
  Future<Map<String, Object?>> chat(String text,
      {String? threadId, List<String> photos = const [], bool consent = false}) async {
    if (text.trim().isEmpty) throw CoachError('empty', 'پیام خالی است.');
    if (photos.isNotEmpty && !consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    var list = await _threads();
    Map<String, Object?>? t = threadId == null ? null : list.where((x) => x['id'] == threadId).firstOrNull;
    if (t == null && threadId != null) throw CoachError('no_thread', 'این گفتگو پیدا نشد.', status: 404);
    if (t == null) {
      list.sort((a, b) => '${b['updated']}'.compareTo('${a['updated']}'));
      final id = (list.firstOrNull ?? await newThread())['id'];
      list = await _threads();
      t = list.firstWhere((x) => x['id'] == id);
    }
    final thread = t;
    final images = await _images(photos);
    final msgs = [for (final m in (thread['messages'] as List?) ?? const []) if (m is Map) m];
    final history = <LlmMessage>[];
    for (final m in msgs) {
      final role = m['role'] == 'coach' ? 'assistant' : 'user';
      if (history.isNotEmpty && history.last.role == role) continue;
      if (history.isEmpty && role == 'assistant') continue;
      history.add(LlmMessage(role, '${m['text']}'));
    }
    if (history.isNotEmpty && history.last.role == 'user') history.removeLast();
    String otherText(Map o) {
      final summary = '${o['summary'] ?? ''}';
      if (summary.isNotEmpty) return summary;
      final last = ((o['messages'] as List?) ?? const []).whereType<Map>().toList().reversed.take(4).toList().reversed;
      return last.map((m) => '${m['role'] == 'coach' ? 'coach' : 'athlete'}: ${m['text']}').join(' | ');
    }

    final others = [
      for (final o in list)
        if (o['id'] != thread['id'] && ((o['messages'] as List?) ?? const []).isNotEmpty)
          '- "${o['title']}" (${'${o['updated']}'.substring(0, 10)}): ${otherText(o)}',
    ].take(10).join('\n');
    final ctx = await _context();
    final checkin = await todayCheckin();
    final summary = '${thread['summary'] ?? ''}';
    final smoking = thread['topic'] == 'smoking';
    final habitDoc = smoking ? await store.readMap('habits') : const <String, Object?>{};
    final (json, changes) = await _ask(
      op: smoking ? 'smoking' : 'chat',
      task: photos.isEmpty ? CoachTask.chat : CoachTask.vision,
      effort: 'high',
      gymId: checkin?['gymId'] as String?,
      history: history,
      images: images,
      context: [
        ctx.render(),
        if (smoking)
          '## Quit-smoking status\nPlan and settings: ${jsonEncode(habitDoc['quit'])}\n'
              'Today: ${jsonEncode(quitToday(habitDoc, DateTime.now()))}\n'
              'Since the quit date: ${jsonEncode(quitStats(habitDoc, DateTime.now()))}',
        if (others.isNotEmpty) '## Other conversations with this athlete\n$others',
        if (summary.isNotEmpty) '## Earlier in this conversation (summary)\n$summary',
      ].join('\n\n'),
      instruction: '${smoking ? 'This is the dedicated quit-smoking consultation: act as an expert smoking-cessation coach '
              '(motivational interviewing, behaviour change, withdrawal, slips and relapse prevention), always based on their '
              'plan, counts, cravings and triggers above. ' : ''}'
          'This is a personal consultation titled "${thread['title']}". The athlete writes: "${text.trim()}"\n'
          'Answer as their personal coach in Persian, precise and professional, using everything you know about them '
          '(memory, logs, plans, check-ins, health, body analyses, other conversations). Refer to concrete numbers from '
          'their data when it helps. If they ask for a change of today\'s session, the week or the meals, say what you '
          'will change and add the matching action (update_today, new_week, new_meals).',
      schema: chatSchema,
    );
    final now = DateTime.now().toUtc().toIso8601String();
    msgs.add({'role': 'me', 'text': text.trim(), 'at': now, if (photos.isNotEmpty) 'photos': photos});
    msgs.add({
      'role': 'coach',
      'text': '${json['reply_fa'] ?? ''}',
      'at': now,
      if ('${json['red_flag'] ?? ''}'.isNotEmpty) 'redFlag': json['red_flag'],
      'memory': [for (final c in changes) c.toJson()],
    });
    thread['messages'] = msgs;
    thread['updated'] = now;
    if (msgs.length == 2 && (thread['title'] == 'گفتگوی جدید' || '${thread['title']}'.isEmpty)) {
      final words = text.trim().split(RegExp(r'\s+'));
      thread['title'] = words.take(6).join(' ') + (words.length > 6 ? '…' : '');
    }
    await _saveThreads(list);
    if (msgs.length > _foldAt) await _fold('${thread['id']}');
    return {...json, 'threadId': thread['id'], 'title': thread['title'], 'memory': [for (final c in changes) c.toJson()]};
  }

  /// Folds the older messages of a long conversation into its summary (and memory), keeping the newest ones.
  Future<void> _fold(String id) async {
    final t = (await _threads()).where((x) => x['id'] == id).firstOrNull;
    if (t == null) return;
    final msgs = [for (final m in (t['messages'] as List?) ?? const []) if (m is Map) m];
    if (msgs.length <= _keepMessages) return;
    final old = msgs.sublist(0, msgs.length - _keepMessages);
    try {
      final (json, _) = await _ask(
        op: 'fold',
        task: CoachTask.chat,
        effort: 'medium',
        instruction: 'Summarise the older part of the consultation "${t['title']}" so nothing important is lost: '
            'questions, answers, numbers, decisions, advice given, how the athlete felt. Merge it with the existing '
            'summary. Store lasting facts in memory.\nExisting summary: "${t['summary'] ?? ''}"\nOlder messages:\n'
            '${old.map((m) => '${m['role'] == 'coach' ? 'coach' : 'athlete'}: ${m['text']}').join('\n')}',
        schema: threadSummarySchema,
      );
      final fresh = await _threads();
      final ft = fresh.where((x) => x['id'] == id).firstOrNull;
      if (ft == null) return;
      final now = [for (final m in (ft['messages'] as List?) ?? const []) if (m is Map) m];
      final cut = now.length - _keepMessages;
      if (cut <= 0) return;
      ft['summary'] = '${json['summary_fa'] ?? ft['summary'] ?? ''}';
      ft['archived'] = [...((ft['archived'] as List?) ?? const []), ...now.sublist(0, cut)];
      ft['messages'] = now.sublist(cut);
      await _saveThreads(fresh);
    } catch (_) {}
  }

  // ---------- food photo, training block, leaderboard ----------

  /// Estimates the food on a plate from photos: items with grams and macros, in the app's food-import format.
  Future<Map<String, Object?>> mealPhoto(List<String> photos, {String note = '', bool consent = false}) async {
    if (!consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    if (photos.isEmpty) throw CoachError('no_photo', 'حداقل یک عکس لازم است.');
    final (json, changes) = await _ask(
      op: 'food',
      task: CoachTask.vision,
      effort: 'high',
      images: await _images(photos),
      instruction: 'Identify every food and drink in these photos of one meal (Iranian dishes are common: rice, '
          'khoresh, kabab, bread, mast, salad, doogh…). Estimate the eaten weight in grams of each item using the '
          'plate, cutlery and hands for scale, and its calories and macros for that weight. Split mixed dishes into '
          'their main parts when that is more accurate (rice and stew separately). Say how sure you are.'
          '${note.isEmpty ? '' : '\nThe athlete says: "$note"'}',
      schema: mealPhotoSchema,
    );
    return {...json, 'memory': [for (final c in changes) c.toJson()]};
  }

  /// A 4-12 week block with progression, deload and test week; the week plans then follow it.
  Future<Map<String, Object?>> newBlock({int weeks = 8, String note = ''}) async {
    weeks = weeks.clamp(4, 12);
    final ctx = await _context();
    final context = ctx.render();
    final instruction = 'Design a $weeks-week training block for this athlete starting ${ctx.today}: periodised '
        'progression toward their goals, weekly volume and intensity targets, the key lifts with targets per week '
        '(sets x reps @ RPE or %), cardio and corrective focus, a deload week where it fits (usually week '
        '${weeks >= 6 ? weeks - 1 : weeks}) and a final test week (strength tests such as e1RM or rep max, a cardio '
        'test, body measurements and photos).${note.isEmpty ? '' : '\nThe athlete says: "$note"'}';
    final (draft, changes) = await _ask(
      op: 'block',
      task: CoachTask.plan,
      effort: 'high',
      context: context,
      instruction: instruction,
      schema: blockSchema,
    );
    final (json, review) = await _reviewed(
      op: 'block',
      what: 'training block',
      draft: draft,
      schema: blockSchema,
      context: context,
      instruction: instruction,
      task: CoachTask.plan,
    );
    if (review != null) json['review'] = review;
    final plans = await store.readMap('plans');
    plans['block'] = {...json, 'start': _day(DateTime.now())};
    await store.write('plans', plans);
    return {'block': plans['block'], 'memory': [for (final c in changes) c.toJson()]};
  }

  /// Which week of the current block today is in (1-based), or null when there is none or it ended.
  static int? blockWeek(Map? block, DateTime now) {
    if (block == null) return null;
    final start = DateTime.tryParse('${block['start']}');
    if (start == null) return null;
    final w = now.difference(start).inDays ~/ 7 + 1;
    final total = ((block['weeks'] as List?) ?? const []).length;
    return w >= 1 && w <= total ? w : null;
  }

  Future<List<Map<String, Object?>>> stalls() async => (await _context()).stalls();

  /// Numbers for the friendly leaderboard.
  Future<Map<String, Object?>> stats() async {
    final text = state.current.text;
    Map<String, dynamic> map = {};
    if (text != null) {
      try {
        map = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {}
    }
    final now = DateTime.now();
    final day7 = now.subtract(const Duration(days: 7)), day30 = now.subtract(const Duration(days: 30));
    final sessions = [for (final s in (map['sessions'] as List?) ?? const []) if (s is Map) s];
    final sessions7 = sessions.where((s) => DateTime.tryParse('${s['d']}')?.isAfter(day7) ?? false).length;
    final best = <String, double>{}, bestNew = <String, double>{};
    for (final s in sessions) {
      final d = DateTime.tryParse('${s['d']}');
      if (d == null) continue;
      for (final e in (s['ex'] as List?) ?? const []) {
        if (e is! Map) continue;
        for (final set in (e['s'] as List?) ?? const []) {
          if (set is! Map || set['k'] == 1) continue;
          final r = (set['r'] as num?)?.toDouble() ?? 0, w = (set['w'] as num?)?.toDouble() ?? 0;
          if (r <= 0 || w <= 0 || r > 15) continue;
          final e1 = w * (1 + r / 30);
          final key = '${e['n']}';
          final target = d.isAfter(day30) ? bestNew : best;
          if (e1 > (target[key] ?? 0)) target[key] = e1;
        }
      }
    }
    final prs = bestNew.entries.where((e) => best.containsKey(e.key) && e.value > best[e.key]!).length;
    final weights = [
      for (final b in (map['bodyweight'] as List?) ?? const [])
        if (b is Map && b['kg'] is num && DateTime.tryParse('${b['d']}') != null)
          (DateTime.parse('${b['d']}'), (b['kg'] as num).toDouble()),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final recentW = weights.where((w) => w.$1.isAfter(day30)).toList();
    final checkins = (await store.readList('checkins'))
        .whereType<Map>()
        .where((c) => DateTime.tryParse('${c['date']}')?.isAfter(day7) ?? false)
        .length;
    final plans = await store.readMap('plans');
    final planned = (((plans['week'] as Map?)?['days'] as List?) ?? const [])
        .whereType<Map>()
        .where((d) => d['type'] != 'rest')
        .length;
    final body = [for (final r in ((await store.readMap('reports'))['body'] as List?) ?? const []) if (r is Map) r];
    return {
      'name': person,
      'sessions7': sessions7,
      'planned7': planned,
      'adherence': planned == 0 ? null : ((sessions7 / planned) * 100).clamp(0, 100).round(),
      'checkins7': checkins,
      'prs30': prs,
      'weightChange30': recentW.length < 2 ? null : double.parse((recentW.last.$2 - recentW.first.$2).toStringAsFixed(1)),
      'progressPct': body.lastOrNull?['progress_pct'],
      'bodyFat': body.lastOrNull?['body_fat_pct'],
    };
  }

  Future<List<Map<String, Object?>>> board() async {
    final s = await settings();
    final me = await stats();
    if (!s.sharePartner || partnerBoard == null) return [me];
    return [me, ...await partnerBoard!(person)];
  }

  // ---------- habits: smoking, caffeine, alcohol, cravings ----------

  Future<Map<String, Object?>> habits() async => store.readMap('habits');

  /// Adds to today's counters, e.g. `{"cig": 1}` or `{"caffeine": 1}`; negative values undo.
  Future<Map<String, Object?>> logHabit(Map<String, Object?> body) async {
    final h = await store.readMap('habits');
    final days = Map<String, Object?>.of((h['days'] as Map?)?.cast<String, Object?>() ?? {});
    final date = '${body['date'] ?? _day(DateTime.now())}'.substring(0, 10);
    final day = Map<String, Object?>.of((days[date] as Map?)?.cast<String, Object?>() ?? {});
    for (final k in const ['cig', 'caffeine', 'alcohol', 'sugar', 'fastfood']) {
      final v = body[k];
      if (v is num) {
        final next = (((day[k] as num?) ?? 0) + v).clamp(0, 200);
        day[k] = next;
        if (k == 'cig' && v > 0) {
          day['lastCig'] = DateTime.now().toUtc().toIso8601String();
          h['lastCig'] = day['lastCig'];
        }
      }
    }
    if (body['note'] is String && (body['note'] as String).trim().isNotEmpty) day['note'] = (body['note'] as String).trim();
    days[date] = day;
    final keys = days.keys.toList()..sort();
    for (final k in keys.take(keys.length > 400 ? keys.length - 400 : 0)) {
      days.remove(k);
    }
    h['days'] = days;
    await store.write('habits', h);
    return h;
  }

  static const quitMethods = {
    'cold': 'stop completely on the quit date (cold turkey), with preparation days before it',
    'taper': 'reduce the number of cigarettes every few days down to zero by the quit date',
    'schedule': 'scheduled smoking: only at set times, with the minimum interval between cigarettes growing step by step until zero',
    'situations': 'remove smoking situations one by one (after meals, with tea, in the car, with friends, morning...) until none is left',
    'nrt': 'quit with nicotine replacement (patch, gum or lozenge) under a doctor or pharmacist, then taper the nicotine',
    'reduce': 'only reduce to a lower daily number for now (harm reduction), with a path to quitting later',
  };

  /// Starts (or restarts) quitting: baseline, price and method; the coach writes the plan step by step.
  Future<Map<String, Object?>> startQuit(Map<String, Object?> body) async {
    final method = quitMethods.containsKey(body['method']) ? body['method'] as String : 'cold';
    final perDay = (body['perDay'] as num?)?.toDouble() ?? 0;
    final quit = <String, Object?>{
      'active': true,
      'started': _day(DateTime.now()),
      'quitDate': '${body['quitDate'] ?? _day(DateTime.now())}'.substring(0, 10),
      'method': method,
      'perDay': perDay,
      'target': (body['target'] as num?)?.toDouble(),
      'packPrice': (body['packPrice'] as num?)?.toDouble() ?? 0,
      'perPack': (body['perPack'] as num?)?.toInt() ?? 20,
      'years': (body['years'] as num?)?.toDouble(),
      'firstAfterWaking': '${body['firstAfterWaking'] ?? ''}',
      'tried': '${body['tried'] ?? ''}',
      'why': '${body['why'] ?? ''}',
      'triggers': '${body['triggers'] ?? ''}',
      'kind': '${body['kind'] ?? 'cigarette'}', // cigarette, hookah, vape...
    };
    final ctx = await _context();
    final (plan, changes) = await _ask(
      op: 'quit',
      task: CoachTask.plan,
      effort: 'high',
      context: ctx.render(workoutDays: 7, full: false),
      instruction: 'You are also this athlete\'s smoking-cessation coach. Details: ${jsonEncode(quit)}.\n'
          'Chosen method: ${quitMethods[method]}.\n'
          'Build a precise, evidence-based plan for this method, starting today (${_day(DateTime.now())}): steps with '
          'day ranges counted from today (day 1 = today), the maximum cigarettes per day and (for scheduled smoking) '
          'the minimum minutes between cigarettes for each step, and the rule of each step. Estimate their nicotine '
          'dependence from the details (cigarettes per day, first cigarette after waking). Give their personal '
          'triggers with a concrete replacement for each, tools for cravings (they peak and pass within 3-5 minutes), '
          'the withdrawal symptoms to expect and when, how training, cardio, sleep and diet help (and how to avoid '
          'weight gain without dropping the training goals), what to do after a slip so it does not become a relapse, '
          'and when to talk to a doctor or pharmacist (nicotine replacement or medication are their decision with a '
          'professional, never prescribe doses yourself). Remember the decision, method and triggers.',
      schema: quitPlanSchema,
    );
    quit['plan'] = plan;
    final h = await store.readMap('habits');
    h['quit'] = quit;
    await store.write('habits', h);
    return {'quit': quit, 'memory': [for (final c in changes) c.toJson()]};
  }

  /// Today's limit from the plan: the step for today, max cigarettes and minimum minutes between them.
  static Map<String, Object?> quitToday(Map<String, Object?> habits, DateTime now) {
    final q = (habits['quit'] as Map?)?.cast<String, Object?>();
    if (q == null || q['active'] != true) return {};
    final started = DateTime.tryParse('${q['started']}') ?? now;
    final day = DateTime(now.year, now.month, now.day).difference(DateTime(started.year, started.month, started.day)).inDays + 1;
    final steps = [for (final s in (((q['plan'] as Map?)?['steps'] as List?) ?? const [])) if (s is Map) s];
    final step = steps.where((s) => day >= ((s['from_day'] as num?) ?? 0) && day <= ((s['to_day'] as num?) ?? 0)).firstOrNull ??
        (steps.isEmpty ? null : steps.last);
    final today = (((habits['days'] as Map?) ?? const {})[_day(now)] as Map?) ?? const {};
    final last = DateTime.tryParse('${habits['lastCig'] ?? ''}')?.toLocal();
    final interval = (step?['interval_min'] as num?)?.toInt() ?? 0;
    return {
      'day': day,
      'step': step,
      'max': step?['max_per_day'],
      'interval': interval,
      'smoked': (today['cig'] as num?) ?? 0,
      'nextAllowed': interval > 0 && last != null ? last.add(Duration(minutes: interval)).toIso8601String() : null,
    };
  }

  Future<Map<String, Object?>> stopQuit() async {
    final h = await store.readMap('habits');
    final q = (h['quit'] as Map?)?.cast<String, Object?>();
    if (q != null) q['active'] = false;
    await store.write('habits', h);
    return h;
  }

  /// A craving right now: logs it and answers with what to do in the next minutes.
  Future<Map<String, Object?>> craving({int level = 5, String trigger = '', String note = '', bool smoked = false}) async {
    final h = await store.readMap('habits');
    final days = Map<String, Object?>.of((h['days'] as Map?)?.cast<String, Object?>() ?? {});
    final date = _day(DateTime.now());
    final day = Map<String, Object?>.of((days[date] as Map?)?.cast<String, Object?>() ?? {});
    final cravings = [...((day['cravings'] as List?) ?? const [])];
    cravings.add({'at': DateTime.now().toUtc().toIso8601String(), 'level': level.clamp(1, 10), 'trigger': trigger, 'smoked': smoked});
    day['cravings'] = cravings;
    days[date] = day;
    h['days'] = days;
    await store.write('habits', h);
    final quit = h['quit'];
    final (json, _) = await _ask(
      op: 'craving',
      task: CoachTask.chat,
      effort: 'low',
      remember: false,
      instruction: 'The athlete is quitting smoking and has a craving NOW: intensity $level/10'
          '${trigger.isEmpty ? '' : ', trigger: $trigger'}${note.isEmpty ? '' : ', says: "$note"'}. '
          'Quit details: ${jsonEncode(quit)}. Today so far: ${jsonEncode(day)}. '
          'Reply in Persian, short and warm: what to do in the next 5 minutes (concrete steps), one line on why it is '
          'worth it for them personally, and a breathing exercise duration in seconds.',
      schema: cravingSchema,
    );
    return json;
  }

  /// Smoke-free time, cigarettes not smoked and money saved since the quit date.
  static Map<String, Object?> quitStats(Map<String, Object?> habits, DateTime now) {
    final q = (habits['quit'] as Map?)?.cast<String, Object?>();
    if (q == null || q['active'] != true) return {};
    final quitDate = DateTime.tryParse('${q['quitDate']}') ?? now;
    final lastCig = DateTime.tryParse('${habits['lastCig'] ?? ''}')?.toLocal();
    final freeSince = lastCig != null && lastCig.isAfter(quitDate) ? lastCig : quitDate;
    final days = ((habits['days'] as Map?) ?? const {}).cast<String, Object?>();
    var smoked = 0.0;
    for (final e in days.entries) {
      final d = DateTime.tryParse(e.key);
      if (d == null || d.isBefore(DateTime(quitDate.year, quitDate.month, quitDate.day))) continue;
      smoked += (((e.value as Map?)?['cig'] as num?) ?? 0).toDouble();
    }
    final daysSinceQuit = now.isAfter(quitDate) ? now.difference(quitDate).inHours / 24 : 0.0;
    final perDay = (q['perDay'] as num?)?.toDouble() ?? 0;
    final avoided = (perDay * daysSinceQuit - smoked).clamp(0, double.infinity);
    final perPack = ((q['perPack'] as num?) ?? 20).toDouble();
    final price = (q['packPrice'] as num?)?.toDouble() ?? 0;
    return {
      'freeHours': now.isAfter(freeSince) ? now.difference(freeSince).inMinutes / 60 : 0,
      'daysSinceQuit': daysSinceQuit,
      'smokedSinceQuit': smoked,
      'avoided': avoided.round(),
      'saved': perPack > 0 ? (avoided / perPack * price).round() : 0,
    };
  }

  // ---------- food from words ----------

  /// Like [mealPhoto] but from a description: «ناهار یه بشقاب قرمه‌سبزی با برنج و ماست».
  Future<Map<String, Object?>> mealText(String text) async {
    if (text.trim().isEmpty) throw CoachError('empty', 'بنویسید چه خوردید.');
    final (json, changes) = await _ask(
      op: 'food',
      task: CoachTask.meals,
      effort: 'medium',
      instruction: 'The athlete describes what they ate or drank: "${text.trim()}". List every item with a realistic '
          'Iranian portion in grams (or ml) when no amount is given (a plate of polo is about 250-300 g cooked rice, a '
          'ladle of khoresh about 200 g, a glass of doogh 250 ml…), and calories and macros for that amount. Include '
          'drinks, snacks, sauces and sugar in tea. Say how sure you are.',
      schema: mealPhotoSchema,
    );
    return {...json, 'memory': [for (final c in changes) c.toJson()]};
  }

  // ---------- first-run questionnaire ----------

  /// True once the athlete finished the questionnaire.
  Future<bool> onboarded() async => (await settings()).raw['onboarded'] == true;

  /// Saves the questionnaire: answers go to the memory profile; places, health and habits to their documents.
  Future<Map<String, Object?>> intake(Map<String, Object?> body) async {
    final answers = (body['answers'] as Map?)?.cast<String, Object?>() ?? {};
    final m = await CoachMemory.load(store);
    answers.forEach((k, v) {
      if (v == null || '$v'.trim().isEmpty) return;
      m.profile[k] = v is List ? v.join('، ') : v;
    });
    await m.save(store);
    if (body['gyms'] is List) {
      final existing = await Gym.load(store);
      final add = [for (final g in body['gyms'] as List) ?Gym.fromJson(g)];
      await Gym.save(store, [...existing.where((e) => !add.any((a) => a.name == e.name)), ...add]);
    }
    if (body['health'] is Map) await updateHealth((body['health'] as Map).cast<String, Object?>());
    final s = await settings();
    final raw = Map<String, Object?>.of(s.raw)..['onboarded'] = true;
    if (body['sharePartner'] is bool) raw['sharePartner'] = body['sharePartner'];
    await store.write('settings', raw);
    return {'onboarded': true, 'memory': m.toJson()};
  }

  // ---------- fitness tests ----------

  static const fitnessTests = [
    ('e1rm_squat', 'اسکات (۱RM تخمینی)', 'kg'),
    ('e1rm_bench', 'پرس سینه (۱RM تخمینی)', 'kg'),
    ('e1rm_deadlift', 'ددلیفت (۱RM تخمینی)', 'kg'),
    ('pullups', 'بارفیکس حداکثر', 'تکرار'),
    ('pushups', 'شنا حداکثر', 'تکرار'),
    ('plank', 'پلانک', 'ثانیه'),
    ('cooper', 'تست کوپر ۱۲ دقیقه', 'متر'),
    ('rhr', 'ضربان استراحت', 'bpm'),
    ('hr_recovery', 'افت ضربان ۱ دقیقه بعد از فعالیت', 'bpm'),
    ('sit_reach', 'انعطاف (نشستن و رساندن)', 'cm'),
    ('waist', 'دور کمر', 'cm'),
  ];

  Future<List<Object?>> tests() async => ((await store.readMap('reports'))['tests'] as List?) ?? const [];

  Future<List<Object?>> addTest(Map<String, Object?> body) async {
    final items = [
      for (final i in (body['items'] as List?) ?? const [])
        if (i is Map && i['value'] is num && '${i['name'] ?? ''}'.isNotEmpty)
          {'key': i['key'], 'name': i['name'], 'value': i['value'], 'unit': i['unit'] ?? ''},
    ];
    if (items.isEmpty) throw CoachError('empty', 'حداقل یک نتیجه وارد کنید.');
    final reports = await store.readMap('reports');
    final list = [...((reports['tests'] as List?) ?? const []), {'date': _day(DateTime.now()), 'items': items}];
    reports['tests'] = list;
    await store.write('reports', reports);
    return list;
  }

  // ---------- readiness and calories ----------

  Future<Map<String, Object?>> readiness({String? date}) async => (await _context(date: date)).readiness();

  /// Compares the weight trend of the last 3 weeks with the wanted weekly change and corrects the daily
  /// calories of the current week (half of the gap, at most 300 kcal, carbs first, then fat).
  Future<Map<String, Object?>?> checkCalories() async {
    final ctx = await _context();
    final rate = ctx.weightRate();
    final plans = await store.readMap('plans');
    final nutrition = (plans['week'] as Map?)?['nutrition'] as Map?;
    if (rate == null || nutrition == null || nutrition['kcal'] is! num) return null;
    final m = await CoachMemory.load(store);
    var raw = '${m.profile['تغییر وزن هفتگی (کیلو)'] ?? m.profile['weeklyChange'] ?? ''}';
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    raw = raw.split('').map((c) => fa.contains(c) ? '${fa.indexOf(c)}' : c == '٫' ? '.' : c).join();
    final wanted = double.tryParse(raw.replaceAll(RegExp(r'[^0-9.\-+]'), ''));
    if (wanted == null) return null;
    final gap = rate - wanted;
    if (gap.abs() < 0.15) return null;
    final last = DateTime.tryParse('${(plans['calorieAdjust'] as Map?)?['at'] ?? ''}');
    if (last != null && DateTime.now().difference(last).inDays < 10) return null;
    final delta = (-gap * 7700 / 7 * 0.5).clamp(-300, 300).round();
    final kcal = (nutrition['kcal'] as num).round();
    final carbs = ((nutrition['carbs_g'] as num?) ?? 0).round();
    final fat = ((nutrition['fat_g'] as num?) ?? 0).round();
    final carbStep = (delta * 0.7 / 4).round(), fatStep = (delta * 0.3 / 9).round();
    final adjust = {
      'at': DateTime.now().toUtc().toIso8601String(),
      'rate': rate,
      'wanted': wanted,
      'from': kcal,
      'to': kcal + delta,
      'carbs': max(0, carbs + carbStep),
      'fat': max(20, fat + fatStep),
      'reason_fa': 'روند وزن ${rate > 0 ? '+' : ''}$rate کیلو در هفته است ولی هدف ${wanted > 0 ? '+' : ''}$wanted است؛ '
          'کالری روزانه ${delta > 0 ? '$delta کالری بیشتر' : '${-delta} کالری کمتر'} شد.',
    };
    nutrition
      ..['kcal'] = adjust['to']
      ..['carbs_g'] = adjust['carbs']
      ..['fat_g'] = adjust['fat'];
    plans['calorieAdjust'] = adjust;
    await store.write('plans', plans);
    return adjust;
  }

  // ---------- printable pages (save as PDF from the browser) ----------

  Future<Map<String, Object?>> monthlyReport() async {
    final ctx = await _context();
    final (json, changes) = await _ask(
      op: 'month',
      task: CoachTask.plan,
      effort: 'high',
      context: ctx.render(workoutDays: 30),
      instruction: 'Write the monthly report of the last 30 days for this athlete: training (sessions, volume, '
          'strength changes from the e1RM table), cardio, corrective work, body weight and measurements, body '
          'analyses, nutrition adherence from the food log, water, sleep, stress, habits and smoking, tests, wins, '
          'problems and the plan for next month. In `week_memory` write 2-3 sentences worth remembering long term.',
      schema: reportSchema,
    );
    final reports = await store.readMap('reports');
    final list = [...((reports['monthly'] as List?) ?? const []), {'at': DateTime.now().toUtc().toIso8601String(), ...json}];
    reports['monthly'] = list.length > 24 ? list.sublist(list.length - 24) : list;
    await store.write('reports', reports);
    return {...json, 'memory': [for (final c in changes) c.toJson()]};
  }

  static String _esc(Object? v) =>
      '${v ?? ''}'.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

  static String _page(String title, String body) => '''<!DOCTYPE html>
<html lang="fa" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>${_esc(title)}</title>
<style>
body{font-family:Vazirmatn,Tahoma,sans-serif;max-width:900px;margin:24px auto;padding:0 16px;color:#111;line-height:1.8}
h1{font-size:22px;margin:0 0 4px}h2{font-size:17px;border-bottom:2px solid #e85d2a;padding-bottom:4px;margin-top:28px}
table{border-collapse:collapse;width:100%;margin:8px 0}td,th{border:1px solid #ddd;padding:6px 8px;font-size:13px;text-align:right}
th{background:#f6f1ec}.muted{color:#666;font-size:12px}.flag{color:#c0392b;font-weight:bold}
.photos{display:flex;gap:8px;flex-wrap:wrap}.photos figure{margin:0;width:200px}.photos img{width:200px;border-radius:8px}
.print{position:fixed;left:16px;top:16px;padding:8px 14px;background:#e85d2a;color:#fff;border:0;border-radius:20px;font-size:14px}
@media print{.print{display:none}body{margin:0}}
</style></head><body><button class="print" onclick="print()">ذخیره‌ی PDF / چاپ</button>$body</body></html>''';

  /// A printable monthly report: coach summary, photos first and last, weights, strength, tests, habits.
  Future<String> monthlyHtml() async {
    final reports = await store.readMap('reports');
    final month = [for (final r in (reports['monthly'] as List?) ?? const []) if (r is Map) r].lastOrNull;
    final ctx = await _context();
    final body = [for (final r in (reports['body'] as List?) ?? const []) if (r is Map) r];
    String photos(Map? r, String label) {
      if (r == null) return '';
      final p = ((r['photos'] as Map?) ?? const {}).cast<String, Object?>();
      return p.entries
          .take(3)
          .map((e) => '<figure><img src="../../media/${Uri.encodeComponent('${e.value}')}"><figcaption class="muted">$label · ${_esc('${r['at']}'.substring(0, 10))}</figcaption></figure>')
          .join();
    }

    final strength = ctx.strength(limit: 12);
    final out = StringBuffer('<h1>گزارش ماهانه · ${_esc(person)}</h1><div class="muted">${_day(DateTime.now())}</div>');
    if (month != null) {
      out.write('<h2>${_esc(month['title_fa'])}</h2><p>${_esc(month['summary_fa'])}</p>');
      out.write('<p>${_esc(month['body_fa'])}</p>');
      final wins = (month['wins_fa'] as List?) ?? const [], issues = (month['issues_fa'] as List?) ?? const [];
      if (wins.isNotEmpty) out.write('<h2>نقاط قوت</h2><ul>${wins.map((w) => '<li>${_esc(w)}</li>').join()}</ul>');
      if (issues.isNotEmpty) out.write('<h2>نیاز به توجه</h2><ul>${issues.map((w) => '<li>${_esc(w)}</li>').join()}</ul>');
      final next = (month['next_focus_fa'] as List?) ?? const [];
      if (next.isNotEmpty) out.write('<h2>ماه بعد</h2><ul>${next.map((w) => '<li>${_esc(w)}</li>').join()}</ul>');
    } else {
      out.write('<p class="muted">هنوز گزارش ماهانه‌ی مربی ساخته نشده؛ از اپ «گزارش ماهانه» را بزنید.</p>');
    }
    if (body.isNotEmpty) {
      out.write('<h2>عکس‌های بدن</h2><div class="photos">${photos(body.first, 'اول')}${body.length > 1 ? photos(body.last, 'آخر') : ''}</div>');
      out.write('<table><tr><th>تاریخ</th><th>چربی بدن</th><th>پیشرفت تا هدف</th></tr>'
          '${body.reversed.take(8).map((r) => '<tr><td>${_esc('${r['at']}'.substring(0, 10))}</td><td>${_esc(r['body_fat_pct'])}٪</td><td>${_esc(r['progress_pct'])}٪</td></tr>').join()}</table>');
    }
    if (strength.isNotEmpty) {
      out.write('<h2>قدرت (۱RM تخمینی)</h2><table><tr><th>حرکت</th><th>۱RM</th><th>آخرین ست سنگین</th></tr>'
          '${strength.map((s) => '<tr><td>${_esc(s['name'])}</td><td>${_esc(s['e1rm'])} kg</td><td>${_esc(s['lastTop'])}</td></tr>').join()}</table>');
    }
    final rate = ctx.weightRate(days: 30);
    if (rate != null) out.write('<p>روند وزن: ${rate > 0 ? '+' : ''}$rate کیلو در هفته</p>');
    final t = [for (final x in (reports['tests'] as List?) ?? const []) if (x is Map) x];
    if (t.isNotEmpty) {
      out.write('<h2>تست‌ها</h2><table><tr><th>تاریخ</th><th>نتایج</th></tr>'
          '${t.reversed.take(6).map((x) => '<tr><td>${_esc(x['date'])}</td><td>${((x['items'] as List?) ?? const []).whereType<Map>().map((i) => _esc('${i['name']}: ${i['value']} ${i['unit']}')).join(' · ')}</td></tr>').join()}</table>');
    }
    return _page('گزارش ماهانه', out.toString());
  }

  /// A printable summary for a doctor or physiotherapist.
  Future<String> medicalHtml() async {
    final health = await store.readMap('health');
    final memory = await CoachMemory.load(store);
    final ctx = await _context();
    final out = StringBuffer('<h1>پرونده‌ی سلامت · ${_esc(person)}</h1><div class="muted">${_day(DateTime.now())} · '
        'این خلاصه توسط اپ تمرینی تهیه شده و جایگزین معاینه‌ی پزشکی نیست.</div>');
    final p = memory.profile;
    if (p.isNotEmpty) {
      out.write('<h2>مشخصات و اهداف</h2><table>${p.entries.map((e) => '<tr><th>${_esc(e.key)}</th><td>${_esc(e.value)}</td></tr>').join()}</table>');
    }
    for (final k in const [('history', 'سابقه‌ی آسیب و بیماری'), ('medication', 'داروها'), ('allergies', 'حساسیت‌ها')]) {
      if ('${health[k.$1] ?? ''}'.isNotEmpty) out.write('<h2>${k.$2}</h2><p>${_esc(health[k.$1])}</p>');
    }
    final injuries = memory.facts.where((f) => const {'injury', 'health', 'posture'}.contains(f.cat)).toList();
    if (injuries.isNotEmpty) {
      out.write('<h2>یادداشت‌های مربی (آسیب، سلامت، پوسچر)</h2><ul>'
          '${injuries.map((f) => '<li>${_esc(f.text)} <span class="muted">(${f.at.toIso8601String().substring(0, 10)})</span></li>').join()}</ul>');
    }
    final measures = ((ctx.state['measures'] as List?) ?? const []).whereType<Map>().where((m) => const {'bp', 'rhr', 'hr'}.contains(m['k'])).toList();
    if (measures.isNotEmpty) {
      out.write('<h2>فشار خون و ضربان</h2><table><tr><th>تاریخ</th><th>مقدار</th></tr>'
          '${measures.reversed.take(20).map((m) => '<tr><td>${_esc('${m['d']}'.substring(0, 10))}</td><td>${_esc(m['v'])}${m['lo'] == null ? '' : '/${_esc(m['lo'])}'}${m['p'] == null ? '' : ' · ضربان ${_esc(m['p'])}'}</td></tr>').join()}</table>');
    }
    final blood = [for (final b in (health['blood'] as List?) ?? const []) if (b is Map) b];
    for (final b in blood.reversed) {
      out.write('<h2>آزمایش خون ${_esc(b['date'])}</h2><table><tr><th>شاخص</th><th>مقدار</th><th>محدوده</th></tr>'
          '${((b['values'] as List?) ?? const []).whereType<Map>().map((v) => '<tr><td>${_esc(v['name'])}</td><td class="${v['flag'] == 'high' || v['flag'] == 'low' ? 'flag' : ''}">${_esc(v['value'])} ${_esc(v['unit'])}</td><td>${_esc(v['range'])}</td></tr>').join()}</table>');
    }
    final h = await store.readMap('habits');
    final q = h['quit'];
    if (q is Map) {
      out.write('<h2>سیگار</h2><p>روش ترک: ${_esc(q['method'])} · تاریخ ترک ${_esc(q['quitDate'])} · مصرف قبلی ${_esc(q['perDay'])} در روز</p>');
    }
    return _page('پرونده‌ی سلامت', out.toString());
  }

  // ---------- posture, blood tests, reports ----------

  Future<List<LlmImage>> _images(List<String> names) async {
    final out = <LlmImage>[];
    for (final name in names) {
      final bytes = await media.read(name);
      if (bytes == null) throw CoachError('missing_photo', 'عکس $name پیدا نشد.', status: 404);
      final type = MediaFiles.typeOf(name);
      if (!const {'image/jpeg', 'image/png', 'image/webp', 'image/gif'}.contains(type)) {
        throw CoachError('photo_type', 'فقط عکس jpg، png یا webp قابل تحلیل است.');
      }
      out.add(LlmImage(type, base64Encode(bytes)));
    }
    return out;
  }

  static const poseLabels = {
    'front': 'front relaxed',
    'side': 'side (left or right) relaxed',
    'back': 'back relaxed',
    'front_flex': 'front double biceps',
    'back_flex': 'back double biceps',
    'side_chest': 'side chest',
    'abs': 'abs and thigh',
  };

  /// Body analysis from photos at several angles: body fat estimate, muscle balance, symmetry, posture,
  /// progress against the first and the last analysis, training focus and corrective work.
  Future<Map<String, Object?>> bodyAnalysis(Map<String, String> photos, {String note = '', bool consent = false}) async {
    if (!consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    final current = {
      for (final e in photos.entries)
        if (MediaFiles.validName(e.value)) e.key: e.value,
    };
    if (current.isEmpty) throw CoachError('no_photo', 'حداقل یک عکس لازم است.');
    final reports = await store.readMap('reports');
    final past = [for (final r in (reports['body'] as List?) ?? const []) if (r is Map && r['photos'] is Map) r];
    final first = past.firstOrNull;
    final last = past.length > 1 ? past.last : null;
    final order = <String>[];
    final names = <String>[];
    void add(Map? report, String when, {int max = 3}) {
      if (report == null) return;
      final shots = (report['photos'] as Map).cast<String, Object?>();
      for (final pose in const ['front', 'side', 'back'].where(shots.containsKey).take(max)) {
        names.add('${shots[pose]}');
        order.add('${poseLabels[pose]} — $when (${'${report['at']}'.substring(0, 10)})');
      }
    }

    for (final e in current.entries) {
      names.add(e.value);
      order.add('${poseLabels[e.key] ?? 'extra angle'} — TODAY');
    }
    add(first, 'FIRST analysis');
    add(last, 'PREVIOUS analysis');
    final ctx = await _context();
    final summary = [
      if (first != null) 'First analysis: ${jsonEncode(_brief(first))}',
      if (last != null) 'Previous analysis: ${jsonEncode(_brief(last))}',
    ].join('\n');
    final (json, changes) = await _ask(
      op: 'body',
      task: CoachTask.vision,
      effort: 'high',
      images: await _images(names),
      context: ctx.render(workoutDays: 7, full: false),
      instruction: '''
Analyse the athlete's body from these photos, in this order:
${[for (var i = 0; i < order.length; i++) '${i + 1}. ${order[i]}'].join('\n')}

Like an experienced physique and corrective-exercise coach, using only what is visible (lighting, pump and pose
change how a body looks: say so when it limits you):
- estimate body fat as a range and the most likely value;
- rate every visible muscle group (weak / balanced / strong for this physique) and left-right symmetry;
- note postural patterns (forward head, rounded shoulders, kyphosis, pelvic tilt, lordosis, scapular winging,
  uneven shoulders or hips, knee valgus) with how sure you are;
- compare with the first and previous photos when given: what changed, in which muscle groups, and estimate
  progress toward the athlete's goal (0-100%) and since the previous analysis;
- give the training focus for the next weeks (which muscles get extra volume and how), and a corrective routine
  (mobility, activation, strengthening) with exact sets, reps or seconds.
Remember the findings that matter. This is not a medical diagnosis: say so briefly.
$summary
${note.isEmpty ? '' : 'The athlete says: "$note"'}''',
      schema: bodySchema,
    );
    final list = [...past, {'at': DateTime.now().toUtc().toIso8601String(), 'photos': current, ...json}];
    reports['body'] = list.length > 60 ? list.sublist(list.length - 60) : list;
    await store.write('reports', reports);
    return {...json, 'memory': [for (final c in changes) c.toJson()]};
  }

  static Map<String, Object?> _brief(Map r) => {
        'date': '${r['at']}'.substring(0, 10),
        'body_fat_pct': r['body_fat_pct'],
        'progress_pct': r['progress_pct'],
        'weak': [for (final m in (r['muscles'] as List?) ?? const []) if (m is Map && m['level'] == 'weak') m['group_fa']],
      };

  Future<Map<String, Object?>> bloodTest({String text = '', List<String> photos = const [], bool consent = false}) async {
    if (photos.isNotEmpty && !consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    if (text.trim().isEmpty && photos.isEmpty) throw CoachError('empty', 'مقادیر یا عکس برگه‌ی آزمایش را بفرستید.');
    final (json, changes) = await _ask(
      op: 'blood',
      task: photos.isEmpty ? CoachTask.chat : CoachTask.vision,
      effort: 'medium',
      images: await _images(photos),
      instruction: '''
Read this blood test${photos.isEmpty ? '' : ' (photo of the lab sheet)'} and list every value with its unit, the
lab's reference range and a flag. Remember the values that matter for training and diet (iron, ferritin,
vitamin D, B12, lipids, glucose, HbA1c, liver and kidney markers, thyroid, testosterone, CBC). You do not
diagnose: point anything abnormal to a doctor.
${text.trim().isEmpty ? '' : 'Values typed by the athlete:\n${text.trim()}'}''',
      schema: bloodTestSchema,
    );
    final health = await store.readMap('health');
    health['blood'] = [...((health['blood'] as List?) ?? const []), {'at': DateTime.now().toUtc().toIso8601String(), ...json}];
    await store.write('health', health);
    return {...json, 'memory': [for (final c in changes) c.toJson()]};
  }

  Future<Map<String, Object?>> health() async => store.readMap('health');

  Future<Map<String, Object?>> updateHealth(Map<String, Object?> body) async {
    final health = await store.readMap('health');
    for (final k in const ['history', 'medication', 'allergies', 'notes']) {
      if (body[k] is String) health[k] = (body[k] as String).trim();
    }
    await store.write('health', health);
    return health;
  }

  Future<Map<String, Object?>> weeklyReport() async {
    final ctx = await _context();
    final meals = await store.readMap('meals');
    final (json, changes) = await _ask(
      op: 'report',
      task: CoachTask.plan,
      effort: 'high',
      context: ctx.render(workoutDays: 14),
      instruction: '''
Write the weekly report of the last 7 days: what was done against the plan, strength progress, cardio,
corrective work, body weight and measurement trend, sleep/energy/stress from the check-ins, pain, and
adherence (0-100). End with the focus for next week. In `week_memory` write 2-3 sentences that you want to
remember about this week for the long term.
${meals['week'] == null ? '' : 'There is a meal plan for this week.'}''',
      schema: reportSchema,
    );
    final memory = await CoachMemory.load(store);
    final monday = DateTime.now().subtract(Duration(days: DateTime.now().weekday - 1));
    final week = _day(monday);
    if ('${json['week_memory'] ?? ''}'.isNotEmpty) {
      memory.putWeek(week, '${json['week_memory']}');
      await memory.save(store);
    }
    final reports = await store.readMap('reports');
    final list = [...((reports['weekly'] as List?) ?? const []), {'at': DateTime.now().toUtc().toIso8601String(), 'week': week, ...json}];
    reports['weekly'] = list.length > 52 ? list.sublist(list.length - 52) : list;
    await store.write('reports', reports);
    return {...json, 'memory': [for (final c in changes) c.toJson()]};
  }

  Future<Map<String, Object?>> reports() async => store.readMap('reports');

  /// Quick AI advice for the next set (the app has an instant rule-based tip; this asks the coach).
  Future<Map<String, Object?>> setTip(Map<String, Object?> body) async {
    final (json, _) = await _ask(
      op: 'set',
      task: CoachTask.chat,
      effort: 'low',
      instruction: '''
The athlete is mid-session. Exercise: ${body['exercise']}. Sets done so far today (reps x kg @ RPE):
${jsonEncode(body['sets'])}. Planned: ${jsonEncode(body['planned'])}. ${body['note'] == null ? '' : 'They say: "${body['note']}"'}
Give the load and reps for the next set and one short sentence.''',
      schema: setTipSchema,
    );
    return json;
  }

  // ---------- memory and gyms ----------

  Future<Map<String, Object?>> memory() async => (await CoachMemory.load(store)).toJson();

  /// Edits from the memory screen: `{add:[{cat,text}], update:[{id,text}], remove:[id], pin:[id], unpin:[id], profile:{...}}`.
  Future<Map<String, Object?>> editMemory(Map<String, Object?> body) async {
    final m = await CoachMemory.load(store);
    m.apply(body, src: 'user');
    for (final id in (body['pin'] as List?) ?? const []) {
      m.facts.where((f) => f.id == id).firstOrNull?.pinned = true;
    }
    for (final id in (body['unpin'] as List?) ?? const []) {
      m.facts.where((f) => f.id == id).firstOrNull?.pinned = false;
    }
    for (final id in (body['forceRemove'] as List?) ?? const []) {
      m.facts.removeWhere((f) => f.id == id);
    }
    if (body['profile'] is Map) {
      (body['profile'] as Map).forEach((k, v) {
        if (v == null || '$v'.trim().isEmpty) {
          m.profile.remove('$k');
        } else {
          m.profile['$k'] = v;
        }
      });
    }
    await m.save(store);
    return m.toJson();
  }

  Future<List<Object?>> gyms() async => [for (final g in await Gym.load(store)) g.toJson()];

  Future<List<Object?>> putGyms(List<Object?> body) async {
    final gyms = [for (final g in body) ?Gym.fromJson(g)];
    await Gym.save(store, gyms);
    return [for (final g in gyms) g.toJson()];
  }

  /// A short note other people's coaches may read when both opted in.
  Future<String> shareNote() async {
    final s = await settings();
    if (!s.sharePartner) return '';
    final plans = await store.readMap('plans');
    final week = plans['week'];
    final days = week is Map ? CoachContextCompact.plan(week) : 'no plan yet';
    return '$person — this week: $days';
  }

  // ---------- notifications ----------

  static const defaultReminders = <String, Object?>{
    'on': true,
    'tz': 210, // minutes from UTC (Iran)
    'checkin': '08:00',
    'am': '07:00',
    'pm': '17:30',
    'meals': true,
    'waterEvery': 2, // hours, 0 = off
    'waterFrom': '09:00',
    'waterTo': '22:00',
    'supplements': '',
    'missed': '21:00',
    'bedtime': '23:30',
    'reportDay': 5, // Friday
    'reportAt': '21:00',
    'bloodMonths': 3, // 0 = off
  };

  Future<Map<String, Object?>> reminders() async {
    final p = await store.readMap('push');
    return {...defaultReminders, ...((p['reminders'] as Map?)?.cast<String, Object?>() ?? {})};
  }

  Future<Map<String, Object?>> pushStatus() async {
    final p = await store.readMap('push');
    return {
      'key': push?.publicKeyBase64,
      'devices': ((p['subs'] as List?) ?? const []).length,
      'reminders': await reminders(),
    };
  }

  Future<Map<String, Object?>> saveReminders(Map<String, Object?> body) async {
    final p = await store.readMap('push');
    final r = {...await reminders()};
    for (final k in defaultReminders.keys) {
      final v = body[k];
      if (v == null) continue;
      final d = defaultReminders[k];
      if ((d is String && v is String && (v.isEmpty || RegExp(r'^\d{1,2}:\d{2}$').hasMatch(v) || k == 'supplements')) ||
          (d is bool && v is bool) ||
          (d is int && v is num)) {
        r[k] = d is int ? (v as num).toInt() : v;
      }
    }
    p['reminders'] = r;
    await store.write('push', p);
    return pushStatus();
  }

  Future<Map<String, Object?>> subscribe(Map<String, Object?> sub) async {
    final endpoint = '${sub['endpoint'] ?? ''}';
    final keys = sub['keys'];
    if (!endpoint.startsWith('https://') || keys is! Map || keys['p256dh'] == null || keys['auth'] == null) {
      throw CoachError('bad_subscription', 'اشتراک نوتیف نامعتبر است.');
    }
    final p = await store.readMap('push');
    final subs = [for (final x in (p['subs'] as List?) ?? const []) if (x is Map && x['endpoint'] != endpoint) x];
    subs.add({'endpoint': endpoint, 'keys': {'p256dh': keys['p256dh'], 'auth': keys['auth']}, 'at': DateTime.now().toUtc().toIso8601String()});
    p['subs'] = subs;
    await store.write('push', p);
    return pushStatus();
  }

  Future<Map<String, Object?>> unsubscribe(String endpoint) async {
    final p = await store.readMap('push');
    p['subs'] = [for (final x in (p['subs'] as List?) ?? const []) if (x is Map && x['endpoint'] != endpoint) x];
    await store.write('push', p);
    return pushStatus();
  }

  /// Sends to every device of this person; drops subscriptions the push service says are gone.
  Future<int> notify(String title, String body, {String tag = 'coach', String url = ''}) async {
    final wp = push;
    if (wp == null) return 0;
    final p = await store.readMap('push');
    final subs = [for (final x in (p['subs'] as List?) ?? const []) if (x is Map) x];
    if (subs.isEmpty) return 0;
    var sent = 0;
    final gone = <Object?>{};
    for (final sub in subs) {
      var code = 0;
      try {
        code = await wp
            .send(sub, {'title': title, 'body': body, 'tag': tag, 'url': url})
            .timeout(const Duration(seconds: 30), onTimeout: () => 0);
      } catch (_) {} // one broken subscription must not stop the others
      if (code == 404 || code == 410) gone.add(sub['endpoint']);
      if (code >= 200 && code < 300) sent++;
    }
    if (gone.isNotEmpty) {
      // Read again: a device may have been added while sending.
      final now = await store.readMap('push');
      now['subs'] = [for (final x in (now['subs'] as List?) ?? const []) if (x is Map && !gone.contains(x['endpoint'])) x];
      await store.write('push', now);
    }
    return sent;
  }

  static int? _minutes(Object? hm) {
    final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(latinDigits('${hm ?? ''}'));
    if (m == null) return null;
    final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
    return h < 24 && mi < 60 ? h * 60 + mi : null;
  }

  /// Called every minute by the server. Sends what is due now in the person's local time.
  Future<void> tick(DateTime nowUtc) async {
    final r = await reminders();
    if (r['on'] != true || push == null) return;
    final p = await store.readMap('push');
    if (((p['subs'] as List?) ?? const []).isEmpty) return;
    final local = nowUtc.add(Duration(minutes: (r['tz'] as num?)?.toInt() ?? 210));
    final date = _day(local);
    final minute = local.hour * 60 + local.minute;
    final app = _appState();
    // The app's own day: shortly after midnight it can still be the day before.
    final now = local.hour < dayCutoffOf(app) ? local.subtract(const Duration(days: 1)) : local;
    final day = _day(now);
    final sentMap = (p['sent'] as Map?)?.cast<String, Object?>() ?? {};
    final sent = {...((sentMap[date] as List?) ?? const []).map((e) => '$e')};
    final due = <(String, String, String, String)>[]; // key, title, body, page to open

    bool at(Object? hm, [int grace = 10]) {
      final t = _minutes(hm);
      return t != null && minute >= t && minute < t + grace;
    }

    final checkins = await store.readList('checkins');
    final checkedIn = checkins.whereType<Map>().any((c) => c['date'] == day);
    if (!checkedIn && at(r['checkin'])) {
      due.add(('checkin', 'چک‌این امروز', 'وزن صبح، خواب و حالت رو ثبت کن تا برنامه‌ی امروز رو برات تنظیم کنم.', 'today'));
    }

    final plans = await store.readMap('plans');
    final days = [
      for (final d in ((plans['week'] as Map?)?['days'] as List?) ?? const [])
        if (d is Map && d['weekday'] == now.weekday && d['type'] != 'rest') d,
    ];
    final double = days.any((d) => d['slot'] == 'am' || d['slot'] == 'pm');
    for (final slot in const ['am', 'pm']) {
      final session = days.where((d) => (d['slot'] ?? 'single') == slot).firstOrNull ??
          (!double && slot == 'pm' ? days.firstOrNull : null);
      if (session == null || !at(r[slot])) continue;
      final mins = (session['duration_min'] as num?)?.toInt();
      due.add((
        'train_$slot',
        double ? (slot == 'am' ? 'تمرین صبح' : 'تمرین عصر') : 'وقت تمرین',
        '${session['title'] ?? 'تمرین امروز'}${mins == null || mins == 0 ? '' : ' · حدود $mins دقیقه'}',
        'today',
      ));
    }

    if (r['meals'] == true) {
      final week = (await store.readMap('meals'))['week'];
      final menu = week is Map
          ? ((week['days'] as List?) ?? const []).whereType<Map>().where((d) => d['weekday'] == now.weekday).firstOrNull
          : null;
      late final logged = mealsLoggedOn(app, day);
      for (final m in (menu?['meals'] as List?) ?? const []) {
        if (m is! Map) continue;
        final t = _minutes(m['time']);
        if (t == null || minute < t || minute >= t + 10) continue;
        // The app's own name for the snack slot is 'snacks'; the other names are the same.
        if (logged.contains(m['slot'] == 'snack' ? 'snacks' : m['slot'])) continue;
        final items = ((m['items'] as List?) ?? const []).whereType<Map>().map((i) => '${i['name_fa']} ${i['grams']}g').take(4).join('، ');
        due.add(('meal_${m['slot']}_$t', '${m['title_fa'] ?? 'وعده'} · ${m['time']}', items, 'today'));
      }
    }

    final every = (r['waterEvery'] as num?)?.toInt() ?? 0;
    final from = _minutes(r['waterFrom']), to = _minutes(r['waterTo']);
    if (every > 0 && from != null && to != null && minute >= from && minute <= to && (minute - from) % (every * 60) < 10) {
      final slot = (minute - from) ~/ (every * 60);
      due.add(('water_$slot', 'آب', 'یک لیوان آب بخور 💧', 'today'));
    }

    // One notification per minute, from the app's supplements and the free text of the reminders page.
    final supps = <int, List<String>>{};
    final fromApp = [for (final s in supplementsDue(app, now)) if (minute >= s.at && minute < s.at + 10) s];
    for (final s in fromApp) {
      if (!s.taken) (supps[s.at] ??= []).add(s.label);
    }
    for (final part in '${r['supplements'] ?? ''}'.split(RegExp(r'[,،\n]'))) {
      final t = _minutes(part);
      if (t == null || minute < t || minute >= t + 10) continue;
      final what = part.replaceAll(RegExp('[0-9۰-۹٠-٩]{1,2}:[0-9۰-۹٠-٩]{2}'), '').trim();
      if (fromApp.any((s) => s.at == t && _sameSupplement(what, s.name))) continue;
      final names = supps[t] ??= [];
      if (what.isNotEmpty) names.add(what);
    }
    supps.forEach((t, names) => due.add(('supp_$t', 'مکمل', names.isEmpty ? 'وقت مکمل‌هاست.' : names.join('، '), 'food')));

    if (at(r['missed'], 15) && days.isNotEmpty && !_trainedOn(app, day) && !_trainingNow(app, local)) {
      due.add(('missed', 'تمرین امروز هنوز ثبت نشده', 'اگه تمرین کردی ثبتش کن؛ اگه نشد بگو تا برنامه‌ی فردا رو تنظیم کنم.', 'today'));
    }
    final months = (r['bloodMonths'] as num?)?.toInt() ?? 3;
    if (months > 0 && local.weekday == 6 && at('10:00')) {
      final tests = ((await store.readMap('health'))['blood'] as List?) ?? const [];
      DateTime? last;
      for (final t in tests.whereType<Map>()) {
        final d = DateTime.tryParse('${t['at']}');
        if (d != null && (last == null || d.isAfter(last))) last = d;
      }
      if (last == null || nowUtc.difference(last).inDays > months * 30) {
        due.add((
          'blood',
          'آزمایش خون دوره‌ای',
          last == null
              ? 'هنوز آزمایشی ثبت نکردی. یک آزمایش کامل بده و نتیجه رو برام بفرست.'
              : 'از آخرین آزمایش خونت بیش از $months ماه گذشته. وقتشه دوباره بدی.',
          'coach/health',
        ));
      }
    }
    final habitDoc = await store.readMap('habits');
    if ((habitDoc['quit'] as Map?)?['active'] == true && at('22:00')) {
      final st = quitStats(habitDoc, nowUtc);
      due.add(('quit', 'ترک سیگار', 'سیگارهای امروز رو ثبت کن. تا امروز ${st['avoided']} سیگار نکشیدی 💪', 'coach/habits'));
    }
    if (local.weekday == 5 && at('20:00')) {
      final adj = await checkCalories();
      if (adj != null) due.add(('calories', 'تنظیم کالری', '${adj['reason_fa']}', 'food'));
    }
    final testsList = ((await store.readMap('reports'))['tests'] as List?) ?? const [];
    final lastTest = testsList.whereType<Map>().map((t) => DateTime.tryParse('${t['date']}')).whereType<DateTime>().fold<DateTime?>(
        null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (local.weekday == 6 && at('11:00') && (lastTest == null || nowUtc.difference(lastTest).inDays >= 42)) {
      due.add(('tests', 'تست‌های دوره‌ای', 'وقت تست‌های ۶ هفته‌ایه: قدرت، کوپر، انعطاف و ضربان. نتایج رو در اپ ثبت کن.', 'coach/tests'));
    }
    if (at(r['bedtime'])) due.add(('bed', 'وقت خواب', 'خواب خوب نصف ریکاوریه. گوشی رو بذار کنار 😴', 'today'));
    if (local.weekday == ((r['reportDay'] as num?)?.toInt() ?? 5) && at(r['reportAt'])) {
      due.add(('report', 'گزارش هفتگی', 'بیا گزارش این هفته رو بگیریم و برنامه‌ی هفته‌ی بعد رو بچینیم.', 'coach/report'));
    }

    final fresh = [for (final d in due) if (!sent.contains(d.$1)) d];
    if (fresh.isEmpty) return;
    // Marked before sending: the next tick can start while a slow device is still being served.
    final p2 = await store.readMap('push');
    p2['sent'] = {date: [...sent, for (final d in fresh) d.$1]};
    await store.write('push', p2);
    for (final d in fresh) {
      await notify(d.$2, d.$3, tag: d.$1, url: './?open=${d.$4}');
    }
  }

  /// Whether the free text [what] names the app's supplement [name], alone or with a dose («کراتین ۵ گرم»).
  static bool _sameSupplement(String what, String name) {
    final a = latinDigits(what).toLowerCase(), b = latinDigits(name).toLowerCase();
    return a == b || (a.startsWith('$b ') && RegExp(r'^(\d|(نیم|نصف|یک|دو|سه)(\s|$))').hasMatch(a.substring(b.length).trim()));
  }

  Snapshot? _appSnapshot;
  Map<String, dynamic> _app = const {};

  /// The app state for [tick], decoded again only after a new save. Do not change the returned map.
  Map<String, dynamic> _appState() {
    final now = state.current;
    if (identical(now, _appSnapshot)) return _app;
    Object? map;
    try {
      map = jsonDecode(now.text ?? '{}');
    } catch (_) {}
    _appSnapshot = now;
    return _app = map is Map<String, dynamic> ? map : const {};
  }

  static bool _trainedOn(Map app, String day) {
    final sessions = app['sessions'];
    return sessions is List && sessions.any((s) => s is Map && sessionDayKey(s, app) == day);
  }

  /// A workout is open and running. After six hours the app too treats it as forgotten.
  static bool _trainingNow(Map app, DateTime local) {
    final d = app['live'] is Map ? DateTime.tryParse('${app['liveStart']}') : null;
    if (d == null) return false;
    final ago = local.difference(DateTime.utc(d.year, d.month, d.day, d.hour, d.minute));
    return ago.inMinutes >= -5 && ago.inHours < 6;
  }
}

abstract final class CoachContextCompact {
  static String plan(Map week) {
    final out = <String>[];
    for (final d in (week['days'] as List?) ?? const []) {
      if (d is Map) out.add('day ${d['weekday']}: ${d['type']} ${d['title'] ?? ''}'.trim());
    }
    return out.join(' · ');
  }
}
