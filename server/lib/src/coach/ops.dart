import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../ai_access.dart' show CoachError;
import '../serial.dart';
import 'coach_store.dart';
import 'doc_patch.dart';

/// Marks what one change is written with. Doing it again gives the same record.
typedef Stamp = ({String id, String at});

/// Changes of the assistant in the coach documents: each one is made once, and can be taken back exactly.
///
/// The entry with the difference is written first, together with a fingerprint of the document as it will be, then
/// the document, then the entry is closed. After a crash the fingerprint tells which of the two happened.
///
/// `{id, i, op, hash, doc, at, state: new|done|undone, next, want, changes, kept}`
class Journal {
  Journal(this.store);

  final CoachStore store;
  final _one = Serial();

  /// Entries whose document is written although the entry could not be closed.
  final Set<String> _written = {};

  /// Entries whose difference is kept for an undo; from older ones only the name stays, so they are not made again.
  static const undoable = 200, remembered = 5000, _room = 2 * 1024 * 1024;

  static String _key(Map e) => '${e['id']}#${e['i']}';

  static String fingerprint(Object? doc) => sha256.convert(utf8.encode(jsonEncode(doc))).toString();

  Future<List<Map<String, Object?>>> _all() async =>
      [for (final e in await store.readList('ops')) if (e is Map<String, Object?>) e];

  Future<Map<String, Object?>?> _find(String gid, int index, String hash) async {
    final e = (await _all()).where((e) => e['id'] == gid && e['i'] == index).firstOrNull;
    if (e != null && e['hash'] != hash) throw CoachError('gid_used', 'این شماره برای تغییر دیگری استفاده شده.', status: 409);
    return e;
  }

  /// What [make] gave for this change, or null when it was never made.
  Future<Map<String, Object?>?> made(String gid, int index, String hash) => _one.run(() async {
        await _repair();
        final e = await _find(gid, index, hash);
        return e == null ? null : _result(e);
      });

  /// Runs [edit] on [doc] once for this [gid] and [index]. [hash] is the fingerprint of the request: the same name for
  /// something else is refused. A [whole] change is taken back completely or not at all. [guard], when given, must be [guardOf] the change as it was shown.
  Future<Map<String, Object?>> make(String gid, int index,
          {required String op,
          required String hash,
          required String doc,
          required void Function(Object doc, Stamp stamp) edit,
          String? guard,
          bool whole = false,
          DateTime? now}) =>
      _one.run(() async {
        await _repair();
        final known = await _find(gid, index, hash);
        if (known != null) return _result(known);
        final at = (now ?? DateTime.now()).toUtc().toIso8601String();
        final entry = <String, Object?>{'id': gid, 'i': index, 'op': op, 'hash': hash, 'doc': doc, 'at': at, 'state': 'new', if (whole) 'whole': true};
        await _turn(entry, 'done', (value) {
          final before = jsonDecode(jsonEncode(value)) as Object;
          edit(value, (id: '$gid.$index', at: at));
          final changes = diffDocs(before, value);
          if (guard != null && guard != _guard(changes)) throw const StaleChange();
          entry['changes'] = changes;
          return const [];
        });
        return _result(entry);
      });

  /// The fingerprint of what [edit] would change on [doc] now, for a card that is answered later.
  Future<String> guardOf(String doc, void Function(Object doc, Stamp stamp) edit) async {
    final Object before = CoachStore.isList(doc) ? await store.readList(doc) : await store.readMap(doc);
    final Object after = CoachStore.isList(doc) ? await store.readList(doc) : await store.readMap(doc);
    edit(after, (id: 'guard.0', at: DateTime.now().toUtc().toIso8601String()));
    return _guard(diffDocs(before, after));
  }

  /// What was there before counts; something new, or a counter somebody moved, is no reason to ask again.
  static String _guard(List<Map<String, Object?>> changes) => fingerprint([
        for (final c in changes)
          if (c.containsKey('b') && !const {'at', 'lastCig', 'cig', 'caffeine', 'alcohol', 'sugar', 'fastfood'}.contains((c['p'] as List).last))
            [c['p'], c['b']],
      ]).substring(0, 20);

  /// Takes a group back, or with [redo] makes it again. Values changed since stay and are named in `kept`; with
  /// [force] they follow too. The same request can be sent again.
  Future<List<Map<String, Object?>>> undo(String gid, {bool redo = false, bool force = false}) => _one.run(() async {
        await _repair();
        final entries = [for (final e in await _all()) if (e['id'] == gid) e]
          ..sort((a, b) => ((a['i'] as num) - (b['i'] as num)).toInt() * (redo ? 1 : -1));
        if (entries.isEmpty) throw CoachError('no_change', 'این تغییر پیدا نشد.', status: 404);
        final to = redo ? 'done' : 'undone';
        final open = [for (final e in entries) if (e['state'] != to || (force && (e['kept'] as List?)?.isNotEmpty == true)) e];
        if (open.any((e) => e['changes'] is! List)) {
          throw CoachError('too_old', 'این تغییر قدیمی است و دیگر برنمی‌گردد.', status: 410);
        }
        for (final e in open) {
          final again = e['state'] == to, only = {for (final n in (e['kept'] as List?) ?? const []) n};
          final changes = e['changes'] as List<Object?>;
          await _turn(
              e,
              to,
              (value) {
                final kept = applyDocs(value, [for (final (i, c) in changes.indexed) again && !only.contains(i) ? null : c],
                    back: !redo, force: force, again: again);
                if (e['whole'] == true && kept.isNotEmpty) throw const StaleChange();
                return kept;
              });
        }
        return [for (final e in entries) await _result(e)];
      });

  /// Moves [entry] to [next] together with its document. [change] edits the document and returns the changes that
  /// were left out. When it throws nothing is written.
  Future<void> _turn(Map<String, Object?> entry, String next, List<int> Function(Object value) change) async {
    final key = _key(entry);
    await store.edit('${entry['doc']}', (value) async {
      final kept = change(value);
      entry
        ..['next'] = next
        ..['want'] = fingerprint(value)
        ..['keeps'] = kept;
      await _put(entry);
    }, saved: () async {
      _written.add(key);
      _close(entry, reached: true);
      await _put(entry);
      _written.remove(key);
    });
  }

  /// The entry without its open end; null when nothing of it ever happened.
  static Map<String, Object?>? _close(Map<String, Object?> e, {required bool reached}) {
    if (reached) {
      e['state'] = e['next'];
      (e['keeps'] as List?)?.isNotEmpty == true ? e['kept'] = e['keeps'] : e.remove('kept');
    }
    e
      ..remove('next')
      ..remove('want')
      ..remove('keeps');
    return e['state'] == 'new' ? null : e;
  }

  Future<void> _put(Map<String, Object?> entry) => store.updateList('ops', (list) {
        final i = list.indexWhere((e) => e is Map && _key(e) == _key(entry));
        i < 0 ? list.add(entry) : list[i] = entry;
        return _trim(list);
      });

  static List<Object?> _trim(List<Object?> list) {
    var size = 0, count = 0;
    final out = <Object?>[];
    for (final e in list.reversed) {
      if (e is! Map) continue;
      if (e['next'] == null && e['changes'] != null && (++count > undoable || (size += jsonEncode(e['changes']).length) > _room) && count > 1) {
        out.add({...e}..remove('changes'));
      } else if (out.length < remembered || e['next'] != null) {
        out.add(e);
      }
    }
    return out.reversed.toList();
  }

  /// Closes what a crash or a full disk left open, by looking at the document.
  Future<void> repair() => _one.run(_repair);

  Future<void> _repair() async {
    final open = [for (final e in await _all()) if (e['next'] != null) e];
    if (open.isEmpty) return;
    final reached = {
      for (final e in open)
        if (_written.contains(_key(e)) || fingerprint(await store.read('${e['doc']}')) == e['want']) _key(e),
    };
    await store.updateList('ops', (list) => [
          for (final e in list)
            if (e is! Map<String, Object?> || e['next'] == null) e else ?_close(e, reached: reached.contains(_key(e))),
        ]);
    _written.removeAll({for (final e in open) _key(e)});
  }

  /// `done` or `undone` for a group; null when it was never made.
  Future<String?> stateOf(String gid) async => (await _all()).where((e) => e['id'] == gid).firstOrNull?['state'] as String?;

  Future<Map<String, Object?>> _result(Map<String, Object?> e) async {
    final kept = (e['kept'] as List?) ?? const [], changes = e['changes'];
    return {
      'gid': e['id'],
      'index': e['i'],
      'op': e['op'],
      'state': e['state'],
      'at': e['at'],
      // Only the name of the field: the values of a partner's answer would tell who is here.
      'kept': [
        if (changes is List)
          for (final n in kept)
            if (((changes[(n as num).toInt()] as Map)['p'] as List).whereType<String>().lastOrNull case final what?) what else '${e['doc']}',
      ],
    };
  }
}

/// The card is older than what it would change.
class StaleChange implements Exception {
  const StaleChange();
}
