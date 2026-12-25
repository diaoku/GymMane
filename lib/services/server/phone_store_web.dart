import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'phone_store.dart';

/// Opens the database for this page's address (`/ali/` and `/reza/` have one each), or null when the browser
/// blocks it.
Future<PhoneStore?> openBrowserStore() async {
  final store = IdbStore('gymmane:${Uri.parse(web.document.baseURI).path}');
  try {
    await store.open().timeout(const Duration(seconds: 4));
    return store;
  } catch (_) {
    return null;
  }
}

class IdbStore implements PhoneStore {
  IdbStore(this.name);

  static const _texts = 'texts';
  static const _files = 'files';

  final String name;
  web.IDBDatabase? _db;

  Future<web.IDBDatabase> open() async {
    final have = _db;
    if (have != null) return have;
    final request = web.window.indexedDB.open(name, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      db.createObjectStore(_texts);
      db.createObjectStore(_files);
    }).toJS;
    final db = await _done<web.IDBDatabase>(request);
    // The browser may close it at any time (iPhone does after a while in the background): open it again then.
    db.onclose = ((web.Event _) => _db = null).toJS;
    db.onversionchange = ((web.Event _) {
      db.close();
      _db = null;
    }).toJS;
    return _db = db;
  }

  static Future<T> _done<T extends JSAny?>(web.IDBRequest request) {
    final done = Completer<T>();
    request.onsuccess = ((web.Event _) {
      if (!done.isCompleted) done.complete(request.result as T);
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!done.isCompleted) done.completeError(StateError(request.error?.name ?? 'IndexedDB'));
    }).toJS;
    return done.future;
  }

  /// Runs [job] in one transaction and returns when the browser has kept it.
  Future<T> _run<T>(String table, String mode, T Function(web.IDBObjectStore) job) async {
    try {
      return await _once(await open(), table, mode, job);
    } catch (e) {
      if (e is StateError && e.message == 'QuotaExceededError') rethrow;
      try {
        _db?.close();
      } catch (_) {}
      _db = null;
      return await _once(await open(), table, mode, job);
    }
  }

  Future<T> _once<T>(web.IDBDatabase db, String table, String mode, T Function(web.IDBObjectStore) job) async {
    final tx = db.transaction(table.toJS, mode);
    final done = Completer<void>();
    tx.oncomplete = ((web.Event _) {
      if (!done.isCompleted) done.complete();
    }).toJS;
    void failed(web.Event _) {
      if (!done.isCompleted) done.completeError(StateError(tx.error?.name ?? 'IndexedDB'));
    }

    tx.onabort = failed.toJS;
    final out = job(tx.objectStore(table));
    // Asks for the commit now, so a page that is being closed still gets it.
    if (mode == 'readwrite') {
      try {
        tx.commit();
      } catch (_) {} // Older browsers commit on their own.
    }
    await done.future;
    return out;
  }

  /// With the database open the write is handed to the browser before this returns.
  Future<void> _put(String table, void Function(web.IDBObjectStore) job) {
    final db = _db;
    if (db == null) return _run(table, 'readwrite', job);
    return _once(db, table, 'readwrite', job).catchError((Object e) {
      if (e is StateError && e.message == 'QuotaExceededError') throw e;
      return _run(table, 'readwrite', job);
    });
  }

  @override
  Future<Map<String, String>> readAll() async {
    final (keys, values) = await _run(_texts, 'readonly', (s) => (s.getAllKeys(), s.getAll()));
    final k = (keys.result as JSArray<JSAny?>).toDart, v = (values.result as JSArray<JSAny?>).toDart;
    return {for (var i = 0; i < k.length; i++) (k[i] as JSString).toDart: (v[i] as JSString).toDart};
  }

  @override
  Future<void> write(Map<String, String> put, [Set<String> drop = const {}]) => _put(_texts, (s) {
        for (final e in put.entries) {
          s.put(e.value.toJS, e.key.toJS);
        }
        for (final k in drop) {
          s.delete(k.toJS);
        }
      });

  @override
  Future<List<String>> mediaNames() async {
    final keys = await _run(_files, 'readonly', (s) => s.getAllKeys());
    return [for (final k in (keys.result as JSArray<JSAny?>).toDart) (k as JSString).toDart];
  }

  @override
  Future<Uint8List?> readMedia(String name) async {
    final r = (await _run(_files, 'readonly', (s) => s.get(name.toJS))).result;
    return r == null ? null : (r as JSUint8Array).toDart;
  }

  @override
  Future<void> putMedia(String name, Uint8List bytes) => _put(_files, (s) => s.put(bytes.toJS, name.toJS));

  @override
  Future<void> dropMedia(String name) => _put(_files, (s) => s.delete(name.toJS));

  @override
  Future<void> clear() async {
    await _put(_texts, (s) => s.clear());
    await _put(_files, (s) => s.clear());
  }
}
