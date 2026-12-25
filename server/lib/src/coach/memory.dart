import 'coach_store.dart';

/// Categories of what the coach remembers. Order is the order shown to the model.
const memoryCategories = [
  'goal', // what each person is training for
  'injury', // pain, injuries, limitations
  'health', // conditions, medication, blood tests, blood pressure
  'posture', // posture findings and corrective focus
  'gym', // gym and equipment facts
  'food', // diet, dislikes, allergies, budget, habits
  'supplement',
  'habit', // smoking, caffeine, alcohol and other habits
  'schedule', // when and how long they train, sleep, work
  'preference', // exercises they like or hate, style of coaching
  'partner', // training together with the friend
  'progress', // milestones, stalls, what worked
  'other',
];

class MemoryFact {
  MemoryFact({required this.id, required this.cat, required this.text, required this.at, this.src = 'chat', this.pinned = false});

  final String id;
  String cat;
  String text;
  DateTime at;
  final String src;
  bool pinned;

  Map<String, Object?> toJson() =>
      {'id': id, 'cat': cat, 'text': text, 'at': at.toIso8601String(), 'src': src, if (pinned) 'pin': true};

  static MemoryFact? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = '${raw['text'] ?? ''}'.trim();
    if (text.isEmpty) return null;
    return MemoryFact(
      id: '${raw['id'] ?? CoachStore.newId()}',
      cat: memoryCategories.contains(raw['cat']) ? raw['cat'] as String : 'other',
      text: text,
      at: DateTime.tryParse('${raw['at']}') ?? DateTime.now().toUtc(),
      src: '${raw['src'] ?? 'chat'}',
      pinned: raw['pin'] == true,
    );
  }
}

class WeekSummary {
  WeekSummary(this.week, this.text);

  final String week;
  final String text;

  Map<String, Object?> toJson() => {'week': week, 'text': text};
}

/// What changed after applying a model's memory operations; shown to the user.
class MemoryChange {
  MemoryChange(this.kind, this.text);

  final String kind; // added, updated, removed, gym
  final String text;

  Map<String, Object?> toJson() => {'kind': kind, 'text': text};
}

class CoachMemory {
  CoachMemory({List<MemoryFact>? facts, List<WeekSummary>? weeks, Map<String, Object?>? profile})
      : facts = facts ?? [],
        weeks = weeks ?? [],
        profile = profile ?? {};

  final List<MemoryFact> facts;
  final List<WeekSummary> weeks;

  /// Fixed answers from the onboarding questionnaire (goals, experience, days per week...).
  final Map<String, Object?> profile;

  static const maxFacts = 400;
  static const maxWeeks = 26;

  Map<String, Object?> toJson() => {
        'profile': profile,
        'facts': [for (final f in facts) f.toJson()],
        'weeks': [for (final w in weeks) w.toJson()],
      };

  static CoachMemory fromJson(Map<String, Object?> j) => CoachMemory(
        profile: (j['profile'] as Map?)?.cast<String, Object?>() ?? {},
        facts: [for (final f in (j['facts'] as List?) ?? const []) ?MemoryFact.fromJson(f)],
        weeks: [
          for (final w in (j['weeks'] as List?) ?? const [])
            if (w is Map && w['week'] is String) WeekSummary(w['week'] as String, '${w['text'] ?? ''}'),
        ],
      );

  static Future<CoachMemory> load(CoachStore store) async => fromJson(await store.readMap('memory'));

  Future<void> save(CoachStore store) => store.write('memory', toJson());

  /// Changes the stored memory in one step, so edits made at the same time are all kept.
  static Future<CoachMemory> edit(CoachStore store, void Function(CoachMemory memory) change) async {
    late CoachMemory memory;
    await store.update('memory', (doc) {
      memory = fromJson(doc);
      change(memory);
      doc.addAll(memory.toJson());
    });
    return memory;
  }

  MemoryFact add(String cat, String text, {String src = 'chat', bool pinned = false, String? id}) {
    final clean = text.trim();
    final same = facts.where((f) => f.text == clean).firstOrNull;
    if (same != null) return same;
    final f = MemoryFact(
        id: id ?? CoachStore.newId(),
        cat: memoryCategories.contains(cat) ? cat : 'other',
        text: clean,
        at: DateTime.now().toUtc(),
        src: src,
        pinned: pinned);
    facts.add(f);
    if (facts.length > maxFacts) {
      final drop = facts.where((x) => !x.pinned).take(facts.length - maxFacts).toSet();
      facts.removeWhere(drop.contains);
    }
    return f;
  }

  void putWeek(String week, String text) {
    weeks.removeWhere((w) => w.week == week);
    weeks.add(WeekSummary(week, text));
    weeks.sort((a, b) => a.week.compareTo(b.week));
    if (weeks.length > maxWeeks) weeks.removeRange(0, weeks.length - maxWeeks);
  }

  /// Applies `{"add":[{cat,text}], "update":[{id,text}], "remove":[id]}` from the model.
  List<MemoryChange> apply(Object? ops, {String src = 'chat'}) {
    final out = <MemoryChange>[];
    if (ops is! Map) return out;
    for (final a in (ops['add'] as List?) ?? const []) {
      if (a is! Map) continue;
      final text = '${a['text'] ?? ''}'.trim();
      if (text.isEmpty) continue;
      final f = add('${a['cat'] ?? 'other'}', text, src: src);
      out.add(MemoryChange('added', f.text));
    }
    for (final u in (ops['update'] as List?) ?? const []) {
      if (u is! Map) continue;
      final f = facts.where((x) => x.id == u['id']).firstOrNull;
      final text = '${u['text'] ?? ''}'.trim();
      if (f == null || text.isEmpty) continue;
      f
        ..text = text
        ..at = DateTime.now().toUtc();
      out.add(MemoryChange('updated', text));
    }
    for (final id in (ops['remove'] as List?) ?? const []) {
      final f = facts.where((x) => x.id == id && !x.pinned).firstOrNull;
      if (f == null) continue;
      facts.remove(f);
      out.add(MemoryChange('removed', f.text));
    }
    return out;
  }

  /// Text block given to the model on every call. Stable between calls so it is cached.
  String render() {
    final out = StringBuffer('# Coach memory (everything you know about this athlete)\n');
    if (profile.isNotEmpty) {
      out.writeln('\n## Questionnaire');
      profile.forEach((k, v) => out.writeln('- $k: $v'));
    }
    for (final cat in memoryCategories) {
      final list = facts.where((f) => f.cat == cat).toList()..sort((a, b) => a.at.compareTo(b.at));
      if (list.isEmpty) continue;
      out.writeln('\n## $cat');
      for (final f in list) {
        out.writeln('- [${f.id}] ${f.text} (${f.at.toIso8601String().substring(0, 10)}${f.pinned ? ', pinned' : ''})');
      }
    }
    if (weeks.isNotEmpty) {
      out.writeln('\n## Past weeks');
      for (final w in weeks) {
        out.writeln('- week of ${w.week}: ${w.text}');
      }
    }
    return out.toString().trim();
  }
}

class Gym {
  Gym({required this.id, required this.name, List<String>? missing, this.notes = '', List<String>? extra, this.kind = 'gym'})
      : missing = missing ?? [],
        extra = extra ?? [];

  final String id;
  String name;

  /// gym: a full gym except [missing]. home / travel: only what is listed in [extra] (plus bodyweight).
  String kind;

  /// Equipment this gym does NOT have (the default assumption is a full gym).
  final List<String> missing;

  /// Unusual equipment worth knowing about.
  final List<String> extra;
  String notes;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'kind': kind, 'missing': missing, 'extra': extra, 'notes': notes};

  static Gym? fromJson(Object? raw) {
    if (raw is! Map || '${raw['name'] ?? ''}'.trim().isEmpty) return null;
    List<String> list(Object? v) => [for (final x in (v as List?) ?? const []) if ('$x'.trim().isNotEmpty) '$x'.trim()];
    return Gym(
      id: '${raw['id'] ?? CoachStore.newId()}',
      name: '${raw['name']}'.trim(),
      missing: list(raw['missing']),
      extra: list(raw['extra']),
      notes: '${raw['notes'] ?? ''}',
      kind: const {'gym', 'home', 'travel'}.contains(raw['kind']) ? raw['kind'] as String : 'gym',
    );
  }

  static Future<List<Gym>> load(CoachStore store) async =>
      [for (final g in await store.readList('gyms')) ?Gym.fromJson(g)];

  static Future<void> save(CoachStore store, List<Gym> gyms) => store.write('gyms', [for (final g in gyms) g.toJson()]);

  static Future<void> edit(CoachStore store, void Function(List<Gym> gyms) change) => store.updateList('gyms', (list) {
        final gyms = [for (final g in list) ?fromJson(g)];
        change(gyms);
        return [for (final g in gyms) g.toJson()];
      });

  static String render(List<Gym> gyms, String? todayId) {
    if (gyms.isEmpty) return '# Gyms\nNo gym saved yet: assume a fully equipped commercial gym.';
    final out = StringBuffer('# Training places (a gym is fully equipped unless something is listed as missing; '
        'home and travel places have ONLY bodyweight plus the listed equipment)\n');
    for (final g in gyms) {
      final label = switch (g.kind) { 'home' => 'HOME', 'travel' => 'TRAVEL', _ => 'GYM' };
      final gear = g.kind == 'gym'
          ? '${g.missing.isEmpty ? '' : ' · missing: ${g.missing.join(', ')}'}'
              '${g.extra.isEmpty ? '' : ' · also has: ${g.extra.join(', ')}'}'
          : ' · has only: ${g.extra.isEmpty ? 'bodyweight' : 'bodyweight, ${g.extra.join(', ')}'}';
      out.writeln('- $label ${g.name} [${g.id}]${g.id == todayId ? ' ← TODAY' : ''}$gear'
          '${g.notes.isEmpty ? '' : ' · ${g.notes}'}');
    }
    return out.toString().trim();
  }

  /// Applies `[{name, missing_add, missing_remove, extra_add, note}]` from the model.
  static List<MemoryChange> apply(List<Gym> gyms, Object? ops) {
    final out = <MemoryChange>[];
    if (ops is! List) return out;
    List<Object?> list(Object? v) => v is List ? v : const [];
    for (final o in ops) {
      if (o is! Map) continue;
      final name = '${o['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      var g = gyms.where((x) => x.name.toLowerCase() == name.toLowerCase() || x.id == o['id']).firstOrNull;
      if (g == null) {
        g = Gym(id: CoachStore.newId(), name: name);
        gyms.add(g);
      }
      if (const {'gym', 'home', 'travel'}.contains(o['kind'])) g.kind = o['kind'] as String;
      for (final m in list(o['missing_add'])) {
        if (!g.missing.contains('$m')) g.missing.add('$m');
      }
      for (final m in list(o['missing_remove'])) {
        g.missing.remove('$m');
      }
      for (final m in list(o['extra_add'])) {
        if (!g.extra.contains('$m')) g.extra.add('$m');
      }
      final note = '${o['note'] ?? ''}'.trim();
      if (note.isNotEmpty && !g.notes.contains(note)) g.notes = g.notes.isEmpty ? note : '${g.notes} · $note';
      out.add(MemoryChange('gym', g.name));
    }
    return out;
  }
}
