import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'phone_stores.dart';
import 'sync_engine.dart';
import 'transport.dart';
import 'transport_stub.dart' if (dart.library.js_interop) 'transport_web.dart' as net;

/// The app's connection to its server. The state itself is kept and sent by [SyncEngine].
class ServerLink extends ChangeNotifier {
  ServerLink._();
  static final ServerLink instance = ServerLink._();

  SyncEngine? _engine;
  bool _available = false;
  Timer? _poll;
  TakeState? _onRemote;
  void Function()? _onFlush;

  /// The app belongs to a server. Also true while that server cannot be reached.
  bool get available => _engine?.available ?? _available;
  set available(bool v) {
    _available = v;
    _engine?.available = v;
  }

  /// The last contact with the server worked.
  bool get online => _engine?.online ?? true;

  /// Working from the phone's own copy because the server cannot be reached.
  bool get offline => _engine?.offline ?? false;

  /// Something on this phone is not on the server yet.
  bool get unsent => (_engine?.unsent ?? false) || unsentFiles > 0;

  /// How many times something was saved since the server last had everything.
  int get unsentChanges => _engine?.unsentChanges ?? 0;

  /// Photos and other files that wait for the connection.
  int get unsentFiles => _engine?.unsentFiles ?? 0;

  /// When the server last had everything from this phone.
  DateTime? get savedAt => _engine?.savedAt;

  /// When something was last changed on this phone.
  DateTime? get changedAt => _engine?.changedAt;

  /// The browser refused to keep the last change (blocked or full). It is still in memory and still sent.
  bool get phoneSaveFailed => _engine?.phoneSaveFailed ?? false;

  /// The server asks for the password again. [signIn] opens its page.
  bool get needsSignIn => _engine?.needsSignIn ?? false;

  /// The server cannot store this state (too large). It stays on the phone.
  bool get refused => _engine?.refused ?? false;

  int get rev => _engine?.rev ?? 0;

  /// The phone's own copy is in use, instead of the app's plain settings storage.
  bool get keeps => _engine != null;

  set onRemote(TakeState? f) {
    _onRemote = f;
    _engine?.onRemote = f;
  }

  set onFlush(void Function()? f) {
    _onFlush = f;
    _engine?.onFlush = f;
  }

  @visibleForTesting
  set engine(SyncEngine? e) {
    _engine = e
      ?..onRemote = _onRemote
      ..onFlush = _onFlush;
  }

  static String? get person => kIsWeb ? net.personName : null;

  void signIn() => net.signIn();

  Future<void> signOut() async {
    try {
      await _engine?.finish().timeout(const Duration(seconds: 10));
    } catch (_) {}
    net.signOut();
  }

  static const _legacySent = 'gm_legacy_sent';

  /// Opens the phone's copy and says hello to the server. [legacy] is what older versions saved in the settings.
  Future<void> connect(SharedPreferences prefs, {String? legacy}) async {
    if (!kIsWeb || !net.transportAvailable || _engine != null) return;
    final engine = SyncEngine(
      disk: await openPhoneStore(prefs),
      send: net.send,
      fromServer: net.fromServer,
      goSignIn: net.signIn,
      fileUrl: net.fileUrl,
    )
      ..onRemote = _onRemote
      ..onFlush = _onFlush
      ..onLegacySent = (() => unawaited(prefs.setBool(_legacySent, true).then((_) {}, onError: (_) {})))
      ..addListener(notifyListeners);
    await engine.open(legacy: prefs.getBool(_legacySent) == true ? null : legacy);
    _engine = engine;
    await engine.connect();
    net.beforeLeave(engine.leaving);
    net.onPageHidden(engine.leaving);
    net.keepStorage();
  }

  /// The state the app starts from.
  String? takeStart() => _engine?.takeStart();

  void adopted(String echo, Map<String, dynamic> data) => _engine?.adopted(echo, data);

  void save(String text, Iterable<String> keys) => _engine?.save(text, keys);

  void start() {
    final engine = _engine;
    if (engine == null || _poll != null) return;
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => check());
    net.onPageVisible(check);
    net.onConnection(back: check, lost: engine.lostConnection);
    // Not now: the first screen is being built.
    Timer.run(engine.deliver);
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> check() async => _engine?.check();

  Future<Reply> _send(String method, String path,
      {Uint8List? body, Map<String, String> headers = const {}, Duration? timeout}) async {
    final r = await net.send(method, path, body: body, headers: headers, timeout: timeout);
    if (r.status == 401) unawaited(_engine?.signInNeeded());
    return r;
  }

  /// Sends JSON to the server and returns the status with the decoded answer (null when unreadable).
  Future<(int, Object?)> callJson(String method, String path, [Object? body]) async {
    if (!available) return (0, null);
    final text = body == null ? null : jsonEncode(body);
    // A question can be about a photo that is still on its way.
    if (text != null) await _engine?.filesOf(text).timeout(const Duration(seconds: 60), onTimeout: () {});
    final r = await _send(method, path,
        body: text == null ? null : utf8.encode(text),
        headers: text == null ? const {} : const {'content-type': 'application/json'});
    if (r.bytes == null) return (r.status, null);
    try {
      return (r.status, jsonDecode(utf8.decode(r.bytes!)));
    } catch (_) {
      return (r.status, null);
    }
  }

  Future<Map<String, dynamic>?> _okJson(String method, String path) async {
    if (!available) return null;
    final (status, v) = await callJson(method, path);
    return status >= 200 && status < 300 && v is Map<String, dynamic> ? v : null;
  }

  Future<Map<String, dynamic>?> info() => _okJson('GET', 'api/info');

  Future<Map<String, dynamic>?> scanPhone() async {
    final r = await _okJson('POST', 'api/sync/scan');
    if (r?['imported'] == true) await check();
    return r;
  }

  Future<Map<String, dynamic>?> exportForPhone() => _okJson('POST', 'api/sync/export');

  /// Address of a photo: on the phone while it waits, then on the server.
  String mediaUrl(String name) => _engine?.localUrl(name) ?? net.mediaUrl(name);

  /// Full address of a page of this person's server, e.g. `api/coach/export/medical`.
  String pageUrl(String path) => net.pageUrl(path);

  Future<bool> putMedia(String name, Uint8List bytes) async => available && (await _engine?.putFile(name, bytes) ?? false);

  Future<Uint8List?> getMedia(String name) async {
    if (!available) return null;
    final own = await _engine?.localFile(name);
    if (own != null) return own;
    final r = await _send('GET', 'api/media/${Uri.encodeComponent(name)}');
    return r.ok ? r.bytes : null;
  }

  Future<Uint8List?> fetchBytes(String url) async {
    final r = await net.send('GET', url);
    return r.ok ? r.bytes : null;
  }

  Future<void> deleteMedia(String name) async {
    if (available) await _engine?.deleteFile(name);
  }
}
