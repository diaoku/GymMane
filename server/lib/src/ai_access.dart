import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'coach/coach_store.dart';
import 'coach/llm.dart';
import 'serial.dart';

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

abstract final class CoachTask {
  static const plan = 'plan'; // week plan, day adjust, report
  static const meals = 'meals'; // meal plans and macros
  static const chat = 'chat'; // chat and quick answers
  static const vision = 'vision'; // body photos and blood test photos
  static const review = 'review'; // second opinion on plans and meals
  static const all = [plan, meals, chat, vision, review];
}

/// What the admin decided about one person's use of the AI.
class PersonAi {
  const PersonAi({this.on = true, this.cap, this.currency = '', this.friday = true, this.blocked = false});

  final bool on;

  /// The most this person may spend in a month, in [currency] (IRT = toman, or USD). Null: not set yet.
  final double? cap;
  final String currency;

  /// The finished Friday review may be prepared for them.
  final bool friday;

  /// Only used for people from GYMMANE_PEOPLE; the others have their status in people.json.
  final bool blocked;

  static PersonAi fromJson(Object? raw) {
    if (raw is! Map) return const PersonAi();
    // A value of a wrong type gives nobody money or access.
    final cap = raw['cap'];
    return PersonAi(
      on: raw['ai'] == null || raw['ai'] == true,
      cap: cap is num && cap.isFinite && cap > 0 ? cap.toDouble() : null,
      currency: '${raw['currency'] ?? ''}',
      friday: raw['friday'] != false,
      blocked: raw['blocked'] != null && raw['blocked'] != false,
    );
  }
}

/// The one AI account of this server: key, provider, models and price, and the cap of each person.
/// Kept in `<data>/ai.json`, which no route serves. Only the admin changes it. Always read live, so a change
/// applies to the next call.
class AiAccess {
  AiAccess(String dataDir, this.env, {this.admin = solo})
      : _file = File('$dataDir${Platform.pathSeparator}$fileName'),
        _useFile = File('$dataDir${Platform.pathSeparator}$useFileName');

  /// Without a file nobody has a cap, so nobody can use the AI.
  AiAccess.none(this.env)
      : _file = null,
        _useFile = null,
        admin = solo;

  static const fileName = 'ai.json';

  /// The only person of an install without GYMMANE_PEOPLE. Never a web name: those have no underscore.
  static const solo = '_me';

  /// What everybody has spent this month. Never part of a backup: restoring one must not give money back.
  static const useFileName = 'ai-use.json';

  final File? _file;
  final File? _useFile;
  final CoachKeys env;

  /// Web name of the admin.
  String admin;

  /// The file is there but cannot be read. The AI stays off and nothing is written over it.
  bool broken = false;

  /// There was no file at start: the admin's earlier settings have to be taken over.
  bool fresh = false;

  Map<String, Object?> _doc = {};
  final _writes = Serial();
  Future<void>? _opened;

  Future<void> open() => _opened ??= _open();

  Future<void> _open() async {
    final f = _file;
    if (f == null) return;
    try {
      final use = jsonDecode(await _useFile!.readAsString());
      if (use is Map<String, Object?>) _use = use;
    } catch (_) {} // not there yet, or lost: the lists of the people still count
    if (!await f.exists()) {
      fresh = true;
      return;
    }
    try {
      final doc = jsonDecode(await f.readAsString()) as Map<String, Object?>;
      for (final k in const ['keys', 'unused', 'models', 'people']) {
        if (doc[k] is! Map?) throw FormatException(k);
      }
      if (((doc['people'] as Map?) ?? const {}).values.any((p) => p is! Map)) throw const FormatException('people');
      _doc = doc;
    } catch (_) {
      broken = true;
      stderr.writeln('$fileName cannot be read: the AI stays off, and people from GYMMANE_PEOPLE except the admin cannot sign in, until it is repaired.');
    }
  }

  Future<void> _change(void Function(Map<String, Object?> doc) edit) => _writes.run(() async {
        await open();
        final f = _file;
        if (broken || f == null) {
          throw CoachError('ai_file', 'فایل تنظیمات هوش مصنوعی روی سرور خوانده نمی‌شود؛ چیزی تغییر نکرد.', status: 500);
        }
        final next = jsonDecode(jsonEncode(_doc)) as Map<String, Object?>;
        edit(next);
        await f.parent.create(recursive: true);
        await writeWhole(f, const JsonEncoder.withIndent(' ').convert(next));
        _doc = next;
        fresh = false;
      });

  static Map<String, Object?> _sub(Map<String, Object?> doc, String key) {
    final v = doc[key];
    return v is Map<String, Object?> ? v : doc[key] = <String, Object?>{};
  }

  // ---------- the shared account ----------

  String get provider {
    final p = '${_doc['provider'] ?? env.provider ?? ''}';
    if (providerModels.containsKey(p)) return p;
    return providerModels.keys.where((p) => env.of(p) != null).firstOrNull ?? 'jarvis';
  }

  static String currencyOf(String provider) => provider == 'jarvis' ? 'IRT' : 'USD';

  String get currency => currencyOf(provider);

  String? _typed(String provider, [String from = 'keys']) {
    final k = (_doc[from] as Map?)?[provider];
    return k is String && k.isNotEmpty ? k : null;
  }

  /// The key typed by the admin in the app wins over the one from the server's environment.
  String? keyOf(String provider) => _typed(provider) ?? env.of(provider);

  String model(String task) {
    final m = '${(_doc['models'] as Map?)?[task] ?? ''}';
    if (m.isNotEmpty) return m;
    return taskDefaults[provider]?[task] ?? providerModels[provider]!.first;
  }

  double get tomanPerMillion {
    final rate = _doc['tomanPerMillion'];
    return rate is num && rate > 0 ? rate.toDouble() : jarvisTomanPerMillion;
  }

  /// A second model checks week plans and meal plans before they are saved.
  bool get review => _doc['review'] != false;

  /// Fields only the admin may change, under every name an app version has used for them.
  static const adminFields = {
    'provider', 'models', 'keys', 'tomanPerMillion', 'review', 'budgetUsd', 'budgetToman', 'cap', 'currency', 'ai', 'friday', //
  };

  /// Anything else cannot be sent in a header, and the error of the failed call would carry the key.
  static bool _sendable(String key) => RegExp(r'^[\x21-\x7e]{1,500}$').hasMatch(key);

  /// Changes provider, models, price, review and keys. An empty key removes the stored one.
  /// Checks everything first: with one wrong value nothing changes.
  Future<void> change(Map<String, Object?> body) {
    Never bad(String message) => throw CoachError('bad_value', message);
    final p = body['provider'];
    if (p != null && !providerModels.containsKey(p)) bad('این سرویس شناخته نشد.');
    final rate = body['tomanPerMillion'];
    if (rate != null && (rate is! num || !rate.isFinite || rate <= 0)) bad('نرخ باید عددی بزرگ‌تر از صفر باشد.');
    final review = body['review'];
    if (review != null && review is! bool) bad('مقدار بازبینی درست نیست.');
    final models = body['models'];
    if (models != null &&
        (models is! Map || models.entries.any((e) => !CoachTask.all.contains(e.key) || e.value is! String || (e.value as String).length > 80))) {
      bad('نام مدل درست نیست.');
    }
    final keys = body['keys'];
    if (keys != null && (keys is! Map || keys.entries.any((e) => !providerModels.containsKey(e.key) || e.value is! String))) {
      bad('کلید درست نیست.');
    }
    final clean = {for (final e in ((keys as Map?) ?? const {}).entries) '${e.key}': (e.value as String).trim()};
    if (clean.values.any((k) => k.isNotEmpty && !_sendable(k))) bad('کلید نباید فاصله یا حرف فارسی داشته باشد.');
    return _change((doc) {
      if (p != null && p != provider) {
        doc.remove('models'); // the names belong to the other provider
      }
      if (p != null) doc['provider'] = p;
      (models as Map?)?.forEach((k, v) => _sub(doc, 'models')['$k'] = (v as String).trim());
      if (rate != null) doc['tomanPerMillion'] = (rate as num).toDouble();
      if (review != null) doc['review'] = review;
      clean.forEach((k, v) {
        _sub(doc, 'unused').remove(k);
        if (v.isEmpty) {
          _sub(doc, 'keys').remove(k);
        } else {
          _sub(doc, 'keys')[k] = v;
        }
      });
    });
  }

  // ---------- people ----------

  /// Everybody something was ever decided about, or who has spent something.
  Iterable<String> get names => {for (final n in ((_doc['people'] as Map?) ?? const {}).keys) '$n', ..._use.keys};

  PersonAi of(String name) {
    final p = PersonAi.fromJson((_doc['people'] as Map?)?[name]);
    if (p.cap != null || name != admin) return p;
    // GYMMANE_AI_BUDGET_* is the admin's own cap until one is typed in the app.
    final own = currency == 'IRT' ? env.budgetToman : env.budgetUsd;
    return PersonAi(on: p.on, cap: own != null && own > 0 ? own : null, currency: currency, friday: p.friday);
  }

  /// The cap of [name] when it can be compared with what the provider costs.
  double? capOf(String name) {
    final p = of(name);
    return p.currency == currency ? p.cap : null;
  }

  /// A cap for [currency], or a [CoachError] that says what is wrong.
  /// [provider] is the one that will be used, when it changes in the same step.
  double checkCap(Object? cap, Object? currency, {String? provider}) {
    final needed = currencyOf(provider ?? this.provider);
    if (cap is! num || !cap.isFinite || cap <= 0 || cap > 1e12) {
      throw CoachError('cap', 'سقف ماهانه را بنویسید؛ عددی بزرگ‌تر از صفر.');
    }
    if (currency != needed) {
      throw CoachError('currency', needed == 'IRT' ? 'سقف باید به تومان باشد.' : 'سقف باید به دلار باشد.');
    }
    return cap.toDouble();
  }

  /// Null leaves a value as it is.
  Future<void> setPerson(String name, {double? cap, bool? on, bool? friday, bool? blocked}) => _change((doc) {
        final p = _sub(_sub(doc, 'people'), name);
        if (cap != null) {
          p['cap'] = cap;
          p['currency'] = currency;
        }
        if (on != null) p['ai'] = on;
        if (friday != null) p['friday'] = friday;
        if (blocked != null) p['blocked'] = blocked;
      });

  Map<String, Object?> _use = {};
  final _useWrites = Serial();

  /// What [name] had spent in [month] by currency, as far as it was noted.
  double spentOf(String name, String month, String currency) {
    final p = _use[name];
    final v = p is Map && p['month'] == month ? p[currency] : null;
    return v is num && v.isFinite && v > 0 ? v.toDouble() : 0;
  }

  Future<void> noteSpent(String name, String month, Map<String, double> spent) => _useWrites.run(() async {
        final f = _useFile;
        if (f == null || spent.entries.every((e) => spentOf(name, month, e.key) == e.value)) return;
        _use[name] = {'month': month, ...spent};
        try {
          await writeWhole(f, jsonEncode(_use));
        } on FileSystemException catch (_) {} // only a second record: the call goes on
      });

  /// The person of a single install became [name] of a shared one, or the other way round.
  Future<void> moveSolo(String name) async {
    final people = (_doc['people'] as Map?) ?? const {};
    final (from, to) = admin == solo ? (name, solo) : (solo, name);
    if (from != to && _use[from] != null) _use[to] ??= _use[from];
    if (from == to || people[from] == null || people[to] != null) return;
    await _change((doc) {
      final all = _sub(doc, 'people');
      all[to] = all[from];
    });
  }

  // ---------- old settings ----------

  /// First start with this file: takes the admin's key, provider, models and budget from his own settings.
  Future<void> takeOver(CoachStore own) async {
    if (!fresh || broken) return;
    final old = await own.readMap('settings');
    final keys = {
      for (final e in ((old['keys'] as Map?) ?? const {}).entries)
        if (providerModels.containsKey(e.key) && e.value is String && (e.value as String).trim().isNotEmpty)
          '${e.key}': (e.value as String).trim(),
    };
    await _change((doc) {
      if (providerModels.containsKey(old['provider'])) doc['provider'] = old['provider'];
      if (old['models'] is Map) doc['models'] = old['models'];
      if (old['tomanPerMillion'] is num) doc['tomanPerMillion'] = old['tomanPerMillion'];
      if (old['review'] is bool) doc['review'] = old['review'];
      // Until now a key from the environment was used first. It stays in use; the typed one is only kept.
      keys.forEach((p, k) => _sub(doc, env.of(p) == null && _sendable(k) ? 'keys' : 'unused')[p] = k);
      final currency = currencyOf('${doc['provider'] ?? provider}');
      final budget = old[currency == 'IRT' ? 'budgetToman' : 'budgetUsd'];
      if (budget is num && budget > 0) _sub(doc, 'people')[admin] = {'cap': budget.toDouble(), 'currency': currency};
    });
  }

  /// Removes copies of the shared keys from a person's own settings; they are safe in this file.
  /// Another key somebody stored there stays where it is, but nothing uses it.
  Future<bool> dropCopies(CoachStore store) async {
    bool copy(Object? p, Object? k) => k is String && (k.trim() == _typed('$p') || k.trim() == _typed('$p', 'unused') || k.trim() == env.of('$p'));
    final keys = (await store.readMap('settings'))['keys'];
    if (keys is! Map || !keys.entries.any((e) => copy(e.key, e.value))) return false;
    await store.update('settings', (doc) {
      final now = doc['keys'];
      if (now is! Map) return;
      now.removeWhere(copy);
      if (now.isEmpty) doc.remove('keys');
    });
    return true;
  }

  // ---------- what the app sees ----------

  /// Never a key, only whether one is set.
  Map<String, Object?> public({required bool forAdmin}) => {
        'provider': provider,
        'currency': currency,
        'models': {for (final t in CoachTask.all) t: model(t)},
        'tomanPerMillion': tomanPerMillion,
        'review': review,
        'labels': modelLabels,
        'providers': {
          for (final p in providerModels.keys)
            p: {
              'models': providerModels[p],
              'currency': currencyOf(p),
              'hasKey': keyOf(p) != null,
              'fromServer': forAdmin ? _typed(p) == null && env.of(p) != null : keyOf(p) != null,
              if (forAdmin && _typed(p, 'unused') != null) 'unusedKey': true,
            },
        },
      };
}

/// One person's place at the shared AI account.
class AiSeat {
  AiSeat(this.ai, this.name, {bool Function()? allowed}) : _allowed = allowed;

  final AiAccess ai;
  final String name;
  final bool Function()? _allowed;

  bool get isAdmin => name == ai.admin;

  PersonAi get person => ai.of(name);

  double? get cap => ai.capOf(name);

  /// Why a call to the model may not start now; null when it may. [spent] is this month's cost, running calls
  /// included, or null when it is not known because the list cannot be read.
  CoachError? refusal(double? spent) {
    if (!(_allowed?.call() ?? true)) return CoachError('blocked', 'دسترسی شما فعال نیست؛ با مدیر صحبت کنید.', status: 403);
    if (ai.broken) return CoachError('ai_file', 'تنظیمات هوش مصنوعی روی سرور خوانده نمی‌شود؛ به مدیر بگویید.', status: 503);
    if (!person.on) return CoachError('ai_off', 'هوش مصنوعی برای شما خاموش است. بقیه‌ی اپ مثل قبل کار می‌کند.', status: 403);
    final cap = this.cap;
    if (cap == null) {
      return CoachError(
          'no_cap',
          isAdmin
              ? 'اول در «مدیریت افراد» برای خودتان سقف ماهانه بگذارید.'
              : 'هوش مصنوعی برای شما هنوز روشن نشده؛ به مدیر بگویید سقف ماهانه را تعیین کند.',
          status: 412);
    }
    if (ai.keyOf(ai.provider) == null) {
      return CoachError(
          'no_key',
          isAdmin ? 'هنوز کلید هوش مصنوعی وارد نشده. آن را در تنظیمات مربی وارد کنید.' : 'هوش مصنوعی هنوز آماده نیست؛ به مدیر بگویید.',
          status: 412);
    }
    if (spent == null) {
      return CoachError(
          'usage_file',
          isAdmin
              ? 'فهرست مصرف شما خوانده نمی‌شود. در «مدیریت افراد» سقف خودتان را دوباره ذخیره کنید تا از نو شروع شود.'
              : 'مصرف این ماه شما روی سرور خوانده نمی‌شود؛ به مدیر بگویید سقف شما را دوباره ذخیره کند.',
          status: 503);
    }
    if (spent >= cap) {
      return CoachError('budget', 'سهم هوش مصنوعی این ماه تمام شد. برنامه و ثبت‌ها مثل قبل کار می‌کنند.', status: 402);
    }
    return null;
  }
}
