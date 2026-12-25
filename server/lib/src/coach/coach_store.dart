import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../serial.dart';

/// JSON documents of one person's coach, kept in `<dataDir>/coach/`.
class CoachStore {
  CoachStore(String dataDir) : dir = '$dataDir${Platform.pathSeparator}coach';

  final String dir;
  final Map<String, Object?> _cache = {};
  final Map<String, Serial> _queues = {};
  final Set<String> _damaged = {};

  static const _lists = {'gyms', 'checkins', 'chat', 'usage', 'proposals', 'ops', 'jobs', 'drafts', 'expectations'};

  static bool isList(String name) => _lists.contains(name);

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
    'settings', // personal choices and what is shared (Sharing); key, model and cap live in AiAccess
    'usage', // tokens and cost per request, reserved ones included
    'push', // web push subscriptions
    'proposals', // questions with a yes or no, see Calories
    'habits', // smoking, caffeine, cravings, quit plan
    'ops', // journal of the assistant's changes, for doing them once and for undo (Journal)
    'jobs', // long AI jobs and their state (JobRunner)
    'drafts', // what those jobs made, until and after it is used
    'expectations', // what the coach expected when it made a plan
  };

  Future<void> open() => Directory(dir).create(recursive: true);

  File _file(String name) => File('$dir${Platform.pathSeparator}$name.json');

  /// The document as it is now. The caller gets its own copy: changing it changes nothing here, only
  /// [update], [updateList], [append] and [write] do.
  Future<Object?> read(String name) async {
    assert(docs.contains(name));
    if (!_cache.containsKey(name)) await _queue(name).run(() => _load(name));
    return _copy(_cache[name]);
  }

  Future<Map<String, Object?>> readMap(String name) async => _map(await read(name));

  Future<List<Object?>> readList(String name) async => _list(await read(name));

  /// The file of [name] was there but could not be understood when it was read, so the document looks empty.
  /// False again after the next write, which first puts the file aside.
  bool damaged(String name) => _damaged.contains(name);

  Future<void> write(String name, Object? value) {
    assert(docs.contains(name));
    return _queue(name).run(() async {
      await _load(name);
      await _save(name, value);
    });
  }

  /// Reads, changes and writes a map document in one step, so changes made at the same time are all kept.
  /// [change] edits the map it gets; when it throws, nothing is written. It must not write the same document.
  /// Never wait for the AI in here: read again and add the result instead.
  Future<Map<String, Object?>> update(String name, FutureOr<void> Function(Map<String, Object?> doc) change) {
    assert(docs.contains(name));
    return _queue(name).run(() async {
      final doc = _map(_copy(await _load(name)));
      await change(doc);
      await _save(name, doc);
      return _map(_copy(_cache[name]));
    });
  }

  /// [update] for a document of either shape: [change] gets a map or a list and edits it. [saved] runs after the
  /// write, before the next one.
  Future<void> edit(String name, FutureOr<void> Function(Object doc) change, {required Future<void> Function() saved}) {
    assert(docs.contains(name));
    return _queue(name).run(() async {
      final now = _copy(await _load(name));
      final Object doc = isList(name) ? _list(now) : _map(now);
      await change(doc);
      await _save(name, doc);
      await saved();
    });
  }

  /// [update] for a list document: [change] returns the new list. [saved] runs after the write, before the next one.
  Future<List<Object?>> updateList(String name, FutureOr<List<Object?>> Function(List<Object?> list) change,
      {Future<void> Function(List<Object?> list)? saved}) {
    assert(docs.contains(name));
    return _queue(name).run(() async {
      await _save(name, await change(_list(_copy(await _load(name)))));
      final now = _list(_copy(_cache[name]));
      await saved?.call(now);
      return now;
    });
  }

  /// Adds [item] to a list document, keeping at most [keep] newest entries.
  Future<void> append(String name, Map<String, Object?> item, {int keep = 2000}) => updateList(name, (list) {
        list.add(item);
        return list.length > keep ? list.sublist(list.length - keep) : list;
      });

  Serial _queue(String name) => _queues[name] ??= Serial();

  Future<Object?> _load(String name) async {
    if (_cache.containsKey(name)) return _cache[name];
    final f = _file(name);
    Object? value;
    if (await f.exists()) {
      // An error of the disk goes to the caller: the file itself may be fine.
      final bytes = await f.readAsBytes();
      try {
        value = jsonDecode(utf8.decode(bytes));
        if (value != null && (_lists.contains(name) ? value is! List : value is! Map)) throw const FormatException('shape');
      } on FormatException {
        value = null;
        _damaged.add(name);
      }
    }
    return _cache[name] = value;
  }

  Future<void> _save(String name, Object? value) async {
    final text = const JsonEncoder.withIndent(' ').convert(value);
    final copy = _copy(value);
    if (_damaged.contains(name)) {
      final f = _file(name);
      if (await f.exists()) await f.copy('${f.path}.broken-${DateTime.now().millisecondsSinceEpoch}');
    }
    await writeWhole(_file(name), text);
    _damaged.remove(name);
    _cache[name] = copy;
  }

  static Map<String, Object?> _map(Object? v) => v is Map<String, Object?> ? v : <String, Object?>{};

  static List<Object?> _list(Object? v) => v is List<Object?> ? v : <Object?>[];

  static Object? _copy(Object? v) => switch (v) {
        Map() => <String, Object?>{for (final e in v.entries) '${e.key}': _copy(e.value)},
        List() => <Object?>[for (final x in v) _copy(x)],
        _ => v,
      };

  static final _random = Random.secure();

  static String newId() {
    final t = DateTime.now().toUtc().millisecondsSinceEpoch.toRadixString(36);
    final r = List.generate(4, (_) => _random.nextInt(36).toRadixString(36)).join();
    return '$t$r';
  }
}
