import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'phone_store.dart';
import 'phone_store_stub.dart' if (dart.library.js_interop) 'phone_store_web.dart' as web;

/// The browser database of this page's address, with the browser's small key-value storage behind it.
Future<PhoneStore> openPhoneStore(SharedPreferences prefs) async {
  final spare = PrefsStore(prefs);
  final db = await web.openBrowserStore();
  return db == null ? spare : SafeStore(db, spare);
}

class PrefsStore implements PhoneStore {
  PrefsStore(this._prefs);

  static const _head = 'gm_sync_';

  final SharedPreferences _prefs;

  Iterable<String> get _keys => _prefs.getKeys().where((k) => k.startsWith(_head));

  bool get isEmpty => _keys.isEmpty;

  @override
  Future<Map<String, String>> readAll() async => {
        for (final k in _keys) k.substring(_head.length): ?_prefs.getString(k),
      };

  @override
  Future<void> write(Map<String, String> put, [Set<String> drop = const {}]) async {
    try {
      await _put(put);
    } catch (_) {
      // Full: there may be room once the texts these replace are gone. They come back when there is not.
      final old = {for (final k in drop) k: ?_prefs.getString('$_head$k')};
      if (old.isEmpty) rethrow;
      await _remove(old.keys);
      try {
        await _put(put);
      } catch (_) {
        await _remove(put.keys);
        await _put(old);
        rethrow;
      }
    }
    await _remove(drop);
  }

  Future<void> _put(Map<String, String> texts) async {
    for (final e in texts.entries) {
      if (!await _prefs.setString('$_head${e.key}', e.value)) throw StateError('not saved');
    }
  }

  Future<void> _remove(Iterable<String> keys) async {
    for (final k in keys) {
      await _prefs.remove('$_head$k');
    }
  }

  @override
  Future<List<String>> mediaNames() async => const [];

  @override
  Future<Uint8List?> readMedia(String name) async => null;

  @override
  Future<void> putMedia(String name, Uint8List bytes) async => throw UnsupportedError('no room for files');

  @override
  Future<void> dropMedia(String name) async {}

  @override
  Future<void> clear() async {
    for (final k in _keys.toList()) {
      await _prefs.remove(k);
    }
  }
}

/// Writes to [main]; when that fails, to [spare]. What is found in both is read as copies of two pages.
class SafeStore implements PhoneStore {
  SafeStore(this.main, this.spare);

  static const _mark = '~spare';

  final PhoneStore main;
  final PrefsStore spare;

  /// What [main] should have dropped when it failed.
  final Set<String> _owed = {};

  @override
  Future<Map<String, String>> readAll() async {
    final saved = await spare.readAll();
    Map<String, String> own;
    try {
      own = await main.readAll().timeout(const Duration(seconds: 6));
    } catch (_) {
      if (saved.isEmpty) rethrow;
      own = {};
    }
    return {for (final e in saved.entries) '${e.key}$_mark': e.value, ...own};
  }

  @override
  Future<void> write(Map<String, String> put, [Set<String> drop = const {}]) async {
    final inSpare = {
      for (final k in drop) k.endsWith(_mark) ? k.substring(0, k.length - _mark.length) : k,
    };
    try {
      await main.write(put, {...drop, ..._owed}).timeout(const Duration(seconds: 10));
      _owed.clear();
    } catch (_) {
      await spare.write(put, inSpare);
      _owed.addAll(drop);
      return;
    }
    if (!spare.isEmpty) await spare.write(const {}, inSpare);
  }

  @override
  Future<List<String>> mediaNames() => main.mediaNames();

  @override
  Future<Uint8List?> readMedia(String name) => main.readMedia(name);

  @override
  Future<void> putMedia(String name, Uint8List bytes) => main.putMedia(name, bytes);

  @override
  Future<void> dropMedia(String name) => main.dropMedia(name);

  @override
  Future<void> clear() async {
    await main.clear();
    await spare.clear();
  }
}
