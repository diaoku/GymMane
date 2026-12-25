import 'dart:async';

import '../serial.dart';
import 'coach_store.dart';

/// What the person may read about a failed job or message.
typedef PublicError = ({String code, String message});

/// Long AI jobs of one person: one after the other, each `jid` at most once, with their state in the document `jobs`.
///
/// `{id, kind, date, brief, at, state: waiting|running|done|failed, startedAt, endedAt, error, message}`. What a job made is
/// in the document `drafts` under the same id.
class JobRunner {
  JobRunner(this.store, this.describe);

  final CoachStore store;
  final Future<PublicError> Function(Object error, String kind) describe;

  final _one = Serial();
  final Map<String, ({Future<void> saved, Future<void> done})> _live = {};

  static const _zone = #coachJob;

  /// The job the running code belongs to: its AI calls are counted together.
  static String? get current => Zone.current[_zone] as String?;

  /// Completes when nothing is waiting or running.
  Future<void> get idle async {
    while (_live.isNotEmpty) {
      await Future.wait([for (final j in _live.values.toList()) j.done]);
    }
  }

  /// Puts [work] in the queue and returns at once, unless [jid] is known already: then nothing starts. With [keep] the
  /// result is stored as a draft.
  Future<void> start(String jid, String kind, Future<Map<String, Object?>> Function() work,
      {String date = '', String brief = '', bool keep = true}) async {
    final known = _live[jid];
    if (known != null) return known.saved;
    final saved = Completer<void>(), done = Completer<void>();
    // Before the first wait, so that two requests at once cannot both start it.
    _live[jid] = (saved: saved.future..ignore(), done: done.future);
    void end() {
      _live.remove(jid);
      done.complete();
    }

    try {
      var fresh = true;
      await store.updateList('jobs', (list) {
        fresh = !list.any((j) => j is Map && j['id'] == jid);
        if (!fresh) return list;
        list.add({
          'id': jid,
          'kind': kind,
          if (date.isNotEmpty) 'date': date,
          if (brief.isNotEmpty) 'brief': brief,
          'at': DateTime.now().toUtc().toIso8601String(),
          'state': 'waiting',
        });
        return list.length > 1000 ? [for (final (i, j) in list.indexed) if (i >= list.length - 1000 || _live.containsKey((j as Map)['id'])) j] : list;
      });
      saved.complete();
      if (!fresh) return end();
    } catch (e, st) {
      saved.completeError(e, st);
      end();
      rethrow;
    }
    unawaited(_one.run(() => _run(jid, kind, work, keep)).then((_) => end(), onError: (_) => end()));
  }

  /// Runs [work] in the same queue and waits for it. Its error comes back as it is.
  Future<Map<String, Object?>> now(String kind, Future<Map<String, Object?>> Function() work, {String date = ''}) async {
    final out = Completer<Map<String, Object?>>()..future.ignore();
    final jid = CoachStore.newId();
    await start(jid, kind, () async {
      try {
        final result = await work();
        out.complete(result);
        return result;
      } catch (e, st) {
        out.completeError(e, st);
        rethrow;
      }
    }, date: date, keep: false);
    await _live[jid]?.done; // its end is written down too
    return out.future;
  }

  Future<void> _run(String jid, String kind, Future<Map<String, Object?>> Function() work, bool keep) async {
    // Not being able to write the state is no reason to leave the caller of [now] waiting.
    await _set(jid, {'state': 'running', 'startedAt': DateTime.now().toUtc().toIso8601String()}).then((_) {}, onError: (_) {});
    Map<String, Object?> end;
    try {
      final result = await runZoned(work, zoneValues: {_zone: jid});
      if (keep) {
        await store.updateList('drafts', (list) => [
              ...list.length >= keepDrafts ? list.sublist(list.length - keepDrafts + 1) : list,
              {'id': jid, 'kind': kind, 'at': DateTime.now().toUtc().toIso8601String(), 'result': result},
            ]);
      }
      end = {'state': 'done'};
    } catch (e) {
      final error = await describe(e, kind);
      end = {'state': 'failed', 'error': error.code, 'message': error.message};
    }
    await _set(jid, {...end, 'endedAt': DateTime.now().toUtc().toIso8601String()});
  }

  static const keepDrafts = 30;

  Future<void> _set(String jid, Map<String, Object?> fields) => store.updateList('jobs', (list) => [
        for (final j in list) j is Map && j['id'] == jid ? {...j, ...fields} : j,
      ]);

  /// Jobs a stopped server left behind are over: the first call may have cost money, so nothing starts again by itself.
  Future<void> repair() async {
    bool left(Object? j) => j is Map && _open(j) && !_live.containsKey(j['id']);
    final list = [for (final j in await store.readList('jobs')) if (left(j)) j as Map];
    if (list.isEmpty) return;
    final ends = {for (final j in list) j['id']: await _leftEnd(j)};
    await store.updateList('jobs', (list) => [
          for (final j in list)
            if (left(j) && ends[(j as Map)['id']] != null) {...j, ...ends[j['id']]!} else j,
        ]);
  }

  /// How a job ended that nobody could write the end of. A stored draft is paid for and whole.
  Future<Map<String, Object?>> _leftEnd(Map j) async {
    if (await draft('${j['id']}') != null) return {'state': 'done'};
    final e = await describe(const Interrupted(), '${j['kind']}');
    return {'state': 'failed', 'error': e.code, 'message': e.message};
  }

  static bool _open(Map j) => j['state'] == 'waiting' || j['state'] == 'running';

  /// Oldest first. A job that is not running here is never shown as running, also when its end could not be written.
  Future<List<Map<String, Object?>>> list() async => [
        for (final j in await store.readList('jobs'))
          if (j is Map<String, Object?>)
            if (_open(j) && !_live.containsKey(j['id'])) {...j, ...await _leftEnd(j)} else j,
      ];

  Future<Map<String, Object?>?> find(String jid) async => (await list()).where((j) => j['id'] == jid).firstOrNull;

  Future<Map<String, Object?>?> draft(String jid) async =>
      (await store.readList('drafts')).whereType<Map<String, Object?>>().where((d) => d['id'] == jid).firstOrNull;
}

/// The server stopped while it was running.
class Interrupted implements Exception {
  const Interrupted();
}
