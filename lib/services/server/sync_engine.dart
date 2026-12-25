import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'phone_store.dart';
import 'state_merge.dart';
import 'transport.dart';

typedef SendRequest = Future<Reply> Function(String method, String path,
    {Uint8List? body, Map<String, String> headers, Duration? timeout});

/// Gives the app a newer state. Returns false when it cannot take it now, for example during a workout.
typedef TakeState = bool Function(String text, {required bool conflict, required bool fromPhone});

/// Keeps the state on the phone first and brings it to the server when it can be reached.
///
/// Three texts matter: [current], what this phone has; the base, the last text both this phone and the server had;
/// and the text the app itself holds, which is behind [current] while a merge waits for the end of a workout.
class SyncEngine extends ChangeNotifier {
  SyncEngine({
    required this.disk,
    required this.send,
    this.fromServer = false,
    this.goSignIn,
    this.fileUrl,
    this.backoff = const Duration(seconds: 2),
    String? tab,
  }) : _tab = tab ?? '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 30).toRadixString(36)}';

  final PhoneStore disk;
  final SendRequest send;

  /// The page itself says that it came from a GymMane server.
  final bool fromServer;
  final void Function()? goSignIn;
  final String Function(String name, Uint8List bytes)? fileUrl;
  final Duration backoff;

  /// Each open page writes its own copy, so two pages never overwrite each other. Every write has a new number:
  /// another page then only ever drops the text it has read, not a newer one.
  final String _tab;
  int _writeNo = 0;
  final Map<String, String> _ownKeys = {};

  TakeState? onRemote;

  /// Makes the app hand over changes it still holds back.
  void Function()? onFlush;

  /// The server has everything of the old state given to [open]: it must not be read again, because records deleted
  /// after this would come back with it.
  void Function()? onLegacySent;

  bool available = false;
  bool online = true;
  bool needsSignIn = false;
  bool phoneSaveFailed = false;

  /// The server took the request but will not store this state (too large, for example).
  bool refused = false;
  DateTime? savedAt;
  DateTime? changedAt;
  int unsentChanges = 0;

  String? _mine;
  String? _base;
  int? _rev;
  String? _handed;
  String? _loaded;
  String? _app;
  String? _echo;

  /// The workout in [_mine] is open in this app, not only copied from another device.
  bool _ownLive = false;

  /// This app's open workout as it was last settled with the server; null means as in the base.
  String? _liveDone;

  /// A [_mine] that differs from the base only by this app's open workout, which the server had before. Sending it
  /// again and again would make two devices with an open workout answer each other for ever.
  String? _quiet;
  Map<String, Object?> _extras = const {};

  /// The app's own text and the text it was given, when it cannot write everything that was in there.
  (Map<String, dynamic>, Map<String, dynamic>)? _gap;
  bool _inStep = true;
  bool _unsent = false;
  bool _served = false;
  bool _noServer = false;
  bool _met = false;
  bool _sending = false;
  bool _checking = false;
  bool _flushing = false;
  bool _closed = false;
  bool _offerConflict = false;
  bool _offerFromPhone = false;

  final Set<String> _sent = {};
  final Set<String> _dirty = {};
  final Set<String> _drop = {};
  Future<void>? _writing;
  Timer? _again;
  Completer<void>? _pause;
  Future<void> _turn = Future.value();

  String? get current => _mine;

  int get rev => _rev ?? 0;

  bool get unsent => _unsent;

  bool get offline => available && !online;

  int get unsentFiles => _files.length;

  // ---- opening ----

  /// Reads what this phone kept. [legacy] is the state saved by versions that had no copy per page.
  Future<void> open({String? legacy}) async {
    Map<String, String> all;
    try {
      all = await disk.readAll().timeout(_patience);
    } catch (e) {
      debugPrint('SyncEngine.open: $e');
      all = {};
      phoneSaveFailed = true;
    }
    _served = all.containsKey('served') || all.containsKey('served~spare');
    final bases = <int, String>{};
    final ownBase = <String, String>{};
    final baseKeys = <String, String>{};
    final found = <String, _Copy>{};
    for (final e in all.entries) {
      final cut = e.key.indexOf(':');
      if (cut < 0) continue;
      final kind = e.key.substring(0, cut);
      final (tab, no) = _tabOf(e.key.substring(cut + 1));
      if (kind == 'gone') {
        try {
          _goneFiles.addAll((jsonDecode(e.value) as List).cast<String>());
        } catch (_) {}
      }
      if (kind == 'sent') _sent.addAll(e.value.split('\n').where((h) => h.isNotEmpty));
      if (kind == 'base') {
        baseKeys[e.key] = tab;
        final c = _Copy.read(e.value);
        if (c == null) continue;
        ownBase[tab] = c.text;
        if (c.rev != null) bases[c.rev!] = c.text;
        continue;
      }
      if (kind == 'copy') {
        final c = _Copy.read(e.value);
        // A damaged text must not count as an empty state: that would empty the server too.
        if (c == null || _decode(c.text) == null) {
          debugPrint('SyncEngine.open: damaged ${e.key}');
          continue;
        }
        c
          ..tab = tab
          ..no = no;
        // Left behind when the storage was full: the page's newer text says it all.
        if (found[tab] case final other? when other.no > no) {
          _drop.add(e.key);
          continue;
        }
        found[tab] = c;
      }
      _drop.add(e.key);
    }
    // The page of a copy may still be open and write again, with the same base.
    baseKeys.forEach((key, tab) {
      if (!found.containsKey(tab)) _drop.add(key);
    });
    final copies = found.values.toList();
    for (final c in copies) {
      c.base = c.rev != null ? bases[c.rev] : ownBase[c.tab];
    }
    copies.sort((a, b) => a.rev != b.rev ? (a.rev ?? -1).compareTo(b.rev ?? -1) : a.at.compareTo(b.at));
    _Copy? now;
    for (final c in copies) {
      if (now == null || now.text == now.base) {
        now = c;
        continue;
      }
      if (c.live) now.live = true;
      if (c.text == now.text && c.rev == now.rev) continue;
      final mine = _decode(now.text), other = _decode(c.text);
      if (mine == null || other == null) {
        if (other != null) now = c;
        continue;
      }
      final merged = mergeState(_decode(now.base), mine, other, preferMine: now.at > c.at);
      now = _Copy(jsonEncode(merged), max(now.at, c.at), c.rev, now.changes + c.changes, c.savedAt, live: now.live)
        ..base = c.base;
    }
    bases.removeWhere((_, text) => now == null && _decode(text) == null);
    if (now == null && bases.isNotEmpty) {
      final last = bases.keys.reduce(max);
      now = _Copy(bases[last]!, 0, last, 0, null)..base = bases[last];
    }
    if (now != null) {
      _mine = now.text;
      _base = now.base;
      _rev = now.base == null ? null : now.rev;
      changedAt = DateTime.fromMillisecondsSinceEpoch(now.at);
      savedAt = now.savedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(now.savedAt!);
      unsentChanges = now.changes;
      _ownLive = now.live;
    } else if (legacy != null && _decode(legacy)?.isNotEmpty == true) {
      _mine = legacy;
      _ownLive = true;
      changedAt = DateTime.now();
    }
    // The old copies go away together with the first write of this page.
    if (_mine != null) _dirty.add('copy');
    if (_base != null) _dirty.add('base');
    if (_goneFiles.isNotEmpty) _dirty.add('gone');
    if (_sent.isNotEmpty) _dirty.add('sent');
    _weigh();
    if (copies.length > 1 || (now == null && _mine != null)) unawaited(_save());
    final files = _openFiles();
    if (!phoneSaveFailed) await files;
  }

  /// How long the browser's database may take before the app goes on without it.
  static const _patience = Duration(seconds: 8);

  /// The page and the number of a write: `tab.7`, and `tab.7~spare` for one kept in the small storage.
  static (String, int) _tabOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return (name, 0);
    return (name.substring(0, dot), int.tryParse(name.substring(dot + 1).split('~').first) ?? 0);
  }

  static Map<String, dynamic>? _decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      final v = jsonDecode(text);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  /// The state the app starts from.
  String? takeStart() {
    _handed = _mine;
    return _mine;
  }

  /// The app has loaded the text it was given. [echo] is how it writes that text back: saving exactly this again is
  /// no change, and keys it does not know are kept for it.
  void adopted(String echo, Map<String, dynamic> data) {
    final given = _handed;
    _echo = echo;
    final all = _decode(given) ?? const <String, dynamic>{};
    _extras = {
      for (final e in all.entries)
        if (!data.containsKey(e.key) && !liveKeys.contains(e.key)) e.key: e.value,
    };
    _loaded = given;
    _app = given;
    _gap = null;
    if (given != null && given != echo) {
      final own = _decode(echo);
      if (own != null && !sameJson(keepUnknown(own, own, all), {..._extras, ...own})) _gap = (own, all);
    }
    _ownLive = data['live'] != null;
    _inStep = given == _mine;
    if (given == null && _base == null) {
      // A new phone: what it starts with is no choice of the user, so the server's values win over it.
      _base = echo;
      _rev = null;
      _dirty.add('base');
      _weigh();
    }
  }

  // ---- changes of the app ----

  /// Takes the app's state. It is in [current] when this returns, and on its way to the phone's storage.
  void save(String text, Iterable<String> keys) {
    if (_closed) return;
    if (text == _echo && _loaded == null && _mine == null) return;
    final full = text == _echo && _loaded != null ? _loaded! : _complete(text, keys);
    if (full == _app && _mine != null) return;
    final before = _app;
    _ownLive = keys.contains('live');
    _app = full;
    if (_inStep || _mine == null) {
      _mine = full;
      _inStep = true;
    } else {
      _rebase(before, full);
    }
    changedAt = DateTime.now();
    unsentChanges++;
    refused = false;
    _dirty.add('copy');
    final wasUnsent = _unsent;
    _weigh();
    // Another page may have cleared away the base, taking this page for a closed one.
    if (_unsent && !wasUnsent && _base != null) _dirty.add('base');
    if (!_unsent) unsentChanges = 0;
    unawaited(_save());
    if (!_flushing) unawaited(_sendAll());
    _tell();
  }

  /// The app is still on an older text: its new changes go on top of the merged one.
  void _rebase(String? before, String full) {
    final next = _decode(full), merged = _decode(_mine);
    if (next == null) return;
    if (merged == null) {
      _mine = full;
      return;
    }
    _mine = jsonEncode(mergeState(_decode(before ?? _echo), next, merged, preferMine: true));
  }

  String _complete(String text, Iterable<String> keys) {
    final gap = _gap, now = gap == null ? null : _decode(text);
    return now == null ? _withExtras(text, keys) : jsonEncode(keepUnknown(gap!.$1, now, gap.$2));
  }

  String _withExtras(String text, Iterable<String> keys) {
    if (_extras.isEmpty || !text.endsWith('}')) return text;
    final known = keys.toSet();
    final more = [
      for (final e in _extras.entries)
        if (!known.contains(e.key)) '${jsonEncode(e.key)}:${jsonEncode(e.value)}',
    ];
    if (more.isEmpty) return text;
    final head = text.substring(0, text.length - 1);
    return '$head${head.trimRight().endsWith('{') ? '' : ','}${more.join(',')}}';
  }

  void _weigh() => _unsent = _mine != null && _mine != _base && _mine != _quiet;

  /// The page is being left: hands everything to the browser at once.
  void leaving() {
    if (_closed) return;
    _flushApp();
    unawaited(_writeOnce());
    unawaited(_sendAll());
  }

  void _flushApp() {
    if (_flushing) return;
    _flushing = true;
    try {
      onFlush?.call();
    } catch (e) {
      debugPrint('SyncEngine.flush: $e');
    } finally {
      _flushing = false;
    }
  }

  // ---- the phone's storage ----

  /// Returns when everything known now is kept, or could not be.
  Future<void> _save() => _writing ??= _writeAll().whenComplete(() => _writing = null);

  Future<void> _writeAll() async {
    while (_dirty.isNotEmpty && !_closed) {
      if (!await _writeOnce()) break;
    }
  }

  /// One write at a time carries the newest texts, so a burst of changes costs few writes.
  Future<bool> _writeOnce() async {
    if (_dirty.isEmpty || _closed) return true;
    final kinds = {..._dirty};
    String key(String kind) {
      if (_ownKeys[kind] case final old?) _drop.add(old);
      return _ownKeys[kind] = '$kind:$_tab.$_writeNo';
    }

    _writeNo++;
    if (kinds.contains('base') && _base == null) {
      if (_ownKeys.remove('base') case final old?) _drop.add(old);
    }
    // The copy goes before the base: a base newer than its copy would look like deletions.
    final put = <String, String>{
      if (kinds.contains('copy') && _mine != null)
        key('copy'): _Copy(_mine!, changedAt?.millisecondsSinceEpoch ?? 0, _rev, unsentChanges,
                savedAt?.millisecondsSinceEpoch, live: _ownLive)
            .write(),
      if (kinds.contains('base') && _base != null) key('base'): _Copy(_base!, 0, _rev, 0, null).write(),
      if (kinds.contains('sent')) key('sent'): _sent.join('\n'),
      if (kinds.contains('gone')) key('gone'): jsonEncode(_goneFiles.toList()),
      if (kinds.contains('served')) 'served': '1',
    };
    final drop = {..._drop};
    _dirty.clear();
    _drop.clear();
    try {
      await disk.write(put, drop);
      if (phoneSaveFailed) {
        phoneSaveFailed = false;
        _tell();
      }
      return true;
    } catch (e) {
      debugPrint('SyncEngine.write: $e');
      _dirty.addAll(kinds);
      _drop.addAll(drop);
      if (!phoneSaveFailed) {
        phoneSaveFailed = true;
        _tell();
      }
      _again ??= Timer(backoff * 5, () {
        _again = null;
        unawaited(_save());
      });
      return false;
    }
  }

  // ---- the server ----

  static const _short = Duration(seconds: 15);
  static const _long = Duration(minutes: 2);

  Future<T> _alone<T>(Future<T> Function() job) {
    final result = _turn.then((_) => job());
    _turn = result.then((_) {}, onError: (_) {});
    return result;
  }

  static Map<String, dynamic>? _json(Reply r) {
    if (!r.ok || r.bytes == null) return null;
    try {
      final v = jsonDecode(utf8.decode(r.bytes!));
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  static int? _revOf(Reply r) => switch (_json(r)?['rev']) { final num v => v.toInt(), _ => null };

  /// First contact. With a copy on the phone it does not keep the app waiting.
  Future<void> connect() async {
    if (fromServer || _served) available = true;
    final hello = _alone(_hello).catchError((Object e) => debugPrint('SyncEngine.connect: $e'));
    await hello.timeout(_mine != null ? const Duration(seconds: 3) : const Duration(seconds: 30), onTimeout: () {});
  }

  Future<void> _hello() async {
    if (_met || _closed) return;
    if (_base != null && _rev != null) {
      final r = await send('GET', 'api/rev', timeout: _short);
      if (r.status == 401) return signInNeeded();
      final now = _revOf(r);
      if (now != null && now == _rev) return _meet();
    }
    await _pull();
  }

  void _meet() {
    _met = true;
    if (!_served) {
      _served = true;
      _dirty.add('served');
      unawaited(_save());
    }
    available = true;
    needsSignIn = false;
    _setOnline(true);
    _tell();
    _legacyDone();
    if (_unsent) unawaited(_sendAll());
    unawaited(sendFiles());
  }

  void _legacyDone() {
    if (_unsent || !_met) return;
    onLegacySent?.call();
    onLegacySent = null;
  }

  void _setOnline(bool v) {
    if (online == v) return;
    online = v;
    _tell();
  }

  void _unreachable(Reply r) {
    if (_served || fromServer) {
      available = true;
      _setOnline(false);
    } else if (r.status != 0 && r.status < 500) {
      _noServer = true;
    }
  }

  /// The server no longer knows this person: keeps everything on the phone, then opens the sign-in page.
  Future<void> signInNeeded() async {
    if (needsSignIn) return;
    available = true;
    needsSignIn = true;
    _tell();
    _flushApp();
    // Written again even when it was before: a sign-out in another page may have cleared the phone.
    if (_mine != _base) _dirty.addAll({'copy', if (_base != null) 'base'});
    var kept = true;
    await _save().timeout(const Duration(seconds: 5), onTimeout: () => kept = false);
    // Leaving the page would lose what the phone could not keep. The next check goes on after a sign-in elsewhere.
    if ((phoneSaveFailed || !kept) && _unsent) return;
    goSignIn?.call();
  }

  /// Reads the server's state and merges it in. False when that did not work.
  Future<bool> _pull({bool conflict = false}) async {
    final r = await send('GET', 'api/state', timeout: _long);
    if (r.status == 401) {
      await signInNeeded();
      return false;
    }
    final rev = int.tryParse(r.headers['x-gymmane-rev'] ?? '');
    if (r.status == 204 && rev != null) {
      // The server has nothing: all of this phone goes there.
      _base = null;
      _rev = rev;
      _dirty.addAll(const {'copy', 'base'});
      _weigh();
      _meet();
      return true;
    }
    if (_json(r) == null || !(r.headers['content-type'] ?? '').contains('json')) {
      _unreachable(r);
      return false;
    }
    _receive(utf8.decode(r.bytes!), rev ?? _rev ?? 1,
        conflict: conflict, fromPhone: r.headers['x-gymmane-source'] == 'phone');
    _meet();
    return true;
  }

  /// No waiting in here: a change of the app must not slip in between the merge and the base.
  void _receive(String theirs, int rev, {required bool conflict, required bool fromPhone}) {
    _flushApp();
    final base = _base, mine = _mine;
    if (_sent.contains(_hash(theirs))) {
      // Our own text arrived although its answer got lost.
    } else {
      // A lower number than ours: the server was put back to an older copy. Nothing missing there was deleted.
      final older = _rev != null && rev < _rev!;
      if (mine == null || (!_unsent && !older && !_ownLive)) {
        _mine = theirs;
      } else {
        final t = _decode(theirs)!;
        var m = _decode(mine) ?? t, b = _decode(base);
        final before = _live(b);
        if (!_ownLive) {
          m = _noLive(m);
          b = b == null ? null : _noLive(b);
        }
        final merged = mergeState(older ? null : b, m, t, preferMine: base != null);
        _mine = sameJson(merged, t) ? theirs : (_ownLive && sameJson(merged, m) ? mine : jsonEncode(merged));
        final live = _live(merged);
        if (_ownLive && live == (_liveDone ?? before) && sameJson(_noLive(merged), _noLive(t))) {
          _quiet = _mine;
          _liveDone = live;
        }
      }
    }
    if (_mine != mine) {
      _offerConflict = conflict;
      _offerFromPhone = fromPhone;
    }
    _base = theirs;
    _rev = rev;
    _sent.clear();
    _dirty.addAll(const {'copy', 'base', 'sent'});
    _weigh();
    if (!_unsent) {
      unsentChanges = 0;
      savedAt = DateTime.now();
    }
    unawaited(_save());
    offer();
    _tell();
  }

  static String _live(Map<String, dynamic>? s) => jsonEncode({for (final k in liveKeys) k: s?[k]});

  static Map<String, dynamic> _noLive(Map<String, dynamic> s) => {
        for (final e in s.entries)
          if (!liveKeys.contains(e.key)) e.key: e.value,
      };

  void deliver() {
    _flushApp();
    offer();
  }

  /// Gives the merged state to the app, or leaves it for later.
  void offer() {
    if (_mine == _app) {
      _inStep = true;
      return;
    }
    _inStep = false;
    final take = onRemote;
    if (take == null || _mine == null) return;
    _handed = _mine;
    if (!take(_mine!, conflict: _offerConflict, fromPhone: _offerFromPhone)) return;
    if (_app != _handed) {
      _app = _loaded = _handed;
      _echo = null;
      _gap = null;
      _extras = const {};
      _inStep = _app == _mine;
    }
  }

  static String _hash(String text) {
    var h = 0x811c9dc5;
    for (var i = 0; i < text.length; i++) {
      h ^= text.codeUnitAt(i);
      h = ((h & 0xffff) * 0x01000193 + ((((h >>> 16) * 0x01000193) & 0xffff) << 16)) & 0xffffffff;
    }
    return '${text.length}.$h';
  }

  /// Sends until the server has everything. One run at a time.
  Future<void> _sendAll() async {
    if (_sending || !available || !_met) return;
    _sending = true;
    var wait = 1;
    try {
      while (_unsent && !needsSignIn && !refused && !_closed) {
        if (await _alone(_sendOnce)) {
          wait = 1;
          continue;
        }
        if (needsSignIn || refused) break;
        _pause = Completer<void>();
        final timer = Timer(backoff * wait, () => _pause?.complete());
        await _pause!.future;
        timer.cancel();
        _pause = null;
        wait = min(wait * 2, 15);
      }
    } finally {
      _sending = false;
    }
  }

  Future<bool> _sendOnce() async {
    if (_rev == null) return _pull(conflict: true);
    final text = _mine!;
    _sent.add(_hash(text));
    _dirty.add('sent');
    await _save().timeout(const Duration(seconds: 5), onTimeout: () {});
    final r = await send('PUT', 'api/state',
        body: utf8.encode(text),
        headers: {'content-type': 'application/json', 'x-gymmane-base-rev': '$_rev'},
        timeout: _long);
    if (_revOf(r) case final rev?) {
      _base = text;
      _rev = rev;
      _quiet = _liveDone = null;
      savedAt = DateTime.now();
      _sent.clear();
      _dirty.addAll(const {'copy', 'base', 'sent'});
      _weigh();
      if (!_unsent) unsentChanges = 0;
      unawaited(_save());
      _legacyDone();
      _setOnline(true);
      _tell();
      return true;
    }
    switch (r.status) {
      case 409:
        return _pull(conflict: true);
      case 401:
        await signInNeeded();
      case 400 || 413:
        if (text == _mine) refused = true;
        _tell();
      default:
        _setOnline(false);
    }
    return false;
  }

  /// Called every now and then, and when the page or the connection comes back.
  Future<void> check() async {
    if (_noServer || _closed || _checking) return;
    if (_sending) {
      if (!(_pause?.isCompleted ?? true)) _pause!.complete();
      return;
    }
    _checking = true;
    try {
      await _alone(() async {
        if (!_met) return _hello();
        final r = await send('GET', 'api/rev', timeout: _short);
        if (r.status == 401) return signInNeeded();
        final now = _revOf(r);
        if (now == null) return _setOnline(false);
        needsSignIn = false;
        _setOnline(true);
        if (now != _rev) await _pull(conflict: _unsent);
      });
      if (!online) return;
      if (!_inStep) deliver();
      unawaited(_sendAll());
      unawaited(sendFiles());
    } catch (e) {
      debugPrint('SyncEngine.check: $e');
    } finally {
      _checking = false;
    }
  }

  void lostConnection() {
    if (available) _setOnline(false);
  }

  /// Sends what is left before a sign-out. When nothing is left the copy on this phone goes away.
  Future<void> finish() async {
    _flushApp();
    await _save();
    if (!available || !online || needsSignIn) return;
    await _sendAll();
    await sendFiles();
    if (_mine != _base || _files.isNotEmpty || _goneFiles.isNotEmpty) return;
    try {
      if (await _othersWait() || _mine != _base || _files.isNotEmpty) return;
      _closed = true;
      await disk.clear();
    } catch (_) {}
  }

  /// Another page of this person, open or closed, kept something that is not on the server.
  Future<bool> _othersWait() async {
    if ((await disk.mediaNames()).isNotEmpty) return true;
    final all = await disk.readAll();
    final bases = <String>{?_base}, copies = <String>[];
    for (final e in all.entries) {
      if (_ownKeys.containsValue(e.key)) continue;
      if (e.key.startsWith('gone:') && e.value != '[]') return true;
      final c = _Copy.read(e.value);
      if (c == null) continue;
      if (e.key.startsWith('base:')) bases.add(c.text);
      if (e.key.startsWith('copy:') && _decode(c.text) != null) copies.add(c.text);
    }
    return copies.any((text) => !bases.contains(text));
  }

  // ---- photos and other files ----

  final Map<String, String> _files = {};
  final Map<String, Future<bool>> _moving = {};
  final Set<String> _goneFiles = {};

  /// Files the server will not take although the state names them: they stay on the phone.
  final Set<String> _refusedFiles = {};
  final Set<String> _promised = {};
  Future<void>? _filesRun;

  Future<void> _openFiles() async {
    try {
      for (final name in await disk.mediaNames().timeout(_patience)) {
        final (found, bytes) = await _readFile(name);
        if (found) _files[name] = bytes == null ? '' : fileUrl?.call(name, bytes) ?? '';
      }
    } catch (e) {
      debugPrint('SyncEngine.files: $e');
    }
  }

  /// Whether the file is there, and its bytes when they can be read: one damaged file must not stop the others.
  Future<(bool, Uint8List?)> _readFile(String name) async {
    try {
      final bytes = await disk.readMedia(name).timeout(const Duration(seconds: 5));
      return (bytes != null, bytes);
    } catch (e) {
      debugPrint('SyncEngine.readFile: $e');
      return (true, null);
    }
  }

  /// Only the server itself says 400 or 413. Anything else can come from a proxy while the server is away.
  static bool _later(Reply r) => !r.ok && !const {400, 413}.contains(r.status);

  static String _filePath(String name) => 'api/media/${Uri.encodeComponent(name)}';

  Future<Reply> _putFile(String name, Uint8List bytes) => send('PUT', _filePath(name),
      body: bytes, headers: const {'content-type': 'application/octet-stream'}, timeout: const Duration(minutes: 10));

  /// Keeps the original file on the phone, then sends it. True when one of the two worked.
  Future<bool> putFile(String name, Uint8List bytes) async {
    var kept = false;
    try {
      await disk.putMedia(name, bytes);
      _files[name] = fileUrl?.call(name, bytes) ?? '';
      kept = true;
      _tell();
    } catch (e) {
      debugPrint('SyncEngine.putFile: $e');
    }
    if (kept && !online) return true;
    final sent = _putFile(name, bytes).then((r) => _fileAnswer(name, r, kept: kept));
    _moving[name] = sent;
    if (!kept) return sent;
    return sent.timeout(const Duration(seconds: 20), onTimeout: () {
      _promised.add(name);
      return true;
    });
  }

  Future<bool> _fileAnswer(String name, Reply r, {required bool kept}) async {
    _moving.remove(name);
    final promised = _promised.remove(name);
    if (r.ok) {
      await _forgetFile(name);
      return true;
    }
    if (r.status == 401) unawaited(signInNeeded());
    if (r.status == 0) _setOnline(false);
    if (_later(r)) return kept;
    if (promised) {
      _refusedFiles.add(name);
    } else {
      await _forgetFile(name);
    }
    return false;
  }

  Future<void> _forgetFile(String name) async {
    if (_files.remove(name) == null) return;
    _refusedFiles.remove(name);
    _tell();
    try {
      await disk.dropMedia(name);
    } catch (_) {}
  }

  /// Sends the files and deletions that wait, one after the other.
  Future<void> sendFiles() => _filesRun ??= _sendFiles().whenComplete(() => _filesRun = null);

  /// Waits until the files named in [text] are on the server, as far as they get there now.
  Future<void> filesOf(String text) async {
    if (_files.keys.any(text.contains)) await sendFiles();
  }

  Future<void> _sendFiles() async {
    if (!_met || !online || needsSignIn || _closed) return;
    try {
      for (final name in _files.keys.toList()) {
        if (_refusedFiles.contains(name) || !_files.containsKey(name)) continue;
        if (_moving[name] case final running?) {
          await running;
          continue;
        }
        final (found, bytes) = await _readFile(name);
        if (bytes == null) {
          // Another page has sent it already.
          if (!found) _files.remove(name);
          continue;
        }
        final r = await _putFile(name, bytes);
        if (r.ok) {
          await _forgetFile(name);
        } else if (_later(r)) {
          if (r.status == 401) await signInNeeded();
          return;
        } else {
          _refusedFiles.add(name);
        }
      }
      for (final name in _goneFiles.toList()) {
        if (_moving.containsKey(name)) continue;
        // A merge can bring back the record that shows it.
        final needed = _mine?.contains(name) ?? false;
        final r = needed ? null : await send('DELETE', _filePath(name), timeout: _short);
        if (r != null && _later(r)) return;
        _goneFiles.remove(name);
        _dirty.add('gone');
      }
      unawaited(_save());
    } catch (e) {
      debugPrint('SyncEngine.sendFiles: $e');
    }
  }

  String? localUrl(String name) => _files[name]?.isEmpty ?? true ? null : _files[name];

  Future<Uint8List?> localFile(String name) async {
    if (!_files.containsKey(name)) return null;
    try {
      return await disk.readMedia(name);
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteFile(String name) async {
    final waiting = _moving.containsKey(name) || _files.containsKey(name);
    await _forgetFile(name);
    final r = online && !waiting ? await send('DELETE', _filePath(name), timeout: _short) : const Reply.failed();
    if (!_later(r)) return;
    _goneFiles.add(name);
    _dirty.add('gone');
    unawaited(_save());
  }

  void _tell() {
    if (hasListeners) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _again?.cancel();
    if (!(_pause?.isCompleted ?? true)) _pause!.complete();
    super.dispose();
  }
}

/// A text with a short first line about it.
class _Copy {
  _Copy(this.text, this.at, this.rev, this.changes, this.savedAt, {this.live = false});

  final String text;
  final int at;
  final int? rev;
  final int changes;
  final int? savedAt;
  bool live;
  String tab = '';
  int no = 0;
  String? base;

  String write() => '${jsonEncode({'at': at, 'rev': ?rev, 'n': changes, 'ok': ?savedAt, if (live) 'live': true})}\n$text';

  static _Copy? read(String raw) {
    final cut = raw.indexOf('\n');
    if (cut < 0) return null;
    try {
      final head = jsonDecode(raw.substring(0, cut)) as Map;
      final text = raw.substring(cut + 1);
      if (!text.startsWith('{') || !text.endsWith('}')) return null;
      return _Copy(text, (head['at'] as num?)?.toInt() ?? 0, (head['rev'] as num?)?.toInt(),
          (head['n'] as num?)?.toInt() ?? 0, (head['ok'] as num?)?.toInt(),
          live: head['live'] == true);
    } catch (_) {
      return null;
    }
  }
}
