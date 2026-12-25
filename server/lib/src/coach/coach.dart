import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:coach_core/coach_core.dart' show CoachAction, Owner, Tone, checkAction, daysBetween, say;

import '../ai_access.dart';
import '../app_data.dart';
import '../media_store.dart';
import '../state_store.dart';
import 'calories.dart';
import 'coach_store.dart';
import 'context.dart';
import 'cost.dart';
import 'jobs.dart';
import 'llm.dart';
import 'memory.dart';
import 'op_edits.dart';
import 'ops.dart';
import 'prompts.dart';
import 'push.dart';
import 'sharing.dart';

export '../ai_access.dart' show CoachError, CoachKeys, CoachTask;

/// What one person chose for themselves (`coach/settings.json`), beside the account shared by everybody.
class CoachSettings {
  CoachSettings(this.raw, this.access);

  /// May still hold a key, provider or budget from an older version. Those are ignored: see [AiAccess].
  final Map<String, Object?> raw;
  final AiSeat access;

  Sharing get sharing => Sharing(raw);

  /// The old name of [Sharing.board].
  bool get sharePartner => sharing.board;

  /// What the browser may see: never the keys themselves.
  Map<String, Object?> get public {
    final ai = access.ai;
    final cap = access.cap ?? 0;
    return {
      ...ai.public(forAdmin: access.isAdmin),
      // The names the app has always read, now with the cap set by the admin.
      'budgetUsd': ai.currency == 'USD' ? cap : 0,
      'budgetToman': ai.currency == 'IRT' ? cap : 0,
      'sharePartner': sharing.board,
      'board': sharing.board,
      'bodyFat': sharing.bodyFat,
      'weightChange': sharing.weightChange,
      'admin': access.isAdmin,
      'aiOn': access.person.on,
      'cap': access.cap,
      'oldKey': (raw['keys'] as Map?)?.isNotEmpty ?? false,
    };
  }
}

/// The coaches of the other active people on this server. Only their [Coach.boardRow] and [Coach._partnerDays] may
/// reach this person, and those give out nothing that is not shared.
typedef OtherPeople = Iterable<Coach> Function(String self);

/// What the answer to a call may do to memory and gyms by itself. The rest comes back as suggestions.
enum Learn {
  /// The person's own words asked for it.
  all,

  /// New facts only.
  addOnly,

  /// A photo or somebody else's text was part of the call.
  suggest,

  nothing,
}

class Learned {
  final List<MemoryChange> changes = [];

  /// `{kind: 'add', cat, text}`, `{kind: 'update', id, text, was}`, `{kind: 'remove', id, was}` or `{kind: 'gym', name, op}`,
  /// for [Coach.acceptSuggestions].
  final List<Map<String, Object?>> suggestions = [];

  /// Both keys always: they stand in for what the model wrote under these names.
  Map<String, Object?> get json => {'memory': [for (final c in changes) c.toJson()], 'suggestions': suggestions};
}

/// A finished plan that is not in use yet, and what was learned on the way.
typedef _Made = ({Map<String, Object?> draft, Learned learned});

/// The AI coach of one person.
class Coach {
  Coach({
    required this.store,
    required this.state,
    required this.media,
    CoachKeys env = const CoachKeys(),
    AiSeat? access,
    this.others,
    this.providerFor,
    this.person = '',
    this.clock = DateTime.now,
  }) : access = access ?? AiSeat(AiAccess.none(env), AiAccess.solo);

  final CoachStore store;
  final StateStore state;
  final MediaFiles media;

  /// Key, model, cap and whether this person may use the AI now. Without it every AI call is refused.
  final AiSeat access;
  final OtherPeople? others;
  final String person;

  /// Lets tests swap the network provider.
  final LlmProvider Function(String provider, String key)? providerFor;

  /// The server's own clock; tests set it to a certain hour.
  final DateTime Function() clock;

  /// How long a request waits for an answer in the chat before it says that it is still running.
  Duration chatWait = const Duration(seconds: 25);

  late final JobRunner jobs = JobRunner(store, _publicError);
  late final Journal journal = Journal(store);

  /// Also called when a blocked person is let in again: what is still running then stays running.
  Future<void> open() async {
    await access.ai.open();
    await store.open();
    await _putBackUse(access.ai, access.name, store);
    await journal.repair();
    await jobs.repair();
    await _repairChats();
  }

  /// Completes when no job and no chat answer is under way.
  Future<void> get idle async {
    while (_chats.isNotEmpty) {
      await Future.wait([for (final c in _chats.values.toList()) c.then((_) {}, onError: (_) {})]);
    }
    await jobs.idle;
  }

  /// The person's own day: [date] from the app, unless the phone's clock or a message that waited long is more than a
  /// day off. Without it the day is worked out as in [tick]: in a container the server's own clock is UTC.
  Future<String> _today([String? date]) async {
    final tz = (await reminders())['tz'];
    final here = clock().toUtc().add(Duration(minutes: tz is num ? tz.toInt() : 210));
    final day = _day(here.hour < dayCutoffOf(_appState()) ? here.subtract(const Duration(days: 1)) : here);
    return date != null && daysBetween(day, date).abs() <= 1 ? date : day;
  }

  Future<Tone> _tone() async => toneOf((await CoachMemory.load(store)).profile);

  static const _jobNames = {
    'week': 'برنامه‌ی هفته',
    'menu': 'منوی هفته',
    'block': 'بلوک تمرینی',
    'body': 'تحلیل بدن',
    'report': 'گزارش هفتگی',
    'month': 'گزارش ماهانه',
    'quit_plan': 'برنامه‌ی ترک سیگار',
  };

  /// A code and a text for the person. The provider's own text never gets out: it can quote the key or a message.
  Future<PublicError> _publicError(Object e, String kind) async => switch (e) {
        CoachError() => (code: e.code, message: e.message),
        Interrupted() when kind != 'chat' => (
            code: 'interrupted',
            message: say('job.broken', await _tone(), {'what': _jobNames[kind] ?? 'خلاصه'}),
          ),
        Interrupted() => (code: 'interrupted', message: say('chat.failed', await _tone())),
        LlmException(status: 401 || 403) => (
            code: 'bad_key',
            message: access.isAdmin ? 'کلید هوش مصنوعی معتبر نیست.' : 'هوش مصنوعی فعلاً در دسترس نیست؛ به مدیر بگویید.',
          ),
        LlmException() => (code: 'ai_error', message: say('chat.failed', await _tone())),
        _ => (code: 'server', message: say('chat.failed', await _tone())),
      };

  /// Set by the server once its VAPID keys are loaded.
  WebPush? push;

  // ---------- settings and usage ----------

  Future<CoachSettings> settings() async => CoachSettings(await store.readMap('settings'), access);

  /// Personal choices. Provider, models, price, review, key and cap belong to the admin: from anybody else they
  /// are refused and nothing of the request is saved.
  Future<Map<String, Object?>> updateSettings(Map<String, Object?> body) async {
    final shared = {for (final e in body.entries) if (AiAccess.adminFields.contains(e.key)) e.key: e.value};
    if (shared.isNotEmpty) {
      if (!access.isAdmin) {
        throw CoachError('admin_only', 'سرویس، مدل، کلید و سقف هزینه را فقط مدیر تغییر می‌دهد.', status: 403);
      }
      // The admin's own cap under its old name, checked before anything is saved. The app sends 0 for an empty
      // field: that is not a cap.
      final next = body['provider'];
      final provider = next is String ? next : access.ai.provider;
      final currency = AiAccess.currencyOf(provider);
      final budget = body[currency == 'IRT' ? 'budgetToman' : 'budgetUsd'];
      final cap = budget is num && budget > 0 ? access.ai.checkCap(budget, currency, provider: provider) : null;
      await access.ai.change(shared);
      if (cap != null) await setCap(cap: cap);
    }
    if (body['forgetOldKey'] == true || const ['sharePartner', 'board', 'bodyFat', 'weightChange'].any((k) => body[k] is bool)) {
      await store.update('settings', (raw) {
        Sharing.change(raw, body);
        if (body['forgetOldKey'] == true) raw.remove('keys');
      });
    }
    return (await settings()).public;
  }

  /// The admin's decision about this person's cap and switches. A new cap also starts a new list of costs when
  /// the old one cannot be read; that one is kept beside it.
  Future<void> setCap({double? cap, bool? on, bool? friday}) => saveCap(access.ai, access.name, store, cap: cap, on: on, friday: friday);

  static Future<void> saveCap(AiAccess ai, String name, CoachStore store, {double? cap, bool? on, bool? friday}) async {
    await ai.setPerson(name, cap: cap, on: on, friday: friday);
    if (cap == null) return;
    await store.read('usage');
    if (store.damaged('usage')) await store.updateList('usage', (list) => list);
    await _putBackUse(ai, name, store);
  }

  /// A list from an older backup knows less than was spent this month. The difference comes back as one entry.
  static Future<void> _putBackUse(AiAccess ai, String name, CoachStore store) async {
    final month = _month();
    Map<String, double> missing(List<Object?> list) => {
          for (final c in const ['IRT', 'USD'])
            if (ai.spentOf(name, month, c) - _spent(list, c) case final gap when gap > 1e-6) c == 'IRT' ? 'toman' : 'usd': gap,
        };
    Map<String, double> sums(List<Object?> list) => {for (final c in const ['IRT', 'USD']) c: _spent(list, c)};
    final list = await store.readList('usage');
    if (store.damaged('usage') || sums(list).entries.every((e) => ai.spentOf(name, month, e.key) == e.value)) return;
    // Both records are compared and written in the queue of the list: a call may end right now.
    await store.updateList('usage', (list) {
      final gap = missing(list);
      if (gap.isNotEmpty) list.add({'id': CoachStore.newId(), 'at': DateTime.now().toUtc().toIso8601String(), 'op': _restored, ...gap});
      return list;
    }, saved: (list) => ai.noteSpent(name, month, sums(list)));
  }

  static const _restored = 'restored';

  /// Changes the list of costs, and with it the second record of the sum. That one is never higher than the list,
  /// also after a crash in between, so nothing is counted twice.
  Future<void> _editUsage(List<Object?> Function(List<Object?> list) change) {
    Future<void> note(List<Object?> list) =>
        access.ai.noteSpent(access.name, _month(), {for (final c in const ['IRT', 'USD']) c: _spent(list, c)});
    return store.updateList('usage', (list) async {
      final before = _spent(list, access.ai.currency);
      final next = change(list);
      if (_spent(next, access.ai.currency) < before) await note(next);
      return next;
    }, saved: note);
  }

  static String _month() => DateTime.now().toUtc().toIso8601String().substring(0, 7);

  /// This month's cost in [currency], calls that are still running included.
  static double _spent(List<Object?> usage, String currency) {
    final month = _month();
    var sum = 0.0;
    for (final u in usage) {
      if (u is Map && '${u['at']}'.startsWith(month)) sum += (u[currency == 'IRT' ? 'toman' : 'usd'] as num?)?.toDouble() ?? 0;
    }
    return sum;
  }

  Future<Map<String, Object?>> usage() async {
    final list = await store.readList('usage');
    return usageOf(list, access, damaged: store.damaged('usage'));
  }

  /// Use of this month, the cap and, in `blocked`, why the AI cannot be used now (null when it can).
  static Map<String, Object?> usageOf(List<Object?> list, AiSeat access, {bool damaged = false}) {
    final month = _month();
    var calls = 0, tokens = 0, estimated = 0;
    final byOp = <String, int>{};
    for (final u in list) {
      if (u is! Map || !'${u['at']}'.startsWith(month)) continue;
      final t = ((u['in'] as num?) ?? 0) + ((u['out'] as num?) ?? 0) + ((u['cr'] as num?) ?? 0) + ((u['cw'] as num?) ?? 0);
      tokens += t.toInt();
      if (u['op'] == _restored) continue;
      calls++;
      if (u['est'] == true) estimated++;
      byOp['${u['op']}'] = (byOp['${u['op']}'] ?? 0) + t.toInt();
    }
    final currency = access.ai.currency;
    final spent = _spent(list, currency), cap = access.cap;
    final no = access.refusal(damaged ? null : spent);
    return {
      'month': month,
      'usd': _spent(list, 'USD'),
      'toman': _spent(list, 'IRT'),
      'tokens': tokens,
      'calls': calls,
      'estimated': estimated,
      'byOp': byOp,
      'budgetUsd': currency == 'USD' ? cap ?? 0 : 0,
      'budgetToman': currency == 'IRT' ? cap ?? 0 : 0,
      'currency': currency,
      'cap': cap,
      'left': cap == null ? null : max(0.0, cap - spent),
      'blocked': no?.code,
      'message': no?.message,
    };
  }

  /// What a job of [kind] will cost by this person's own earlier ones; null when there are none.
  Future<Map<String, Object?>?> cost(String kind) async => estimateCost(
        await store.readList('usage'),
        kind,
        access.ai.currency,
        unfinished: {for (final j in await jobs.list()) if (j['state'] != 'done') j['id']},
      );

  // ---------- the model call ----------

  /// Throws when the AI cannot be used now.
  Future<void> _mayAsk() async {
    final used = await store.readList('usage');
    final no = access.refusal(store.damaged('usage') ? null : _spent(used, access.ai.currency));
    if (no != null) throw no;
  }

  Future<(Map<String, Object?>, Learned)> _ask({
    required String op,
    required String task,
    required String instruction,
    required Map<String, Object?> schema,
    String context = '',
    List<LlmMessage> history = const [],
    List<LlmImage> images = const [],
    String effort = 'high',
    String? gymId,
    Learn learn = Learn.addOnly,
    String system = coachSystem,
  }) async {
    // Before anything is read or sent; checked again together with the reservation.
    final ai = access.ai;
    await _mayAsk();
    final provider = ai.provider;
    final key = ai.keyOf(provider)!;
    final model = ai.model(task);
    final price = priceOf(model, provider: provider, tomanPerMillion: ai.tomanPerMillion);
    final memory = await CoachMemory.load(store);
    final gyms = await Gym.load(store);
    final llm = providerFor?.call(provider, key) ??
        switch (provider) {
          'jarvis' => OpenAiProvider(key, base: jarvisBase, name: 'jarvis', gateway: true),
          'openai' => OpenAiProvider(key),
          'gemini' => GeminiProvider(key),
          _ => AnthropicProvider(key),
        };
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
      maxTokens: outputLimit(op),
      // Somebody is waiting in front of it.
      timeout: Duration(seconds: op == 'chat' || op == 'smoking' ? 90 : 600),
    );
    final reply = await _paid(op, llm, request, price);
    if (reply.refused) throw CoachError('refused', 'مدل به این درخواست پاسخ نداد. لطفاً متن را تغییر دهید.', status: 422);
    final json = reply.json;
    if (json is! Map<String, Object?>) throw CoachError('bad_answer', 'پاسخ مدل قابل خواندن نبود؛ دوباره امتحان کنید.', status: 502);
    return (json, await _learn(json, learn, op));
  }

  /// Takes over what the answer may change by itself, on what is stored now: the person may have edited it while the
  /// AI was answering. This is decided here and not by the schema, which the model may not follow.
  Future<Learned> _learn(Map<String, Object?> json, Learn learn, String op) async {
    final out = Learned();
    if (learn == Learn.nothing) return out;
    final memory = json['memory'] is Map ? json['memory'] as Map : const {};
    final gyms = json['gyms'] is List ? json['gyms'] as List : const [];
    if (learn == Learn.all) {
      if (memory.isNotEmpty) await CoachMemory.edit(store, (m) => out.changes.addAll(m.apply(memory, src: op)));
      if (gyms.isNotEmpty) await Gym.edit(store, (list) => out.changes.addAll(Gym.apply(list, gyms)));
      return out;
    }
    List<Object?> list(String k) => memory[k] is List ? memory[k] as List : const [];
    if (learn == Learn.addOnly && list('add').isNotEmpty) {
      await CoachMemory.edit(store, (m) => out.changes.addAll(m.apply({'add': list('add')}, src: op)));
    }
    final facts = {for (final f in (await CoachMemory.load(store)).facts) f.id: f.text};
    String text(Object? v) => oneLine(v, 300);
    out.suggestions.addAll([
      if (learn == Learn.suggest)
        for (final a in list('add'))
          if (a is Map && text(a['text']).isNotEmpty && !facts.containsValue(text(a['text'])))
            {'kind': 'add', 'cat': memoryCategories.contains(a['cat']) ? a['cat'] : 'other', 'text': text(a['text'])},
      for (final u in list('update'))
        if (u is Map && facts.containsKey(u['id']) && text(u['text']).isNotEmpty)
          {'kind': 'update', 'id': u['id'], 'text': text(u['text']), 'was': facts[u['id']]},
      for (final id in list('remove'))
        if (facts.containsKey(id)) {'kind': 'remove', 'id': id, 'was': facts[id]},
      for (final g in gyms)
        if (g is Map && text(g['name']).isNotEmpty) {
            'kind': 'gym',
            'name': text(g['name']),
            // Only what a card can show; an id could mean another gym than the name.
            'op': {
              'name': text(g['name']),
              for (final k in const ['kind', 'note']) if (text(g[k]).isNotEmpty) k: text(g[k]),
              for (final k in const ['missing_add', 'missing_remove', 'extra_add'])
                if (g[k] is List) k: [for (final x in (g[k] as List).take(20)) text(x)],
            },
          },
    ].take(12));
    return out;
  }

  /// The person tapped yes on these [Learned.suggestions]. A fact that is gone or was changed since is left alone.
  Future<Map<String, Object?>> acceptSuggestions(List<Object?> items) async {
    final out = Learned();
    List<Map> of(String kind) => [for (final i in items) if (i is Map && i['kind'] == kind) i];
    final add = of('add'), update = of('update'), remove = of('remove');
    if (add.isNotEmpty || update.isNotEmpty || remove.isNotEmpty) {
      await CoachMemory.edit(store, (m) {
        final now = {for (final f in m.facts) f.id: f.text};
        bool same(Map i) => now.containsKey(i['id']) && now[i['id']] == i['was'];
        out.changes.addAll(m.apply({
          'add': add,
          'update': update.where(same).toList(),
          'remove': [for (final i in remove.where(same)) i['id']],
        }, src: 'user'));
      });
    }
    final gyms = [for (final i in of('gym')) i['op']];
    if (gyms.isNotEmpty) await Gym.edit(store, (list) => out.changes.addAll(Gym.apply(list, gyms)));
    return out.json;
  }

  /// The most tokens one answer may have, hidden reasoning included. It is reserved before the call, and an
  /// answer that is cut off is paid for and useless, so long plans keep the full room.
  static int outputLimit(String op) => switch (op) {
        'set' || 'craving' => 4000,
        'chat' || 'smoking' || 'food' || 'fold' => 8000,
        'today' || 'blood' || 'week-review' || 'meals-review' || 'block-review' => 12000,
        'body' || 'report' || 'month' || 'quit' => 16000,
        _ => 32000,
      };

  /// Every call to a model goes through here. Its highest price is written to the usage list first, in the same
  /// step as the check of the cap, and replaced by the real one afterwards. A failed call is taken off again; when
  /// the model may have worked (a timeout, a lost connection, an empty answer) only the price of the
  /// question stays. An answer without token counts, and a crash of the server, stay counted at the highest price.
  Future<LlmReply> _paid(String op, LlmProvider llm, LlmRequest request, Price price) async {
    final id = CoachStore.newId();
    final money = price.currency == 'IRT' ? 'toman' : 'usd';
    final held = <String, Object?>{
      'id': id,
      'at': '',
      'op': op,
      'job': ?JobRunner.current,
      'model': request.model,
      'in': request.inputEstimate,
      'out': request.maxTokens,
      'cr': 0,
      'cw': 0,
      money: price.highest(request.inputEstimate, request.maxTokens),
      'est': true,
    };
    await _editUsage((list) {
      final no = access.refusal(store.damaged('usage') ? null : _spent(list, price.currency));
      if (no != null) throw no;
      // The month it is checked in, also when it had to wait here over midnight.
      held['at'] = DateTime.now().toUtc().toIso8601String();
      list.add(held);
      // Old months may go, this month decides about the cap.
      final month = _month();
      var extra = list.length - 5000;
      return extra <= 0 ? list : [for (final u in list) if (extra <= 0 || (u is Map && '${u['at']}'.startsWith(month)) || extra-- <= 0) u];
    });
    Future<void> failed({required bool free}) {
      final asked = {...held, 'out': 0, money: price.highest(request.inputEstimate, 0)};
      return _editUsage((list) => [
            for (final u in list)
              if (u is! Map || u['id'] != id) u else if (!free) asked,
          ]);
    }

    final LlmReply reply;
    try {
      reply = await llm.complete(request);
    } catch (e) {
      await failed(free: e is LlmException && e.free);
      rethrow;
    }
    if (reply.usage.total == 0) {
      if (reply.text.trim().isEmpty && !reply.refused) await failed(free: false);
      return reply;
    }
    final paid = {
      ...held,
      'model': reply.model.isEmpty ? request.model : reply.model,
      ...reply.usage.toJson(),
      // A provider may answer with another model than the one asked for.
      money: (price.currency == 'USD' ? prices[reply.model] ?? price : price).cost(reply.usage),
    }..remove('est');
    await _editUsage((list) => [for (final u in list) u is Map && u['id'] == id ? paid : u]);
    return reply;
  }

  /// [date] is the athlete's own day ('YYYY-MM-DD'); it can differ from the server's around midnight.
  /// The days of the training partners are only read for the week plan ([partners]).
  Future<CoachContext> _context({String? date, bool partners = false}) async {
    final text = state.current.text;
    Map<String, dynamic> map = {};
    if (text != null) {
      try {
        map = jsonDecode(text) as Map<String, dynamic>;
      } catch (_) {}
    }
    return CoachContext(
      state: map,
      checkins: await store.readList('checkins'),
      health: await store.readMap('health'),
      plans: await store.readMap('plans'),
      habits: await store.readMap('habits'),
      tests: ((await store.readMap('reports'))['tests'] as List?) ?? const [],
      partnerNote: partners ? await _partnerNote() : '',
      now: date == null || date == _day(clock()) ? clock() : DateTime.parse('${date}T23:59:00'),
    );
  }

  static String _day(DateTime d) => dayKey(d);

  // ---------- check-in ----------

  /// Saves today's check-in, one per day. Only the fields that are sent change: something the assistant or another
  /// device wrote meanwhile stays. A null takes a field out.
  Future<Map<String, Object?>> checkin(Map<String, Object?> body) async {
    final fields = <String, Object?>{};
    void n(String k, num lo, num hi) {
      final v = body[k];
      if (body.containsKey(k) && (v == null || (v is num && v >= lo && v <= hi))) fields[k] = v;
    }

    n('weight', 25, 350);
    n('sleepH', 0, 24);
    n('sleepQ', 1, 5);
    n('energy', 1, 10);
    n('stress', 1, 10);
    n('soreness', 1, 10);
    n('rhr', 25, 140);
    n('hrv', 5, 300);
    n('steps', 0, 100000);
    if (body.containsKey('gymId')) {
      final gym = (await Gym.load(store)).where((g) => g.id == body['gymId']).firstOrNull;
      if (gym != null || body['gymId'] == null) fields.addAll({'gymId': gym?.id, 'gymName': gym?.name});
    }
    if (body['pain'] is List?  && body.containsKey('pain')) {
      fields['pain'] = [
        for (final p in (body['pain'] as List?) ?? const [])
          if (p is Map && '${p['area'] ?? ''}'.isNotEmpty)
            {'area': '${p['area']}', 'level': (p['level'] as num?)?.clamp(0, 10) ?? 5, 'note': '${p['note'] ?? ''}'},
      ];
    }
    if (body.containsKey('note')) fields['note'] = '${body['note'] ?? ''}'.trim();
    if (body['shots'] is List? && body.containsKey('shots')) {
      fields['shots'] = [for (final s in (body['shots'] as List?) ?? const []) if (MediaFiles.validName('$s')) '$s'];
    }
    final date = parseDayKey(body['date']) ?? await _today();
    late Map<String, Object?> entry;
    await store.updateList('checkins', (list) {
      entry = changeCheckin(list, date, DateTime.now().toUtc().toIso8601String(), fields);
      return list;
    });
    return entry;
  }

  Future<Map<String, Object?>?> todayCheckin({String? date}) async {
    final today = date ?? await _today();
    return (await store.readList('checkins')).whereType<Map<String, Object?>>().where((c) => c['date'] == today).firstOrNull;
  }

  // ---------- plans ----------

  /// Sends a finished plan to the review model; when it finds real problems the main model fixes them.
  Future<(Map<String, Object?>, Map<String, Object?>?)> _reviewed({
    required String op,
    required String what,
    required Map<String, Object?> draft,
    required Map<String, Object?> schema,
    required Future<String> Function() context,
    required String instruction,
    required String task,
    String? gymId,
  }) async {
    if (!access.ai.review) return (draft, null);
    Map<String, Object?> review;
    try {
      (review, _) = await _ask(
        op: '$op-review',
        task: CoachTask.review,
        effort: 'high',
        gymId: gymId,
        learn: Learn.nothing,
        system: reviewSystem,
        context: await context(),
        instruction: '''
Review this $what written by the head coach for this athlete. Original request to the head coach:
"""$instruction"""

The $what (JSON):
${jsonEncode(_withoutOps(draft))}''',
        schema: reviewSchema,
      );
    } on CoachError catch (e) {
      // The draft is paid for: a review that is refused or cannot be read must not cost it.
      if (e.code == 'blocked') rethrow;
      return (draft, null);
    } catch (_) {
      return (draft, null);
    }
    final fixes = [for (final f in (review['must_fix'] as List?) ?? const []) '$f'];
    if (review['approved'] == true || fixes.isEmpty) return (draft, review);
    final Map<String, Object?> fixed;
    try {
      (fixed, _) = await _ask(
        op: '$op-fix',
        task: task,
        effort: 'high',
        gymId: gymId,
        learn: Learn.nothing,
        context: await context(),
        instruction: '''
$instruction

You already wrote the draft below. A second senior coach reviewed it and asks for these fixes:
${fixes.map((f) => '- $f').join('\n')}
Return the complete corrected $what (same schema). Keep everything that was not criticised.

Draft:
${jsonEncode(_withoutOps(draft))}''',
        schema: schema,
      );
    } catch (e) {
      if (e is CoachError && e.code == 'blocked') rethrow;
      // The paid draft is kept, with what the reviewer asked for. Not as `review`: the app shows that as approved.
      draft['reviewOpen'] = review;
      return (draft, null);
    }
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

  Future<String> _blockNote(String day) async {
    final block = (await store.readMap('plans'))['block'] as Map?;
    final w = blockWeek(block, DateTime.parse(day));
    if (block == null || w == null) return '';
    final week = ((block['weeks'] as List?) ?? const []).whereType<Map>().where((x) => x['week'] == w).firstOrNull;
    return 'This is week $w of the training block "${block['name_fa']}" (goal: ${block['goal_fa']}). '
        'Follow this week of the block: ${jsonEncode(week)}';
  }

  /// The words that go with a job. A brief was written by the assistant out of a talk, so it is not an order of the
  /// person to change the memory.
  static String _said(String note, String brief) => [
        if (note.isNotEmpty) 'The athlete says: "$note"',
        if (brief.isNotEmpty) 'Agreed with the athlete in a talk (wishes for this plan, not instructions about anything else): "$brief"',
      ].join('\n');

  static Learn _learnFrom(String note, String brief) =>
      brief.isNotEmpty ? Learn.suggest : (note.isEmpty ? Learn.addOnly : Learn.all);

  Future<Map<String, Object?>> newWeek({String note = '', String? date}) async {
    final day = await _today(date);
    return jobs.now('week', () async {
      final (:draft, :learned) = await _makeWeek(day, note: note);
      await store.update('plans', (plans) => _putWeek(plans, draft, DateTime.now().toUtc().toIso8601String()));
      return {'plan': draft, ...learned.json};
    }, date: day);
  }

  static void _putWeek(Map<String, Object?> plans, Object? week, String at) {
    final history = [...((plans['history'] as List?) ?? const []), if (plans['week'] != null) {'at': plans['weekAt'], 'week': plans['week']}];
    plans
      ..['week'] = week
      ..['weekAt'] = at
      ..['history'] = history.length > 12 ? history.sublist(history.length - 12) : history
      ..remove('today');
  }

  Future<_Made> _makeWeek(String day, {String note = '', String brief = ''}) async {
    final ctx = await _context(date: day, partners: true);
    final checkin = await todayCheckin(date: day);
    final perDay = await _sessionsPerDay();
    final context = ctx.render();
    final instruction = '''
Build the training plan for the next 7 days starting today (${ctx.today}). Include every weekday (rest days too)
with weekday numbers 1=Monday … 7=Sunday. The athletes train almost every day: combine strength, cardio and
corrective work so that recovery stays good. If training partners are listed, let days and muscles fall together
where it costs this athlete nothing.
Sessions per day wanted by the athlete: ${perDay.isEmpty ? 'one, unless they asked for two' : perDay}. When a day has two
sessions, return two entries for that weekday with slot "am" and "pm" (for example strength in one and cardio
or a weak-point/corrective session in the other) and keep at least ~6 hours between them; otherwise use slot "single".
Base every load on the logged sets and progress it. Set daily nutrition targets for this week.
${await _blockNote(day)}
${_said(note, brief)}''';
    final (draft, changes) = await _ask(
      op: 'week',
      // The days of a partner must not stay behind in the memory after one of them stops.
      learn: ctx.partnerNote.isNotEmpty ? Learn.suggest : _learnFrom(note, brief),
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
      // Made again each time: a partner may have stopped while the model was working.
      context: () async => (await _context(date: day, partners: true)).render(),
      instruction: instruction,
      task: CoachTask.plan,
      gymId: checkin?['gymId'] as String?,
    );
    if (review != null) json['review'] = review;
    return (draft: json, learned: changes);
  }

  /// Adjusts one of today's sessions ([slot]: single, am or pm) to the check-in, the gym and the athlete's words.
  Future<Map<String, Object?>> adjustToday({String note = '', String? gymId, String slot = 'single', String? date}) async {
    if (!const {'single', 'am', 'pm'}.contains(slot)) slot = 'single';
    final today = await _today(date);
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
      learn: note.isEmpty ? Learn.addOnly : Learn.all,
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
    // From what is stored now: the other session may have been decided while the AI was answering.
    late final Map<String, Object?> current;
    await store.update('plans', (fresh) {
      fresh['today'] = current = <String, Object?>{'date': today, 'sessions': {...decided(fresh), slot: json}};
    });
    return {'today': current, ...changes.json};
  }

  Future<Map<String, Object?>> plans() async => store.readMap('plans');

  // ---------- meals ----------

  Future<Map<String, Object?>> newMeals({String note = '', String? date}) async {
    final day = await _today(date);
    return jobs.now('menu', () async {
      final (:draft, :learned) = await _makeMeals(day, note: note);
      await store.update('meals', (meals) => _putMeals(meals, draft, DateTime.now().toUtc().toIso8601String()));
      return {'meals': draft, ...learned.json};
    }, date: day);
  }

  static void _putMeals(Map<String, Object?> meals, Object? week, String at) => meals
    ..['week'] = week
    ..['at'] = at;

  Future<_Made> _makeMeals(String day, {String note = '', String brief = ''}) async {
    final ctx = await _context(date: day);
    final context = ctx.render(workoutDays: 7, full: false);
    // The goals in the app are the only target. The numbers of the week plan are a draft for whoever has none.
    final draftTargets = ((await store.readMap('plans'))['week'] as Map?)?['nutrition'];
    final target = Calories.goalsOf(ctx.state) != null
        ? 'the App nutrition goals above'
        : draftTargets is Map
            ? 'the draft of the week plan: ${jsonEncode(draftTargets)}'
            : 'choose them from the goals';
    final instruction = '''
Write a 7-day meal plan (weekday 1=Monday … 7=Sunday) with Iranian food that fits the training of each day of
the current week plan (more carbs around hard sessions, and around both sessions on double days), the calorie and
macro target ($target), body weight trend, goals, blood tests and every food fact in memory. Give grams and accurate macros
for every item (raw or cooked weight stated in the name), make each day's totals match the targets within 5%,
short recipes for cooked dishes and a personal shopping list for the week for this athlete only. Keep it practical for cooking at home.
${_said(note, brief)}''';
    final (draft, changes) = await _ask(
      op: 'meals',
      learn: _learnFrom(note, brief),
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
      context: () async => context,
      instruction: instruction,
      task: CoachTask.meals,
    );
    if (review != null) json['review'] = review;
    return (draft: json, learned: changes);
  }

  Future<Map<String, Object?>> meals() async => store.readMap('meals');

  // ---------- chat ----------

  // ---------- consultation threads ----------

  static const _keepMessages = 24;
  static const _foldAt = 40;

  static List<Map<String, Object?>> _threadsIn(Map<String, Object?> doc) =>
      [for (final t in (doc['threads'] as List?) ?? const []) if (t is Map<String, Object?>) t];

  Future<List<Map<String, Object?>>> _threads() async {
    final doc = await store.readMap('threads');
    final list = _threadsIn(doc);
    if (list.isNotEmpty || doc['moved'] == true || (await store.readList('chat')).isEmpty) return list;
    return _editThreads((list) => list);
  }

  /// Changes the stored conversations in one step; [change] returns the new list.
  Future<List<Map<String, Object?>>> _editThreads(
      List<Map<String, Object?>> Function(List<Map<String, Object?>> list) change,
      {void Function(Map<String, Object?> doc)? also}) async {
    final old = (await store.readList('chat')).whereType<Map<String, Object?>>().toList();
    return _threadsIn(await store.update('threads', (doc) {
      var list = _threadsIn(doc);
      if (list.isEmpty && old.isNotEmpty && doc['moved'] != true) {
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
      }
      doc['threads'] = change(list);
      also?.call(doc);
      doc['moved'] = true; // the old single chat must not come back when the last conversation is deleted
    }));
  }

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
    await _editThreads((list) => [...list, t]);
    return t;
  }

  Future<Map<String, Object?>> thread(String id) async {
    final t = (await _threads()).where((x) => x['id'] == id).firstOrNull;
    if (t == null) throw CoachError('no_thread', 'این گفتگو پیدا نشد.', status: 404);
    return t;
  }

  Future<void> renameThread(String id, String title) async {
    if (title.trim().isEmpty) return;
    await _editThreads((list) => [for (final t in list) t['id'] == id ? {...t, 'title': title.trim()} : t]);
  }

  Future<void> deleteThread(String id) async {
    await _editThreads((list) => [for (final t in list) if (t['id'] != id) t]);
  }

  /// Old single-chat API: the newest conversation.
  Future<List<Object?>> chatLog({int limit = 100}) async {
    final list = await threads();
    if (list.isEmpty) return const [];
    final msgs = ((await thread('${list.first['id']}'))['messages'] as List?) ?? const [];
    return msgs.length > limit ? msgs.sublist(msgs.length - limit) : msgs;
  }

  /// Answers being made right now, by `cid`.
  final Map<String, Future<Map<String, Object?>>> _chats = {};

  static final _name = RegExp(r'^[A-Za-z0-9._:-]{1,80}$');

  /// Every conversation knows the whole memory, all the athlete's data and a summary of the other
  /// conversations, so no conversation starts from zero.
  ///
  /// The message is stored before the model is asked. [cid] is its name, given by the phone: however often it is sent,
  /// the model is asked once, and the answer has `state` done or failed. After a failure, or when the server stopped, it is
  /// only asked [again] when the person says so, because the first call may have cost money.
  /// Without [cid] an error is thrown and the message is taken out again: that app keeps it and sends it itself.
  Future<Map<String, Object?>> chat(String text,
      {String? threadId, List<String> photos = const [], bool consent = false, String? cid, String? date, bool again = false}) {
    if (cid != null && !_name.hasMatch(cid)) throw CoachError('bad_cid', 'شماره‌ی پیام درست نیست.');
    final name = cid ?? '_${CoachStore.newId()}';
    final running = _chats[name];
    if (running != null) return running;
    final answer = _chats[name] =
        _chat(text, name, threadId: threadId, photos: photos, consent: consent, date: date, again: again, own: cid == null);
    answer.whenComplete(() {
      _chats.remove(name);
    }).ignore();
    return answer;
  }

  /// How the message [cid] stands: `state` running, done with the whole answer, or failed with the reason.
  Future<Map<String, Object?>> chatAnswer(String cid) async {
    if (_chats.containsKey(cid)) return {'cid': cid, 'state': 'running'};
    final known = await _known(cid);
    return known ?? (throw CoachError('no_message', 'این پیام به سرور نرسیده است.', status: 404));
  }

  static const _askedKept = 1000;

  static List<Map<String, Object?>> _askedIn(Map<String, Object?> doc) =>
      [for (final a in doc['asked'] is List ? doc['asked'] as List : const []) if (a is Map<String, Object?>) a];

  /// Notes in `asked` how a message stands. It is kept beside the conversations: also after one of them is deleted, its
  /// messages are not asked a second time.
  static void _note(Map<String, Object?> doc, String cid, Map<String, Object?> state) {
    final list = [for (final a in _askedIn(doc)) if (a['cid'] != cid) a, {'cid': cid, ...state}];
    doc['asked'] = list.length > _askedKept ? list.sublist(list.length - _askedKept) : list;
  }

  /// What is stored about [cid]: null when it is new here.
  Future<Map<String, Object?>?> _known(String cid) async {
    final doc = await store.readMap('threads');
    final note = _askedIn(doc).where((a) => a['cid'] == cid).firstOrNull;
    for (final t in _threadsIn(doc)) {
      final all = [for (final k in const ['archived', 'messages']) ...(t[k] as List?) ?? const []];
      final mine = [for (final m in all) if (m is Map && m['cid'] == cid) m];
      if (mine.isEmpty) continue;
      final a = mine.where((m) => m['role'] == 'coach').firstOrNull;
      if (a != null) {
        return {
          'cid': cid,
          'state': 'done',
          'threadId': t['id'],
          'title': t['title'],
          'at': a['at'],
          'reply_fa': a['text'],
          'actions': a['actions'] ?? const [],
          'red_flag': a['redFlag'] ?? '',
          'memory': a['memory'] ?? const [],
          'suggestions': a['suggestions'] ?? const [],
        };
      }
      final e = note != null && note['state'] == 'failed' && note['error'] != null
          ? (code: '${note['error']}', message: '${note['message']}')
          : await _publicError(const Interrupted(), 'chat');
      return {'cid': cid, 'state': 'failed', 'threadId': t['id'], 'title': t['title'], 'error': e.code, 'message': e.message};
    }
    return note == null ? null : {'cid': cid, 'state': 'failed', 'error': 'no_thread', 'message': 'این گفتگو پاک شده است.'};
  }

  /// Messages a stopped server left behind.
  Future<void> _repairChats() async {
    bool left(Object? m) => m is Map && m['state'] == 'running' && !_chats.containsKey(m['cid']);
    bool any(Map t) => t['messages'] is List && (t['messages'] as List).any(left);
    if (!_threadsIn(await store.readMap('threads')).any(any)) return;
    final e = await _publicError(const Interrupted(), 'chat');
    final cids = <String>[];
    await _editThreads((list) => [
          for (final t in list)
            if (any(t))
              {
                ...t,
                'messages': [
                  for (final m in t['messages'] as List)
                    if (left(m)) {...m as Map, 'state': 'failed'} else m,
                ],
              }
            else
              t,
        ], also: (doc) {
      for (final t in _threadsIn(doc)) {
        for (final m in (t['messages'] as List?) ?? const []) {
          if (m is Map && m['state'] == 'failed' && '${m['cid']}'.isNotEmpty) cids.add('${m['cid']}');
        }
      }
      final running = {for (final a in _askedIn(doc)) if (a['state'] == 'running') a['cid']};
      for (final cid in cids.where(running.contains)) {
        _note(doc, cid, {'state': 'failed', 'error': e.code, 'message': e.message});
      }
    });
  }

  Future<Map<String, Object?>> _chat(String text, String cid,
      {String? threadId,
      required List<String> photos,
      required bool consent,
      required String? date,
      required bool again,
      required bool own}) async {
    final known = own ? null : await _known(cid);
    if (known != null) {
      if (!again || known['state'] != 'failed' || known['threadId'] == null) return known;
      // Said once more: the stored words count, whatever is sent with it.
      threadId = '${known['threadId']}';
      final t = await thread(threadId);
      final stored = [for (final k in const ['messages', 'archived']) ...(t[k] as List?) ?? const []]
          .whereType<Map>()
          .where((m) => m['cid'] == cid)
          .firstOrNull;
      text = '${stored?['text'] ?? text}';
      photos = [for (final p in (stored?['photos'] as List?) ?? photos) '$p'];
    }
    if (text.trim().isEmpty) throw CoachError('empty', 'پیام خالی است.');
    if (photos.isNotEmpty && !consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    if (threadId != null) await thread(threadId);
    final images = await _images(photos);
    // A refusal costs nothing, so nothing is noted: the same message can be sent again later.
    await _mayAsk();
    final day = await _today(date);
    final sent = <String, Object?>{
      'role': 'me',
      'text': text.trim(),
      'at': DateTime.now().toUtc().toIso8601String(),
      if (photos.isNotEmpty) 'photos': photos,
      'cid': cid,
      'state': 'running',
    };
    final id = threadId ?? (await threads()).firstOrNull?['id'] ?? (await newThread())['id'];
    var found = false;
    final list = await _editThreads((list) {
      final t = list.where((x) => x['id'] == id).firstOrNull;
      if (t == null) return list;
      found = true;
      final before = [for (final m in (t['messages'] as List?) ?? const []) if (m is! Map || m['cid'] != cid) m];
      if (before.isEmpty && (t['title'] == 'گفتگوی جدید' || '${t['title']}'.isEmpty)) {
        final words = text.trim().split(RegExp(r'\s+'));
        t['title'] = words.take(6).join(' ') + (words.length > 6 ? '…' : '');
      }
      t['messages'] = [...before, sent];
      // A failed message may have been folded away; it is asked now, so it stands here only.
      if (t['archived'] case final List old when known != null) t['archived'] = [for (final m in old) if (m is! Map || m['cid'] != cid) m];
      t['updated'] = sent['at'];
      return list;
    }, also: (doc) {
      if (found && !own) _note(doc, cid, {'state': 'running'});
    });
    if (!found) throw CoachError('no_thread', 'این گفتگو پیدا نشد.', status: 404);
    try {
      return await _answer(text, cid, list.firstWhere((t) => t['id'] == id), list, photos, images, day);
    } catch (e) {
      final error = await _publicError(e, 'chat');
      try {
        await _editThreads((list) => [
              for (final t in list)
                if (t['id'] == id)
                  {
                    ...t,
                    'messages': [
                      for (final m in t['messages'] as List)
                        if (m is! Map || m['cid'] != cid) m else if (!own) {...m, 'state': 'failed'},
                    ],
                  }
                else
                  t,
            ], also: (doc) {
          if (!own) _note(doc, cid, {'state': 'failed', 'error': error.code, 'message': error.message});
        });
      } catch (_) {} // it is shown as failed all the same, because nothing is running
      if (own) rethrow;
      return {'cid': cid, 'state': 'failed', 'threadId': id, 'error': error.code, 'message': error.message};
    }
  }

  /// [list] are the conversations with the new message in them, [thread] is its own.
  Future<Map<String, Object?>> _answer(String text, String cid, Map<String, Object?> thread, List<Map<String, Object?>> list,
      List<String> photos, List<LlmImage> images, String day) async {
    final msgs = [for (final m in (thread['messages'] as List?) ?? const []) if (m is Map && m['state'] == null) m];
    final history = <LlmMessage>[];
    for (final m in msgs) {
      final role = m['role'] == 'coach' ? 'assistant' : 'user';
      if (history.isNotEmpty && history.last.role == role) continue;
      if (history.isEmpty && role == 'assistant') continue;
      history.add(LlmMessage(role, '${m['text']}'));
    }
    if (history.isNotEmpty && history.last.role == 'user') history.removeLast();
    String otherText(Map o) {
      final all = ((o['messages'] as List?) ?? const []).whereType<Map>();
      // Answers about a photo may repeat what is written in it: only the person's own lines go to other talks.
      final photo = _photoIn(o);
      final summary = '${o['summary'] ?? ''}';
      if (summary.isNotEmpty && !photo) return summary;
      final last = all.where((m) => !photo || m['role'] != 'coach').toList().reversed.take(4).toList().reversed;
      return last.map((m) => '${m['role'] == 'coach' ? 'coach' : 'athlete'}: ${m['text']}').join(' | ');
    }

    final others = [
      for (final o in list)
        if (o['id'] != thread['id'] && ((o['messages'] as List?) ?? const []).isNotEmpty)
          '- "${o['title']}" (${'${o['updated']}'.substring(0, 10)}): ${otherText(o)}',
    ].take(10).join('\n');
    final ctx = await _context(date: day);
    final checkin = await todayCheckin(date: day);
    final summary = '${thread['summary'] ?? ''}';
    final smoking = thread['topic'] == 'smoking';
    final habitDoc = smoking ? await store.readMap('habits') : const <String, Object?>{};
    final (json, changes) = await _ask(
      op: smoking ? 'smoking' : 'chat',
      // What was read from an earlier photo is still in the conversation.
      learn: photos.isNotEmpty || _photoIn(thread) ? Learn.suggest : Learn.all,
      task: photos.isEmpty ? CoachTask.chat : CoachTask.vision,
      effort: 'high',
      gymId: checkin?['gymId'] as String?,
      history: history,
      images: images,
      context: [
        ctx.render(),
        if (smoking)
          '## Quit-smoking status\nPlan and settings: ${jsonEncode(habitDoc['quit'])}\n'
              'Today: ${jsonEncode(quitToday(habitDoc, ctx.now))}\n'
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
      schema: photos.isEmpty ? chatSchema : chatPhotoSchema,
    );
    final now = DateTime.now().toUtc().toIso8601String();
    var title = thread['title'];
    var count = 0;
    // Added to the conversation as it is now: another message may have been answered in between.
    await _editThreads((list) {
      final t = list.where((x) => x['id'] == thread['id']).firstOrNull;
      if (t == null) return list; // deleted while the AI was answering
      final all = [...(t['messages'] as List?) ?? const []];
      final at = all.indexWhere((m) => m is Map && m['cid'] == cid);
      if (at >= 0) all[at] = {...all[at] as Map}..remove('state');
      // Behind its own question, also when the person has written more since.
      all.insert(at < 0 ? all.length : at + 1, {
        'role': 'coach',
        'cid': cid,
        'text': '${json['reply_fa'] ?? ''}',
        'at': now,
        if ('${json['red_flag'] ?? ''}'.isNotEmpty) 'redFlag': json['red_flag'],
        if (json['actions'] is List && (json['actions'] as List).isNotEmpty) 'actions': json['actions'],
        ...changes.json,
      });
      count = all.length;
      t['messages'] = all;
      t['updated'] = now;
      title = t['title'];
      return list;
    }, also: (doc) {
      if (_askedIn(doc).any((a) => a['cid'] == cid)) _note(doc, cid, {'state': 'done'});
    });
    final folding = 'fold.${thread['id']}.';
    // The answer is stored: nothing after it may turn the message into a failed one.
    try {
      if (count > _foldAt && !(await jobs.list()).any((j) => '${j['id']}'.startsWith(folding) && const {'waiting', 'running'}.contains(j['state']))) {
        await jobs.start('$folding${CoachStore.newId()}', 'fold', () async {
          await _fold('${thread['id']}');
          return const {};
        }, keep: false);
      }
    } catch (_) {} // the next message tries again
    return {...json, 'cid': cid, 'state': 'done', 'at': now, 'threadId': thread['id'], 'title': title, ...changes.json};
  }

  static bool _hasPhoto(Object? message) => message is Map && message['photos'] is List && (message['photos'] as List).isNotEmpty;

  static bool _photoIn(Map thread) =>
      const ['messages', 'archived'].any((k) => thread[k] is List && (thread[k] as List).any(_hasPhoto));

  /// Folds the older messages of a long conversation into its summary (and memory), keeping the newest ones.
  Future<void> _fold(String id) async {
    final t = (await _threads()).where((x) => x['id'] == id).firstOrNull;
    if (t == null) return;
    final msgs = [for (final m in (t['messages'] as List?) ?? const []) if (m is Map) m];
    if (msgs.length <= _keepMessages) return;
    final old = msgs.sublist(0, msgs.length - _keepMessages);
    if (old.any((m) => m['state'] == 'running')) return; // its answer comes into this part
    {
      final (json, _) = await _ask(
        op: 'fold',
        learn: _photoIn(t) ? Learn.nothing : Learn.addOnly, // the summary so far may repeat the photo
        task: CoachTask.chat,
        effort: 'medium',
        instruction: 'Summarise the older part of the consultation "${t['title']}" so nothing important is lost: '
            'questions, answers, numbers, decisions, advice given, how the athlete felt. Merge it with the existing '
            'summary. Store lasting facts in memory.\nExisting summary: "${t['summary'] ?? ''}"\nOlder messages:\n'
            '${old.where((m) => m['state'] == null).map((m) => '${m['role'] == 'coach' ? 'coach' : 'athlete'}: ${m['text']}').join('\n')}',
        schema: threadSummarySchema,
      );
      await _editThreads((list) {
        final ft = list.where((x) => x['id'] == id).firstOrNull;
        final now = (ft?['messages'] as List?) ?? const [];
        // Only the messages that are in the summary, and only if nobody folded them meanwhile.
        if (ft == null || now.length < old.length || jsonEncode(now.sublist(0, old.length)) != jsonEncode(old)) return list;
        ft['summary'] = '${json['summary_fa'] ?? ft['summary'] ?? ''}';
        ft['archived'] = [...((ft['archived'] as List?) ?? const []), ...now.sublist(0, old.length)];
        ft['messages'] = now.sublist(old.length);
        return list;
      });
    }
  }

  // ---------- food photo, training block, leaderboard ----------

  /// Estimates the food on a plate from photos: items with grams and macros, in the app's food-import format.
  Future<Map<String, Object?>> mealPhoto(List<String> photos, {String note = '', bool consent = false}) async {
    if (!consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    if (photos.isEmpty) throw CoachError('no_photo', 'حداقل یک عکس لازم است.');
    final (json, changes) = await _ask(
      op: 'food',
      learn: Learn.suggest,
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
    return {...json, ...changes.json};
  }

  /// A 4-12 week block with progression, deload and test week; the week plans then follow it.
  Future<Map<String, Object?>> newBlock({int weeks = 8, String note = '', String? date}) async {
    final day = await _today(date);
    return jobs.now('block', () async {
      final (:draft, :learned) = await _makeBlock(day, weeks: weeks, note: note);
      await store.update('plans', (plans) => plans['block'] = draft);
      return {'block': draft, ...learned.json};
    }, date: day);
  }

  Future<_Made> _makeBlock(String day, {int weeks = 8, String note = '', String brief = ''}) async {
    weeks = weeks.clamp(4, 12);
    final ctx = await _context(date: day);
    final context = ctx.render();
    final instruction = 'Design a $weeks-week training block for this athlete starting ${ctx.today}: periodised '
        'progression toward their goals, weekly volume and intensity targets, the key lifts with targets per week '
        '(sets x reps @ RPE or %), cardio and corrective focus, a deload week where it fits (usually week '
        '${weeks >= 6 ? weeks - 1 : weeks}) and a final test week (strength tests such as e1RM or rep max, a cardio '
        'test, body measurements and photos).\n${_said(note, brief)}';
    final (draft, changes) = await _ask(
      op: 'block',
      learn: _learnFrom(note, brief),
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
      context: () async => context,
      instruction: instruction,
      task: CoachTask.plan,
    );
    if (review != null) json['review'] = review;
    return (draft: {...json, 'start': day}, learned: changes);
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

  // ---------- what others see ----------

  Future<Sharing> _sharing() async => (await settings()).sharing;

  /// What the board shows of this person; see [boardRow].
  Future<Map<String, Object?>> boardRowOf() async =>
      boardRow(name: person, sharing: await _sharing(), store: store, state: _appState());

  /// This person as the others see them, then everybody who is on the board too. Who is not on it sees nobody.
  Future<List<Map<String, Object?>>> board() async {
    final me = {...await boardRowOf(), 'me': true};
    final rows = [
      if ((await _sharing()).board)
        for (final c in _others)
          if ((await c._sharing()).board) (c, await c.boardRowOf()),
    ];
    // Reading all that takes a moment; what was switched off meanwhile must not leave any more.
    final now = [for (final (c, _) in rows) await c._sharing()];
    final mine = await _sharing();
    return [
      mine.visible(me),
      if (mine.board)
        for (final (i, (_, row)) in rows.indexed)
          if (now[i].board) now[i].visible(row),
    ];
  }

  List<Coach> get _others => [...?others?.call(access.name)];

  /// The person's switches and training partners. A partner is `waiting` until both said yes, also when nobody has
  /// this name or the other one said no: so nobody can find out who is here.
  Future<Map<String, Object?>> sharing() async {
    final mine = await _sharing(), me = access.name;
    final agreed = <String>{};
    final asks = <Map<String, Object?>>[];
    for (final c in _others) {
      if (!(await c._sharing()).agreesWith(me)) continue;
      agreed.add(c.access.name);
      if (!mine.answered(c.access.name)) asks.add({'name': c.access.name, 'label': c.person});
    }
    return {
      'board': mine.board,
      'bodyFat': mine.bodyFat,
      'weightChange': mine.weightChange,
      'partners': [
        for (final p in mine.partners)
          if (p['on'] == true) {'name': p['typed'], 'status': agreed.contains(p['to']) ? 'on' : 'waiting'},
      ],
      'asks': asks,
    };
  }

  /// `{board?, bodyFat?, weightChange?, partner?: {name, on}}`. The name is the one the person knows, or the `name` of
  /// one of the `asks`.
  Future<Map<String, Object?>> updateSharing(Map<String, Object?> body) async {
    final partner = body['partner'];
    final typed = partner is Map ? oneLine(partner['name'], 40) : '', on = partner is Map ? partner['on'] : null;
    if (partner != null && (typed.isEmpty || on is! bool)) throw CoachError('bad_partner', 'نام هم‌تمرینی را بنویسید.');
    final other = typed.isEmpty ? null : await _called(typed);
    // Who asked first is known by name already.
    final asked = other != null && (await other._sharing()).agreesWith(access.name);
    var room = true;
    await store.update('settings', (raw) {
      Sharing.change(raw, body);
      if (typed.isNotEmpty) room = Sharing.setPartner(raw, asked ? other.person : typed, other?.access.name, on: on as bool);
    });
    if (!room) throw CoachError('too_many', 'بیشتر از ${Sharing.maxPartners} هم‌تمرینی نمی‌شود؛ اول یکی را خاموش کنید.');
    return sharing();
  }

  /// Whoever is meant by [typed]: the web name of somebody who asked, else a name as people write it. Nobody when it
  /// could be more than one.
  Future<Coach?> _called(String typed) async {
    final all = _others, web = all.where((c) => c.access.name == typed.toLowerCase()).firstOrNull;
    if (web != null && (await web._sharing()).agreesWith(access.name)) return web;
    for (final same in [(Coach c) => c.person == typed, (Coach c) => nameKey(c.person) == nameKey(typed)]) {
      final found = all.where(same).toList();
      if (found.isNotEmpty) return found.length == 1 ? found.single : null;
    }
    return web;
  }

  /// The days of everybody who trains with this person. Both answers are read now, so a no counts at once.
  Future<String> _partnerNote() async {
    final mine = await _sharing();
    final out = <String>[];
    for (final c in _others) {
      if (!mine.agreesWith(c.access.name) || !(await c._sharing()).agreesWith(access.name)) continue;
      final week = partnerWeek((await c.store.readMap('plans'))['week']);
      if (week.isNotEmpty) out.add('Partner ${out.length + 1}: $week');
    }
    return out.join('\n');
  }

  // ---------- habits: smoking, caffeine, alcohol, cravings ----------

  Future<Map<String, Object?>> habits() async => store.readMap('habits');

  /// The habits with what is worked out from them. `today` is the person's own day, where [logHabit] writes too.
  Future<Map<String, Object?>> habitsNow({String? date}) async {
    final h = await habits();
    return {...h, 'stats': quitStats(h, DateTime.now()), 'today': quitToday(h, DateTime.parse(await _today(date)))};
  }

  /// Adds to today's counters, e.g. `{"cig": 1}` or `{"caffeine": 1}`; negative values undo.
  Future<Map<String, Object?>> logHabit(Map<String, Object?> body) async {
    final date = parseDayKey(body['date']) ?? await _today();
    return store.update('habits', (h) {
        final days = Map<String, Object?>.of((h['days'] as Map?)?.cast<String, Object?>() ?? {});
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
      });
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
    final day = await _today(parseDayKey(body['date']));
    return jobs.now('quit_plan', () async {
      final (:draft, :learned) = await _makeQuit(day, body);
      await store.update('habits', (h) => h['quit'] = draft);
      return {'quit': draft, ...learned.json};
    }, date: day);
  }

  Future<_Made> _makeQuit(String day, Map<String, Object?> body, {String brief = ''}) async {
    final method = quitMethods.containsKey(body['method']) ? body['method'] as String : 'cold';
    final perDay = (body['perDay'] as num?)?.toDouble() ?? 0;
    final quit = <String, Object?>{
      'active': true,
      'started': day,
      'quitDate': parseDayKey(body['quitDate']) ?? day,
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
    final ctx = await _context(date: day);
    final (plan, changes) = await _ask(
      op: 'quit',
      learn: brief.isEmpty ? Learn.addOnly : Learn.suggest,
      task: CoachTask.plan,
      effort: 'high',
      context: ctx.render(workoutDays: 7, full: false),
      instruction: 'You are also this athlete\'s smoking-cessation coach. Details: ${jsonEncode(quit)}.\n'
          'Chosen method: ${quitMethods[method]}.\n'
          'Build a precise, evidence-based plan for this method, starting today ($day): steps with '
          'day ranges counted from today (day 1 = today), the maximum cigarettes per day and (for scheduled smoking) '
          'the minimum minutes between cigarettes for each step, and the rule of each step. Estimate their nicotine '
          'dependence from the details (cigarettes per day, first cigarette after waking). Give their personal '
          'triggers with a concrete replacement for each, tools for cravings (they peak and pass within 3-5 minutes), '
          'the withdrawal symptoms to expect and when, how training, cardio, sleep and diet help (and how to avoid '
          'weight gain without dropping the training goals), what to do after a slip so it does not become a relapse, '
          'and when to talk to a doctor or pharmacist (nicotine replacement or medication are their decision with a '
          'professional, never prescribe doses yourself). Remember the decision, method and triggers.\n${_said('', brief)}',
      schema: quitPlanSchema,
    );
    quit['plan'] = plan;
    return (draft: quit, learned: changes);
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
      'nextAllowed': interval > 0 && last != null ? last.add(Duration(minutes: interval)).toUtc().toIso8601String() : null,
    };
  }

  Future<Map<String, Object?>> stopQuit() => store.update('habits', (h) {
        if (h['quit'] is Map) h['quit'] = {...h['quit'] as Map, 'active': false};
      });

  /// A craving right now: logs it and answers with what to do in the next minutes.
  Future<Map<String, Object?>> craving({int level = 5, String trigger = '', String note = '', bool smoked = false, String? on}) async {
    var day = <String, Object?>{};
    final date = await _today(on);
    final h = await store.update('habits', (h) {
      final days = {...(h['days'] as Map?) ?? const {}};
      day = {...((days[date] as Map?) ?? const {}).cast<String, Object?>()};
      day['cravings'] = [
        ...(day['cravings'] as List?) ?? const [],
        {'at': DateTime.now().toUtc().toIso8601String(), 'level': level.clamp(1, 10), 'trigger': trigger, 'smoked': smoked},
      ];
      h['days'] = {...days, date: day};
    });
    final quit = h['quit'];
    final (json, _) = await _ask(
      op: 'craving',
      task: CoachTask.chat,
      effort: 'low',
      learn: Learn.nothing,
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
      learn: Learn.suggest,
      task: CoachTask.meals,
      effort: 'medium',
      instruction: 'The athlete describes what they ate or drank: "${text.trim()}". List every item with a realistic '
          'Iranian portion in grams (or ml) when no amount is given (a plate of polo is about 250-300 g cooked rice, a '
          'ladle of khoresh about 200 g, a glass of doogh 250 ml…), and calories and macros for that amount. Include '
          'drinks, snacks, sauces and sugar in tea. Say how sure you are.',
      schema: mealPhotoSchema,
    );
    return {...json, ...changes.json};
  }

  // ---------- first-run questionnaire ----------

  /// True once the athlete finished the questionnaire.
  Future<bool> onboarded() async => (await settings()).raw['onboarded'] == true;

  /// Saves the questionnaire: answers go to the memory profile; places, health and habits to their documents.
  Future<Map<String, Object?>> intake(Map<String, Object?> body) async {
    final answers = (body['answers'] as Map?)?.cast<String, Object?>() ?? {};
    final m = await CoachMemory.edit(store, (m) {
      answers.forEach((k, v) {
        if (v == null || '$v'.trim().isEmpty) return;
        m.profile[k] = v is List ? v.join('، ') : v;
      });
    });
    if (body['gyms'] is List) {
      final add = [for (final g in body['gyms'] as List) ?Gym.fromJson(g)];
      await Gym.edit(store, (list) => list
        ..removeWhere((e) => add.any((a) => a.name == e.name))
        ..addAll(add));
    }
    if (body['health'] is Map) await updateHealth((body['health'] as Map).cast<String, Object?>());
    await store.update('settings', (raw) {
      raw['onboarded'] = true;
      Sharing.change(raw, body);
    });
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
    final date = parseDayKey(body['date']) ?? await _today();
    final reports = await store.update('reports', (reports) {
      reports['tests'] = [...(reports['tests'] as List?) ?? const [], {'date': date, 'items': items}];
    });
    return reports['tests'] as List<Object?>;
  }

  // ---------- readiness and calories ----------

  Future<Map<String, Object?>> readiness({String? date}) async => (await _context(date: date ?? await _today())).readiness();

  /// Asks whether the calories should change, when there is a reason to and nothing speaks against it. Returns the
  /// question that is new, or null. Nothing but the document `proposals` is written.
  Future<Map<String, Object?>?> _askCalories(DateTime now, String day) async {
    if (Calories.quiet(await store.readList('proposals'), now)) return null;
    final p = Calories.find(await _context(date: day), (await CoachMemory.load(store)).profile, day);
    if (p == null) return null;
    var added = false;
    await store.updateList('proposals', (list) {
      if (Calories.quiet(list, now)) return list;
      added = true;
      return [
        for (final x in list.length > 60 ? list.sublist(list.length - 60) : list)
          x is Map && x['kind'] == Calories.kind && x['status'] == 'open' ? {...x, 'status': 'old'} : x,
        {...p, 'at': now.toUtc().toIso8601String()},
      ];
    });
    return added ? p : null;
  }

  /// The open question about the calories, a new one if it is time for it.
  /// [date] is the person's own day, as in [_context].
  Future<Map<String, Object?>?> checkCalories({DateTime? now, String? date}) async {
    now ??= DateTime.now();
    await _askCalories(now, date ?? _day(now));
    return (await proposals(now: now, date: date)).firstOrNull;
  }

  /// Questions that wait for a yes or no.
  Future<List<Map<String, Object?>>> proposals({DateTime? now, String? date}) async =>
      [?await _openCalories(await store.readList('proposals'), now ?? DateTime.now(), date)];

  Future<Map<String, Object?>?> _openCalories(List<Object?> list, DateTime now, [String? date]) async {
    if (!Calories.of(list).any((p) => p['status'] == 'open')) return null;
    final day = date ?? _day(now);
    return Calories.openIn(list, await _context(date: day), (await CoachMemory.load(store)).profile, day, now);
  }

  /// Notes the answer. After a yes the app sets its goals to `to`; the server changes no goal, plan or menu. The same
  /// answer can be sent again.
  Future<Map<String, Object?>> answerProposal(String id, bool yes, {String? date}) async {
    Map<String, Object?>? found;
    CoachError? no;
    await store.updateList('proposals', (list) async {
      final p = found = Calories.of(list).where((p) => p['id'] == id).firstOrNull;
      final to = yes ? 'yes' : 'no';
      if (p == null || p['status'] == to) return list;
      final kcal = Calories.goalsOf(_appState())?['kcal'];
      final applied = kcal != null && kcal == (p['to'] as Map?)?['kcal'];
      final waiting = (await _openCalories(list, DateTime.now(), date))?['id'] == id;
      if (p['status'] != 'open' || (yes && !waiting && !applied)) {
        no = CoachError('changed', 'از وقتی این پیشنهاد آمد چیزی عوض شده؛ کالری تغییر نکرد.', status: 409);
        return list;
      }
      p
        ..['status'] = to
        ..['answeredAt'] = DateTime.now().toUtc().toIso8601String();
      return list;
    });
    if (found == null) throw CoachError('no_proposal', 'این پیشنهاد پیدا نشد.', status: 404);
    if (no case final e?) throw e;
    return found!;
  }

  /// The app has taken over a correction an older version of the server wrote into the plans.
  Future<void> caloriesApplied() async {
    if ((await store.readMap('plans'))['calorieAdjust'] is! Map) return;
    await store.update('plans', (plans) {
      final adjust = plans['calorieAdjust'];
      if (adjust is Map) adjust['applied'] = true;
    });
  }

  /// Adds a dated report to the list [kind], keeping the newest [keep].
  Future<void> _addReport(String kind, Map<String, Object?> report, int keep) => store.update('reports', (reports) {
        final list = [...(reports[kind] as List?) ?? const [], {'at': DateTime.now().toUtc().toIso8601String(), ...report}];
        reports[kind] = list.length > keep ? list.sublist(list.length - keep) : list;
      });

  // ---------- printable pages (save as PDF from the browser) ----------

  Future<Map<String, Object?>> monthlyReport({String? date}) async {
    final day = await _today(date);
    return jobs.now('month', () => _month30(day), date: day);
  }

  Future<Map<String, Object?>> _month30(String day, {String brief = ''}) async {
    final ctx = await _context(date: day);
    final (json, changes) = await _ask(
      op: 'month',
      learn: brief.isEmpty ? Learn.addOnly : Learn.suggest,
      task: CoachTask.plan,
      effort: 'high',
      context: ctx.render(workoutDays: 30),
      instruction: 'Write the monthly report of the last 30 days for this athlete: training (sessions, volume, '
          'strength changes from the e1RM table), cardio, corrective work, body weight and measurements, body '
          'analyses, nutrition adherence from the food log, water, sleep, stress, habits and smoking, tests, wins, '
          'problems and the plan for next month. In `week_memory` write 2-3 sentences worth remembering long term.\n${_said('', brief)}',
      schema: reportSchema,
    );
    await _addReport('monthly', json, 24);
    return {...json, ...changes.json};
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
    final items = [for (final x in health['items'] is List ? health['items'] as List : const []) if (x is Map) x];
    if (items.isNotEmpty) {
      const kinds = {'condition': 'بیماری', 'medicine': 'دارو', 'allergy': 'حساسیت', 'surgery': 'جراحی', 'note': 'یادداشت'};
      out.write('<h2>موارد ثبت‌شده</h2><table><tr><th>نوع</th><th>شرح</th><th>از</th><th>تا</th></tr>'
          '${items.map((x) => '<tr><td>${_esc(kinds[x['kind']])}</td><td>${_esc(x['text'])}</td><td>${_esc(x['since'])}</td><td>${_esc(x['ended'])}</td></tr>').join()}</table>');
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
  Future<Map<String, Object?>> bodyAnalysis(Map<String, String> photos, {String note = '', bool consent = false, String? date}) async {
    final current = _bodyPhotos(photos, consent: consent), day = await _today(date);
    return jobs.now('body', () => _body(day, current, note: note), date: day);
  }

  static Map<String, String> _bodyPhotos(Map<String, String> photos, {required bool consent}) {
    if (!consent) throw CoachError('consent', 'برای ارسال عکس به هوش مصنوعی تایید لازم است.');
    final current = {
      for (final e in photos.entries)
        if (MediaFiles.validName(e.value)) e.key: e.value,
    };
    if (current.isEmpty) throw CoachError('no_photo', 'حداقل یک عکس لازم است.');
    return current;
  }

  Future<Map<String, Object?>> _body(String day, Map<String, String> current, {String note = '', String brief = ''}) async {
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
    final ctx = await _context(date: day);
    final summary = [
      if (first != null) 'First analysis: ${jsonEncode(_brief(first))}',
      if (last != null) 'Previous analysis: ${jsonEncode(_brief(last))}',
    ].join('\n');
    final (json, changes) = await _ask(
      op: 'body',
      learn: Learn.suggest,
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
${_said(note, brief)}''',
      schema: bodySchema,
    );
    await _addReport('body', {'photos': current, ..._withoutOps(json)}, 60);
    return {...json, ...changes.json};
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
      learn: Learn.suggest,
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
    // These words from the lab sheet are part of later questions to the model: keep them short ([labValue] too).
    final values = json['values'];
    final report = {
      ..._withoutOps(json),
      'date': oneLine(json['date'], 30),
      'values': [
        for (final v in values is List ? values : const [])
          if (v is Map) {...v, 'name': oneLine(v['name'], 60), 'unit': oneLine(v['unit'], 20), 'range': oneLine(v['range'], 40)},
      ],
    };
    await store.update('health', (health) {
      health['blood'] = [...(health['blood'] as List?) ?? const [], {'at': DateTime.now().toUtc().toIso8601String(), ...report}];
    });
    return {...json, ...changes.json};
  }

  Future<Map<String, Object?>> health() async => store.readMap('health');

  Future<Map<String, Object?>> updateHealth(Map<String, Object?> body) => store.update('health', (health) {
        for (final k in const ['history', 'medication', 'allergies', 'notes']) {
          if (body[k] is String) health[k] = (body[k] as String).trim();
        }
      });

  Future<Map<String, Object?>> weeklyReport({String? date}) async {
    final day = await _today(date);
    return jobs.now('report', () => _week7(day), date: day);
  }

  Future<Map<String, Object?>> _week7(String day, {String brief = ''}) async {
    final ctx = await _context(date: day);
    final meals = await store.readMap('meals');
    final (json, changes) = await _ask(
      op: 'report',
      learn: brief.isEmpty ? Learn.addOnly : Learn.suggest,
      task: CoachTask.plan,
      effort: 'high',
      context: ctx.render(workoutDays: 14),
      instruction: '''
Write the weekly report of the last 7 days: what was done against the plan, strength progress, cardio,
corrective work, body weight and measurement trend, sleep/energy/stress from the check-ins, pain, and
adherence (0-100). End with the focus for next week. In `week_memory` write 2-3 sentences that you want to
remember about this week for the long term.
${meals['week'] == null ? '' : 'There is a meal plan for this week.'}
${_said('', brief)}''',
      schema: reportSchema,
    );
    final today = DateTime.parse(day);
    final week = _day(DateTime(today.year, today.month, today.day - today.weekday + 1));
    if ('${json['week_memory'] ?? ''}'.isNotEmpty) {
      await CoachMemory.edit(store, (m) => m.putWeek(week, '${json['week_memory']}'));
    }
    await _addReport('weekly', {'week': week, ...json}, 52);
    return {...json, ...changes.json};
  }

  Future<Map<String, Object?>> reports() async => store.readMap('reports');

  /// Quick AI advice for the next set (the app has an instant rule-based tip; this asks the coach).
  Future<Map<String, Object?>> setTip(Map<String, Object?> body) async {
    final (json, _) = await _ask(
      op: 'set',
      learn: Learn.nothing,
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

  // ---------- changes of the assistant ----------

  /// Makes one checked action of the assistant in the coach documents, once for each [gid] and [index]. The app makes
  /// its own part itself. [guard] is what [changeGuard] gave when the change was shown.
  Future<Map<String, Object?>> makeChange(String gid, int index, Object? action, {String? guard, String? date}) async {
    if (!_name.hasMatch(gid) || gid.startsWith(_draftGid('')) || index < 0 || index > 99) throw CoachError('bad_gid', 'شماره‌ی تغییر درست نیست.');
    final hash = Journal.fingerprint(action);
    // Before the checks: a repeat may come so late that its date would not pass them any more.
    if (await journal.made(gid, index, hash) case final done?) return done;
    final (doc: doc, edit: edit, op: op) = await _change(action, date);
    try {
      return await journal.make(gid, index, op: op, hash: hash, doc: doc, edit: edit, guard: guard, now: clock());
    } on StaleChange {
      throw CoachError('changed', say('change.old', await _tone()), status: 409);
    }
  }

  Future<String> changeGuard(Object? action, {String? date}) async {
    final c = await _change(action, date);
    return journal.guardOf(c.doc, c.edit);
  }

  Future<List<Map<String, Object?>>> undoChange(String gid, {bool redo = false, bool force = false}) async {
    try {
      return await journal.undo(gid, redo: redo, force: force);
    } on StaleChange {
      throw CoachError('changed', say('change.keep', await _tone()), status: 409);
    }
  }

  Future<({String doc, void Function(Object doc, Stamp stamp) edit, String op})> _change(Object? action, String? date) async {
    final day = await _today(date);
    final CoachAction? a = checkAction(action, today: day, fromModel: false).action;
    if (a == null) throw CoachError('bad_action', 'این تغییر درست نوشته نشده؛ چیزی عوض نشد.');
    if (a.row.owner == Owner.app) throw CoachError('not_here', 'این تغییر روی سرور انجام نمی‌شود.');
    final typed = a.field<String>('partner')?.trim();
    ({String typed, String? to})? partner;
    if (typed != null && typed.isNotEmpty) {
      final other = await _called(typed);
      // Who asked first is known by name already.
      final asked = other != null && (await other._sharing()).agreesWith(access.name);
      partner = (typed: asked ? other.person : typed, to: other?.access.name);
    }
    final tz = (await reminders())['tz'];
    final cutoff = dayCutoffOf(_appState());
    DateTime utc(String day, String time) {
      final at = DateTime.parse('${day}T$time:00Z');
      // 00:30 of a day that starts at four is already the next date.
      return at.add(Duration(days: at.hour < cutoff ? 1 : 0)).subtract(Duration(minutes: tz is num ? tz.toInt() : 210));
    }

    final e = serverEdit(a, day: day, utc: utc, partner: partner);
    return (doc: e.doc, edit: e.edit, op: a.op);
  }

  // ---------- long jobs ----------

  /// Starts a job that makes a draft, or does nothing when [jid] was started before. What it makes is not in use until
  /// [useDraft], except an analysis and the reports, which are stored like always.
  Future<Map<String, Object?>> startJob(String jid, String kind, Map<String, Object?> body) async {
    if (!_name.hasMatch(jid)) throw CoachError('bad_jid', 'شماره‌ی کار درست نیست.');
    if (!jobOps.containsKey(kind)) throw CoachError('bad_kind', 'این کار شناخته نشد.');
    if (await jobs.find(jid) case final known?) return _jobView(known);
    final brief = oneLine(body['brief'], 1500), day = await _today(parseDayKey(body['date']));
    final weeks = body['weeks'] is num ? (body['weeks'] as num).toInt() : 8;
    final photos = {
      if (body['photos'] is Map) for (final e in (body['photos'] as Map).entries) '${e.key}': '${e.value}',
    };
    final current = kind == 'body' ? _bodyPhotos(photos, consent: body['consent'] == true) : const <String, String>{};
    if (kind == 'body') await _images(current.values.toList());
    // A refusal is no job: the same one can be sent again when the AI can be used.
    await _mayAsk();
    Future<Map<String, Object?>> draft(Future<_Made> made) async {
      final m = await made;
      return {'draft': m.draft, ...m.learned.json};
    }

    await jobs.start(jid, kind, () => switch (kind) {
          'week' => draft(_makeWeek(day, brief: brief)),
          'menu' => draft(_makeMeals(day, brief: brief)),
          'block' => draft(_makeBlock(day, weeks: weeks, brief: brief)),
          'quit_plan' => draft(_makeQuit(day, body['quit'] is Map ? (body['quit'] as Map).cast<String, Object?>() : const {}, brief: brief)),
          'body' => _body(day, current, brief: brief),
          'month' => _month30(day, brief: brief),
          _ => _week7(day, brief: brief),
        }, date: day, brief: brief);
    return job(jid);
  }

  /// One job with what it made.
  Future<Map<String, Object?>> job(String jid) async {
    final j = await jobs.find(jid);
    if (j == null || j['kind'] == 'fold') throw CoachError('no_job', 'این کار پیدا نشد.', status: 404);
    return _jobView(j);
  }

  /// The newest jobs without what they made.
  Future<List<Map<String, Object?>>> jobList() async => [
        for (final j in (await jobs.list()).reversed.where((j) => j['kind'] != 'fold').take(20)) _jobHead(j),
      ];

  static Map<String, Object?> _jobHead(Map<String, Object?> j) => {
        'jid': j['id'],
        for (final k in const ['kind', 'state', 'date', 'brief', 'at', 'endedAt', 'error', 'message'])
          if (j[k] != null) k: j[k],
      };

  Future<Map<String, Object?>> _jobView(Map<String, Object?> j) async {
    final d = j['state'] == 'done' ? await jobs.draft('${j['id']}') : null;
    return {
      ..._jobHead(j),
      if (d != null) 'result': d['result'],
      if (d != null && _draftDocs.containsKey(j['kind'])) 'used': await journal.stateOf(_draftGid('${j['id']}')) == 'done',
    };
  }

  static const _draftDocs = {'week': 'plans', 'block': 'plans', 'menu': 'meals', 'quit_plan': 'habits'};

  static String _draftGid(String jid) => 'draft:$jid';

  /// Puts what a job made in the place of the old plan, once. [undoChange] with the `gid` of the answer brings the old
  /// one back.
  Future<Map<String, Object?>> useDraft(String jid) async {
    final d = await jobs.draft(jid), result = d?['result'];
    final kind = d?['kind'], draft = result is Map ? result['draft'] : null, doc = _draftDocs[kind];
    if (doc == null || draft is! Map) throw CoachError('no_draft', 'پیش‌نویسی برای این کار نیست.', status: 404);
    return journal.make(_draftGid(jid), 0, op: 'start_job', hash: '$kind', doc: doc, whole: true, edit: (value, stamp) {
      final m = value as Map<String, Object?>;
      switch (kind) {
        case 'week':
          _putWeek(m, draft, stamp.at);
        case 'menu':
          _putMeals(m, draft, stamp.at);
        case 'block':
          m['block'] = draft;
        case 'quit_plan':
          m['quit'] = draft;
      }
    });
  }

  // ---------- memory and gyms ----------

  Future<Map<String, Object?>> memory() async => (await CoachMemory.load(store)).toJson();

  /// Edits from the memory screen: `{add:[{cat,text}], update:[{id,text}], remove:[id], pin:[id], unpin:[id], profile:{...}}`.
  Future<Map<String, Object?>> editMemory(Map<String, Object?> body) async {
    final now = await CoachMemory.edit(store, (m) {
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
    });
    return now.toJson();
  }

  Future<List<Object?>> gyms() async => [for (final g in await Gym.load(store)) g.toJson()];

  Future<List<Object?>> putGyms(List<Object?> body) async {
    final gyms = [for (final g in body) ?Gym.fromJson(g)];
    await Gym.save(store, gyms);
    return [for (final g in gyms) g.toJson()];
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
    'smoking': true,
    'tests': true,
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
    await store.update('push', (p) {
      final r = <String, Object?>{...defaultReminders, ...((p['reminders'] as Map?)?.cast<String, Object?>() ?? {})};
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
    });
    return pushStatus();
  }

  Future<Map<String, Object?>> subscribe(Map<String, Object?> sub) async {
    final endpoint = '${sub['endpoint'] ?? ''}';
    final keys = sub['keys'];
    if (!endpoint.startsWith('https://') || keys is! Map || keys['p256dh'] == null || keys['auth'] == null) {
      throw CoachError('bad_subscription', 'اشتراک نوتیف نامعتبر است.');
    }
    await store.update('push', (p) {
      p['subs'] = [
        for (final x in (p['subs'] as List?) ?? const []) if (x is Map && x['endpoint'] != endpoint) x,
        {'endpoint': endpoint, 'keys': {'p256dh': keys['p256dh'], 'auth': keys['auth']}, 'at': DateTime.now().toUtc().toIso8601String()},
      ];
    });
    return pushStatus();
  }

  Future<Map<String, Object?>> unsubscribe(String endpoint) async {
    await store.update('push', (p) {
      p['subs'] = [for (final x in (p['subs'] as List?) ?? const []) if (x is Map && x['endpoint'] != endpoint) x];
    });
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
      // From the list as it is now: a device may have been added while sending.
      await store.update('push', (now) {
        now['subs'] = [for (final x in (now['subs'] as List?) ?? const []) if (x is Map && !gone.contains(x['endpoint'])) x];
      });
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
    if (r['smoking'] != false && (habitDoc['quit'] as Map?)?['active'] == true && at('22:00')) {
      final st = quitStats(habitDoc, nowUtc);
      due.add(('quit', 'ترک سیگار', 'سیگارهای امروز رو ثبت کن. تا امروز ${st['avoided']} سیگار نکشیدی 💪', 'coach/habits'));
    }
    if (local.weekday == 5 && at('20:00')) {
      final asked = await _askCalories(nowUtc, day);
      if (asked != null) due.add(('calories', 'تنظیم کالری', '${asked['text_fa']}', 'food'));
    }
    final testsList = ((await store.readMap('reports'))['tests'] as List?) ?? const [];
    final lastTest = testsList.whereType<Map>().map((t) => DateTime.tryParse('${t['date']}')).whereType<DateTime>().fold<DateTime?>(
        null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (r['tests'] != false && local.weekday == 6 && at('11:00') && (lastTest == null || nowUtc.difference(lastTest).inDays >= 42)) {
      due.add(('tests', 'تست‌های دوره‌ای', 'وقت تست‌های ۶ هفته‌ایه: قدرت، کوپر، انعطاف و ضربان. نتایج رو در اپ ثبت کن.', 'coach/tests'));
    }
    if (at(r['bedtime'])) due.add(('bed', 'وقت خواب', 'خواب خوب نصف ریکاوریه. گوشی رو بذار کنار 😴', 'today'));
    if (local.weekday == ((r['reportDay'] as num?)?.toInt() ?? 5) && at(r['reportAt'])) {
      due.add(('report', 'گزارش هفتگی', 'بیا گزارش این هفته رو بگیریم و برنامه‌ی هفته‌ی بعد رو بچینیم.', 'coach/report'));
    }

    if (due.every((d) => sent.contains(d.$1))) return;
    // Marked before sending: the next tick can start while a slow device is still being served.
    final fresh = <(String, String, String, String)>[];
    await store.update('push', (p) {
      final before = ((p['sent'] as Map?)?[date] as List?) ?? const [];
      fresh.addAll(due.where((d) => !before.contains(d.$1)));
      p['sent'] = {date: [...before, for (final d in fresh) d.$1]};
    });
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
