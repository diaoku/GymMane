import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// JSON documents of one person's coach, kept in `<dataDir>/coach/`.
class CoachStore {
  CoachStore(String dataDir) : dir = '$dataDir${Platform.pathSeparator}coach';

  final String dir;
  final Map<String, Object?> _cache = {};

  static const docs = {
    'memory', // CoachMemory
    'gyms', // list of gyms
    'checkins', // list of daily check-ins
    'health', // records: bp, rhr, blood tests, history
    'plans', // week plans and day adjustments
    'meals', // meal weeks
    'chat', // old single chat (moved into threads)
    'threads', // consultation conversations
    'reports', // weekly reports and posture reports
    'settings', // provider, models, budget
    'usage', // token usage per request
    'push', // web push subscriptions
    'habits', // smoking, caffeine, cravings, quit plan
  };

  Future<void> open() => Directory(dir).create(recursive: true);

  File _file(String name) => File('$dir${Platform.pathSeparator}$name.json');

  Future<Object?> read(String name) async {
    assert(docs.contains(name));
    if (_cache.containsKey(name)) return _cache[name];
    final f = _file(name);
    Object? value;
    if (await f.exists()) {
      try {
        value = jsonDecode(await f.readAsString());
      } catch (_) {
        value = null;
      }
    }
    _cache[name] = value;
    return value;
  }

  Future<Map<String, Object?>> readMap(String name) async {
    final v = await read(name);
    return v is Map<String, Object?> ? v : <String, Object?>{};
  }

  Future<List<Object?>> readList(String name) async {
    final v = await read(name);
    return v is List<Object?> ? v : <Object?>[];
  }

  Future<void> write(String name, Object? value) async {
    assert(docs.contains(name));
    final f = _file(name);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent(' ').convert(value), flush: true);
    await tmp.rename(f.path);
    _cache[name] = value;
  }

  /// Adds [item] to a list document, keeping at most [keep] newest entries.
  Future<void> append(String name, Map<String, Object?> item, {int keep = 2000}) async {
    final list = [...await readList(name), item];
    await write(name, list.length > keep ? list.sublist(list.length - keep) : list);
  }

  static final _random = Random.secure();

  static String newId() {
    final t = DateTime.now().toUtc().millisecondsSinceEpoch.toRadixString(36);
    final r = List.generate(4, (_) => _random.nextInt(36).toRadixString(36)).join();
    return '$t$r';
  }
}
