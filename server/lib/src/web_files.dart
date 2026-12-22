import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

import 'config.dart';
import 'pages.dart';

/// The web app as one build: its files with their hashes. The app's service worker (web/app_cache.js) keeps exactly
/// these files on the phone, so files of two builds are never mixed although their names stay the same.
class WebFiles {
  WebFiles(this.root, {this.trust = const Duration(seconds: 5)});

  final String root;

  /// How long a look at the folder counts before the files are checked for changes again.
  final Duration trust;

  static const listName = 'app_files.json';

  /// Only used by the browser itself, for debugging, or read by another name.
  static const _left = {
    'app_cache.js', 'push_sw.js', 'flutter.js', 'flutter_service_worker.js', //
    'index.html', 'manifest.json', listName,
  };
  static final _debug = RegExp(r'\.(symbols|map)$');

  final Map<String, (int, DateTime, String)> _known = {};
  Map<String, (int, String)> _files = const {};
  String? _index;
  String? _manifest;
  DateTime? _looked;
  Future<void>? _looking;

  /// Waits until no file is being read.
  Future<void> get settled async {
    try {
      await _looking;
    } catch (_) {}
  }

  static String hashOf(List<int> bytes) => _short(sha256.convert(bytes));

  static String _short(Digest d) => base64Url.encode(d.bytes.sublist(0, 18));

  static Future<List<String>> _hashAll(List<String> paths) async =>
      [for (final p in paths) _short(await sha256.bind(File(p).openRead()).first)];

  Future<void> _look() async {
    final at = _looked;
    if (at != null && DateTime.now().difference(at).abs() < trust) return;
    final found = <String, (File, FileStat)>{};
    await for (final e in Directory(root).list(recursive: true)) {
      if (e is! File) continue;
      final rel = e.path.substring(root.length).split(Platform.pathSeparator).where((p) => p.isNotEmpty).join('/');
      if (rel.split('/').any((p) => p.startsWith('.')) || _left.contains(rel) || _debug.hasMatch(rel)) continue;
      found[rel] = (e, await e.stat());
    }
    final fresh = [
      for (final MapEntry(:key, value: (_, stat)) in found.entries)
        if (_known[key] case final k when k == null || k.$1 != stat.size || k.$2 != stat.modified) key,
    ];
    if (fresh.isNotEmpty) {
      final paths = [for (final f in fresh) found[f]!.$1.path];
      final hashes = await Isolate.run(() => _hashAll(paths));
      for (var i = 0; i < fresh.length; i++) {
        final stat = found[fresh[i]]!.$2;
        _known[fresh[i]] = (stat.size, stat.modified, hashes[i]);
      }
    }
    _known.removeWhere((k, _) => !found.containsKey(k));
    _files = {for (final k in _known.keys.toList()..sort()) k: (_known[k]!.$1, _known[k]!.$3)};
    _index = await File('$root/index.html').readAsString();
    final manifest = File('$root/manifest.json');
    _manifest = await manifest.exists() ? await manifest.readAsString() : null;
    _looked = DateTime.now();
  }

  /// The build as [person] gets it, or null when the web files are missing or being replaced.
  Future<AppBuild?> of(Person? person) async {
    try {
      await (_looking ??= _look().whenComplete(() => _looking = null));
    } catch (_) {
      return null;
    }
    final files = {for (final e in _files.entries) e.key: [e.value.$2, e.value.$1]};
    if (_manifest case final text?) {
      final own = utf8.encode(person == null ? text : personalManifest(text, person));
      files['manifest.json'] = [hashOf(own), own.length];
    }
    final page = serverPage(person == null ? _index! : personalPage(_index!, person));
    final all = StringBuffer(page);
    files.forEach((path, f) => all.write('\n$path ${f.first}'));
    return AppBuild(hashOf(utf8.encode('$all')), page, files);
  }
}

class AppBuild {
  const AppBuild(this.id, this.page, this.files);

  final String id;

  /// index.html, ready to send. It is not in [files]: the worker knows it by its build header.
  final String page;

  /// Path to hash and size.
  final Map<String, List<Object>> files;

  String get list => jsonEncode({'build': id, 'files': files});
}
