import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'coach/coach.dart';
import 'coach/coach_store.dart';
import 'coach/push.dart';
import 'coach/routes.dart';
import 'config.dart';
import 'media_store.dart';
import 'phone_sync.dart';
import 'pages.dart';
import 'backup.dart';
import 'challenges.dart';
import 'people.dart';
import 'state_store.dart';
import 'web_files.dart';

const serverVersion = '1.1.0';

class Space {
  Space(
      {required this.person,
      required this.dataDir,
      required this.syncDir,
      required this.password,
      required int keepDays,
      CoachKeys coachKeys = const CoachKeys(),
      PartnerNotes? partnerNotes,
      PartnerBoard? partnerBoard})
      : store = StateStore(dataDir, keepDays: keepDays),
        media = MediaFiles('$dataDir/media') {
    coach = Coach(
        store: CoachStore(dataDir),
        state: store,
        media: media,
        env: coachKeys,
        partnerNotes: partnerNotes,
        partnerBoard: partnerBoard,
        person: person?.display ?? '');
  }

  final Person? person;
  final String dataDir;
  final String? syncDir;
  final String? password;
  final StateStore store;
  final MediaFiles media;
  late final Coach coach;
  PhoneSync? sync;
  String? _token;

  String get base => person == null ? '/' : '/${person!.name}/';

  String get cookie => person == null ? 'gymmane' : 'gymmane-${person!.name}';

  String? get token => _token;

  static const maxFails = 20;
  static const failWindow = Duration(minutes: 10);
  final List<DateTime> _fails = [];

  bool get locked {
    final since = DateTime.now().subtract(failWindow);
    _fails.removeWhere((at) => at.isBefore(since));
    return _fails.length >= maxFails;
  }

  void failed() => _fails.add(DateTime.now());

  Future<void> start() async {
    await store.open();
    await media.open();
    await coach.open();
    final pass = password;
    if (pass != null) {
      final file = File('$dataDir/login.key');
      List<int> key;
      try {
        key = base64.decode((await file.readAsString()).trim());
      } catch (_) {
        final random = Random.secure();
        key = List<int>.generate(32, (_) => random.nextInt(256));
        await file.writeAsString(base64.encode(key), flush: true);
      }
      _token = base64Url.encode(Hmac(sha256, key).convert(utf8.encode(pass)).bytes).replaceAll('=', '');
    }
    final dir = syncDir;
    if (dir != null) {
      sync = PhoneSync(syncDir: dir, dataDir: dataDir, store: store, media: media);
      await sync!.start();
    }
  }
}

class GymManeServer {
  GymManeServer(this.config);

  final Config config;
  final List<Space> spaces = [];
  HttpServer? _http;
  Timer? _reminders;
  WebPush? _push;
  late final PeopleStore people = PeopleStore(config.dataDir);
  late final Challenges challenges = Challenges(config.dataDir);
  late final WebFiles webFiles = WebFiles(Directory(config.webDir).absolute.path);
  late final Backups backups = Backups(config.dataDir, config.backupPassword);
  String _owner = '';
  final Set<String> _taken = {'api', 'index.html', 'signup'};

  static const _maxState = 64 * 1024 * 1024;
  static const _maxMedia = 1024 * 1024 * 1024;

  int get port => _http?.port ?? config.port;

  bool get shared => config.people.isNotEmpty;

  Space? spaceOf(String name) {
    for (final s in List.of(spaces)) {
      if (s.person?.name == name) return s;
    }
    return null;
  }

  Future<void> start() async {
    spaces
      ..clear()
      ..addAll(await _layout());
    for (final s in List.of(spaces)) {
      await s.start();
    }
    try {
      final wp = await WebPush.open(File('${config.dataDir}/vapid.json'));
      _push = wp;
      for (final s in List.of(spaces)) {
        s.coach.push = wp;
      }
    } catch (_) {}
    await challenges.open();
    unawaited(backups.daily().catchError((_) => null));
    _reminders = Timer.periodic(const Duration(minutes: 1), (_) async {
      final now = DateTime.now().toUtc();
      if (now.minute == 0) unawaited(backups.daily().catchError((_) => null));
      for (final s in List.of(spaces)) {
        try {
          await s.coach.tick(now);
        } catch (_) {}
      }
    });
    final http = await HttpServer.bind(config.host, config.port, shared: true);
    http.autoCompress = true;
    http.idleTimeout = const Duration(seconds: 30);
    _http = http;
    http.listen((req) => unawaited(_handle(req)));
    // Reading every file takes a moment; the first visitor should not wait for it.
    unawaited(webFiles.of(null).then((_) {}, onError: (_) {}));
  }

  Future<void> stop() async {
    _reminders?.cancel();
    for (final s in List.of(spaces)) {
      s.sync?.stop();
    }
    await _http?.close(force: true);
    await webFiles.settled;
  }

  Future<List<Space>> _layout() async {
    if (!shared) {
      return [
        Space(
            person: null,
            dataDir: config.dataDir,
            syncDir: config.syncDir,
            password: config.password,
            keepDays: config.keepDays,
            coachKeys: config.coach),
      ];
    }
    final taken = _taken;
    final web = Directory(config.webDir);
    if (await web.exists()) {
      await for (final e in web.list()) {
        taken.add(e.uri.pathSegments.lastWhere((p) => p.isNotEmpty).toLowerCase());
      }
    }
    for (final p in config.people) {
      if (taken.contains(p.name)) {
        throw FormatException('"${p.label}" cannot be a name in GYMMANE_PEOPLE, pick another one.');
      }
    }
    await Directory(config.dataDir).create(recursive: true);
    final mark = File('${config.dataDir}/owner.txt');
    var owner = await mark.exists() ? (await mark.readAsString()).trim() : '';
    if (owner.isEmpty) {
      owner = config.people.first.name;
      await mark.writeAsString(owner, flush: true);
    }
    _owner = owner;
    await people.open();
    return [
      for (final p in config.people) _spaceFor(p),
      for (final m in people.members)
        if (m.status == 'active' && !config.people.any((p) => p.name == m.name) && !taken.contains(m.name)) _spaceFor(m.person),
    ];
  }

  Space _spaceFor(Person p) {
    final own = p.name == _owner;
    final dir = own ? config.dataDir : '${config.dataDir}/people/${p.name}';
    return Space(
        person: p,
        dataDir: dir,
        syncDir: config.syncDir == null ? null : (own ? config.syncDir : '$dir/sync'),
        password: p.password ?? config.password,
        keepDays: config.keepDays,
        coachKeys: config.coach,
        partnerNotes: _partnerNotes,
        partnerBoard: _partnerBoard);
  }

  /// Group challenges: list with standings, create, join, leave.
  Future<void> _challenges(HttpRequest req, Space space, String route) async {
    final res = req.response;
    final me = space.person?.name ?? 'me';
    Map<String, Object?> body = {};
    if (req.method == 'POST') {
      try {
        body = (jsonDecode(utf8.decode(await _body(req, 8192) ?? const [])) as Map).cast<String, Object?>();
      } catch (_) {}
    }
    switch ((req.method, route)) {
      case ('POST', 'challenges'):
        await challenges.create(body, me);
      case ('POST', 'challenges/join'):
        await challenges.join('${body['id']}', me);
      case ('POST', 'challenges/leave'):
        await challenges.join('${body['id']}', me, leave: true);
      case ('GET', 'challenges'):
        break;
      default:
        return _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
    }
    final now = DateTime.now();
    final out = <Map<String, Object?>>[];
    for (final c in challenges.list) {
      final start = DateTime.tryParse('${c['start']}') ?? now;
      final days = ((c['days'] as num?) ?? 30).toInt();
      final upTo = min(days, now.difference(DateTime(start.year, start.month, start.day)).inDays + 1);
      final standings = <Map<String, Object?>>[];
      for (final name in [for (final m in (c['members'] as List?) ?? const []) '$m']) {
        final s = spaceOf(name);
        if (s == null) continue;
        Map<String, dynamic> state = {};
        try {
          state = jsonDecode(s.store.current.text ?? '{}') as Map<String, dynamic>;
        } catch (_) {}
        final checkins = await s.coach.store.readList('checkins');
        final habits = await s.coach.store.readMap('habits');
        // Days that can still become done: today, and for steps yesterday until today's check-in brings them.
        final today = now.toIso8601String().substring(0, 10);
        final pending = c['kind'] == 'steps' && !checkins.any((x) => x is Map && x['date'] == today) ? 2 : 1;
        var done = 0, streak = 0;
        for (var i = 0; i < upTo; i++) {
          final ok = Challenges.dayDone(c, start.add(Duration(days: i)), state, checkins, habits);
          if (ok) {
            done++;
            streak++;
          } else if (i < upTo - pending) {
            streak = 0;
          }
        }
        standings.add({'name': name, 'label': s.person?.display ?? name, 'done': done, 'streak': streak, 'me': name == me});
      }
      standings.sort((a, b) => (b['done'] as int).compareTo(a['done'] as int));
      out.add({...c, 'elapsed': upTo.clamp(0, days), 'joined': (c['members'] as List?)?.contains(me) ?? false, 'standings': standings});
    }
    return _json(res, {
      'list': out,
      'kinds': {for (final k in Challenges.kinds.entries) k.key: {'label': k.value.$1, 'unit': k.value.$2}},
    });
  }

  /// Fonts the owner of the server put in `<data>/fonts` (for example a licensed Persian font): the app loads
  /// them at start and uses them for every text. They never go into the public repository.
  Future<List<Map<String, Object?>>> _fonts() async {
    final dir = Directory('${config.dataDir}/fonts');
    if (!await dir.exists()) return const [];
    final out = <Map<String, Object?>>[];
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._-]{0,100}\.(ttf|otf)$', caseSensitive: false).hasMatch(name)) continue;
      final lower = name.toLowerCase();
      final weight = lower.contains('extrablack')
          ? 900
          : lower.contains('black')
              ? 900
              : lower.contains('extrabold')
                  ? 800
                  : lower.contains('semibold')
                      ? 600
                      : lower.contains('bold')
                          ? 700
                          : lower.contains('medium')
                              ? 500
                              : lower.contains('extralight')
                                  ? 200
                                  : lower.contains('light')
                                      ? 300
                                      : lower.contains('thin')
                                          ? 100
                                          : 400;
      out.add({'file': name, 'weight': weight});
    }
    out.sort((a, b) => '${a['file']}'.compareTo('${b['file']}'));
    return out;
  }

  bool _isAdmin(Space space) => space.person != null && space.person!.name == _owner;

  /// Admin: see requests and people, approve, disable or enable.
  Future<void> _admin(HttpRequest req, Space space, String route) async {
    final res = req.response;
    if (!_isAdmin(space)) return _json(res, {'error': 'admin only'}, status: HttpStatus.forbidden);
    if (route == 'people' && req.method == 'GET') {
      return _json(res, {
        'admin': space.person!.name,
        'people': [
          for (final p in config.people) {'name': p.name, 'label': p.label, 'status': 'active', 'fixed': true},
          for (final m in people.members) m.public,
        ],
      });
    }
    if (req.method != 'POST') return _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
    final bytes = await _body(req, 8192);
    var name = '';
    try {
      name = '${(jsonDecode(utf8.decode(bytes ?? const [])) as Map)['name'] ?? ''}';
    } catch (_) {}
    final m = people.byName(name);
    if (m == null) return _json(res, {'error': 'unknown'}, status: HttpStatus.notFound);
    switch (route) {
      case 'people/approve' || 'people/enable':
        m.status = 'active';
        if (spaceOf(m.name) == null) {
          final s = _spaceFor(m.person);
          await s.start();
          s.coach.push = _push;
          spaces.add(s);
        }
      case 'people/disable':
        m.status = 'disabled';
        spaces.removeWhere((s) => s.person?.name == m.name);
      case 'people/reject':
        if (m.status != 'pending') return _json(res, {'error': 'only pending'}, status: HttpStatus.badRequest);
        people.members.remove(m);
      default:
        return _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
    }
    await people.save();
    return _json(res, {'ok': true, 'people': [for (final x in people.members) x.public]});
  }

  Future<void> _signup(HttpRequest req) async {
    final res = req.response;
    res.headers
      ..contentType = ContentType.html
      ..set('cache-control', 'no-store');
    if (req.method == 'GET') {
      res.write(signupPage());
      return;
    }
    final bytes = await _body(req, 8192);
    Map<String, String> form = {};
    try {
      form = Uri.splitQueryString(utf8.decode(bytes ?? const []));
    } catch (_) {}
    final label = form['label'] ?? '';
    final pass = form['password'] ?? '';
    if (pass != (form['password2'] ?? '')) {
      res.write(signupPage(error: 'دو رمز یکی نیستند.', label: label));
      return;
    }
    final ip = req.connectionInfo?.remoteAddress.address ?? '?';
    final error = await people.ask(label, pass,
        ip: req.headers.value('x-forwarded-for')?.split(',').first.trim() ?? ip,
        taken: {..._taken, for (final s in spaces) s.person?.name ?? ''});
    if (error != null) {
      res.write(signupPage(error: error, label: label));
      return;
    }
    res.write(signupPage(done: true, label: label.trim()));
    final admin = spaceOf(_owner);
    if (admin != null) unawaited(admin.coach.notify('درخواست عضویت', '${label.trim()} می‌خواهد عضو شود. از «مربی ← بیشتر ← مدیریت افراد» تایید کنید.', tag: 'signup'));
  }

  /// Notes from the other people whose coach shares them, for [self]'s coach.
  Future<String> _partnerNotes(String self) async {
    final out = <String>[];
    for (final s in List.of(spaces)) {
      if (s.person == null || s.person!.display == self) continue;
      final note = await s.coach.shareNote();
      if (note.isNotEmpty) out.add(note);
    }
    return out.join('\n');
  }

  Future<List<Map<String, Object?>>> _partnerBoard(String self) async {
    final out = <Map<String, Object?>>[];
    for (final s in List.of(spaces)) {
      if (s.person == null || s.person!.display == self) continue;
      if (!(await s.coach.settings()).sharePartner) continue;
      out.add(await s.coach.stats());
    }
    return out;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    res.headers
      ..set('x-content-type-options', 'nosniff')
      ..set('referrer-policy', 'no-referrer');
    try {
      final path = req.uri.path;
      if (shared) {
        await _route(req, path);
        return;
      }
      await _serve(req, spaces.first, path);
    } catch (e) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        res.write('error');
      } catch (_) {}
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _route(HttpRequest req, String path) async {
    final res = req.response;
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    final space = parts.isEmpty ? null : spaceOf(parts.first.toLowerCase());
    if (space == null) {
      if (path == '/api/health') return _json(res, {'ok': true});
      if (path == '/signup' && (req.method == 'GET' || req.method == 'POST')) return _signup(req);
      if (parts.isNotEmpty && parts.first != 'api' && parts.last.contains('.') && parts.last != 'index.html') {
        return _static(req, path, null);
      }
      if (parts.isNotEmpty) {
        res.statusCode = HttpStatus.found;
        res.headers.set(HttpHeaders.locationHeader, '/');
        return;
      }
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      res.headers
        ..contentType = ContentType.html
        ..set('cache-control', 'no-cache');
      if (req.method == 'GET') res.write(pickerPage([for (final s in spaces) s.person!]));
      return;
    }
    final cut = path.indexOf('/', 1);
    final rest = cut < 0 ? '' : path.substring(cut);
    if (rest.isEmpty) {
      res.statusCode = HttpStatus.movedPermanently;
      res.headers.set(HttpHeaders.locationHeader, '${space.base}${req.uri.hasQuery ? '?${req.uri.query}' : ''}');
      return;
    }
    await _serve(req, space, rest);
  }

  Future<void> _serve(HttpRequest req, Space space, String rest) async {
    final res = req.response;
    if (rest == '/api/health') return _json(res, {'ok': true});
    if (rest == '/login' && req.method == 'POST') return _login(req, space);
    if (rest == '/logout') {
      _setCookie(req, space, '', 0);
      res.statusCode = HttpStatus.seeOther;
      res.headers
        ..set('cache-control', 'no-store')
        ..set(HttpHeaders.locationHeader, shared ? '/' : space.base);
      return;
    }
    if (!_authorized(req, space)) {
      if (rest.startsWith('/api/')) return _json(res, {'error': 'sign in'}, status: HttpStatus.unauthorized);
      final last = rest.substring(rest.lastIndexOf('/') + 1);
      if (last.contains('.') && last != 'index.html') return _static(req, rest, space);
      if (req.method != 'GET' && req.method != 'HEAD') {
        res.statusCode = HttpStatus.unauthorized;
        return;
      }
      return _loginPage(res, space);
    }
    if (rest.startsWith('/api/')) {
      res.headers.set('cache-control', 'no-store');
      return _api(req, space, rest.substring(5));
    }
    await _static(req, rest, space);
  }

  void _loginPage(HttpResponse res, Space space, {bool wrong = false}) {
    final wait = space.locked;
    res.statusCode = wait ? HttpStatus.tooManyRequests : (wrong ? HttpStatus.unauthorized : HttpStatus.ok);
    res.headers
      ..contentType = ContentType.html
      ..set('cache-control', 'no-store');
    res.write(loginPage(
        action: '${space.base}login', person: space.person, wrong: wrong && !wait, wait: wait, shared: shared));
  }

  Future<void> _login(HttpRequest req, Space space) async {
    final res = req.response;
    final bytes = await _body(req, 8192);
    var given = '';
    try {
      given = Uri.splitQueryString(utf8.decode(bytes ?? const []))['password'] ?? '';
    } catch (_) {}
    final pass = space.password;
    if (pass != null && space.locked) return _loginPage(res, space);
    if (pass != null && !_same(given, pass)) {
      space.failed();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return _loginPage(res, space, wrong: true);
    }
    if (pass != null) _setCookie(req, space, space.token!, 400 * 24 * 3600);
    res.statusCode = HttpStatus.seeOther;
    res.headers
      ..set('cache-control', 'no-store')
      ..set(HttpHeaders.locationHeader, space.base);
  }

  void _setCookie(HttpRequest req, Space space, String value, int maxAge) {
    final secure = req.requestedUri.scheme == 'https' ||
        (req.headers.value('x-forwarded-proto') ?? '').toLowerCase().startsWith('https');
    req.response.headers.add(
        'set-cookie',
        '${space.cookie}=$value; Path=${space.base}; Max-Age=$maxAge; HttpOnly; SameSite=Lax'
            '${secure ? '; Secure' : ''}');
  }

  bool _authorized(HttpRequest req, Space space) {
    final password = space.password;
    if (password == null) return true;
    final token = space.token;
    for (final line in req.headers[HttpHeaders.cookieHeader] ?? const <String>[]) {
      for (final part in line.split(';')) {
        final eq = part.indexOf('=');
        if (eq < 0 || part.substring(0, eq).trim() != space.cookie) continue;
        if (token != null && _same(part.substring(eq + 1).trim(), token)) return true;
      }
    }
    final header = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!header.toLowerCase().startsWith('basic ')) return false;
    try {
      final decoded = utf8.decode(base64.decode(header.substring(6).trim()));
      final given = decoded.contains(':') ? decoded.substring(decoded.indexOf(':') + 1) : decoded;
      if (space.locked) return false;
      if (_same(given, password)) return true;
      space.failed();
      return false;
    } catch (_) {
      return false;
    }
  }

  static bool _same(String a, String b) {
    final x = utf8.encode(a);
    final y = utf8.encode(b);
    var diff = x.length ^ y.length;
    for (var i = 0; i < x.length && i < y.length; i++) {
      diff |= x[i] ^ y[i];
    }
    return diff == 0;
  }

  void _json(HttpResponse res, Object body, {int status = HttpStatus.ok}) {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
  }

  Future<List<int>?> _body(HttpRequest req, int max) async {
    final out = BytesBuilder(copy: false);
    await for (final chunk in req) {
      out.add(chunk);
      if (out.length > max) return null;
    }
    return out.takeBytes();
  }

  Future<void> _api(HttpRequest req, Space space, String route) async {
    final res = req.response;
    final method = req.method;
    final store = space.store;
    final media = space.media;
    final sync = space.sync;
    if (route == 'health') return _json(res, {'ok': true});
    if (route == 'info' && method == 'GET') {
      final now = store.current;
      return _json(res, {
        'app': 'gymmane',
        'version': serverVersion,
        'rev': now.rev,
        if (now.savedAt != null) 'savedAt': now.savedAt!.toIso8601String(),
        'source': now.source,
        'auth': space.password != null,
        if (space.person != null) 'person': space.person!.display,
        'sync': sync?.info ?? {'enabled': false},
      });
    }
    if (route == 'admin/backup' && req.method == 'GET') {
      if (!_isAdmin(space)) return _json(res, {'error': 'admin only'}, status: HttpStatus.forbidden);
      final f = await backups.daily() ?? backups.latest();
      if (f == null) return _json(res, {'error': 'no_password', 'message': 'GYMMANE_BACKUP_PASSWORD تنظیم نشده است.'}, status: HttpStatus.preconditionFailed);
      res.headers
        ..contentType = ContentType.binary
        ..set('content-disposition', 'attachment; filename="${f.uri.pathSegments.last}"');
      await res.addStream(f.openRead());
      return;
    }
    if (route == 'fonts' && method == 'GET') return _json(res, await _fonts());
    if (route.startsWith('fonts/') && method == 'GET') {
      final name = Uri.decodeComponent(route.substring(6));
      final ok = (await _fonts()).any((f) => f['file'] == name);
      if (!ok) return _json(res, {'error': 'missing'}, status: HttpStatus.notFound);
      res.headers
        ..contentType = ContentType('font', name.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf')
        ..set('cache-control', 'private, max-age=86400');
      await res.addStream(File('${config.dataDir}/fonts/$name').openRead());
      return;
    }
    if (route.startsWith('admin/')) return _admin(req, space, route.substring(6));
    if (route == 'coach/challenges' || route.startsWith('coach/challenges/')) return _challenges(req, space, route.substring(6));
    if (route == 'coach/status' && req.method == 'GET' && _isAdmin(space)) {
      final pending = people.members.where((m) => m.status == 'pending').length;
      res.headers.set('x-gymmane-admin', '1');
      res.headers.set('x-gymmane-pending', '$pending');
    }
    if (route.startsWith('coach/')) return handleCoach(req, space.coach, route.substring(6));
    if (route == 'rev' && method == 'GET') return _json(res, {'rev': store.current.rev});
    if (route == 'state') {
      if (method == 'GET') {
        final now = store.current;
        res.headers
          ..set('x-gymmane-rev', '${now.rev}')
          ..set('x-gymmane-source', now.source);
        if (now.text == null) {
          res.statusCode = HttpStatus.noContent;
          return;
        }
        res.headers.contentType = ContentType.json;
        res.write(now.text);
        return;
      }
      if (method == 'PUT') {
        final bytes = await _body(req, _maxState);
        if (bytes == null) return _json(res, {'error': 'too large'}, status: HttpStatus.requestEntityTooLarge);
        final text = utf8.decode(bytes, allowMalformed: false);
        if (!StateStore.isValid(text)) return _json(res, {'error': 'invalid'}, status: HttpStatus.badRequest);
        final base = int.tryParse(req.headers.value('x-gymmane-base-rev') ?? '');
        final result = await store.write(text, baseRev: base);
        if (result.conflict) return _json(res, {'rev': result.rev}, status: HttpStatus.conflict);
        sync?.changed();
        return _json(res, {'rev': result.rev});
      }
    }
    if (route.startsWith('media/')) {
      final name = Uri.decodeComponent(route.substring(6));
      if (!MediaFiles.validName(name)) return _json(res, {'error': 'name'}, status: HttpStatus.badRequest);
      switch (method) {
        case 'GET' || 'HEAD':
          final bytes = await media.read(name);
          if (bytes == null) return _json(res, {'error': 'missing'}, status: HttpStatus.notFound);
          res.headers
            ..contentType = ContentType.parse(MediaFiles.typeOf(name))
            ..set('cache-control', 'private, max-age=31536000, immutable');
          if (method == 'GET') res.add(bytes);
          return;
        case 'PUT':
          final bytes = await _body(req, _maxMedia);
          if (bytes == null) return _json(res, {'error': 'too large'}, status: HttpStatus.requestEntityTooLarge);
          await media.write(name, bytes);
          sync?.changed();
          return _json(res, {'ok': true});
        case 'DELETE':
          await media.delete(name);
          return _json(res, {'ok': true});
      }
    }
    if (route == 'sync/scan' && method == 'POST') {
      final s = sync;
      if (s == null) return _json(res, {'enabled': false});
      final imported = await s.scan();
      return _json(res, {'imported': imported, 'rev': store.current.rev, ...s.info});
    }
    if (route == 'sync/export' && method == 'POST') {
      final s = sync;
      if (s == null) return _json(res, {'enabled': false});
      return _json(res, {'exported': await s.exportZip(), ...s.info});
    }
    _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
  }

  static const _types = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'mjs': 'text/javascript; charset=utf-8',
    'json': 'application/json; charset=utf-8',
    'css': 'text/css; charset=utf-8',
    'wasm': 'application/wasm',
    'png': 'image/png',
    'jpg': 'image/jpeg',
    'webp': 'image/webp',
    'svg': 'image/svg+xml',
    'ico': 'image/x-icon',
    'ttf': 'font/ttf',
    'otf': 'font/otf',
    'woff2': 'font/woff2',
    'txt': 'text/plain; charset=utf-8',
    'wav': 'audio/wav',
    'mp3': 'audio/mpeg',
    'bin': 'application/octet-stream',
    'frag': 'application/octet-stream',
  };

  Future<void> _static(HttpRequest req, String path, Space? space) async {
    final res = req.response;
    if (req.method != 'GET' && req.method != 'HEAD') {
      res.statusCode = HttpStatus.methodNotAllowed;
      return;
    }
    final person = space?.person;
    if (path == '/${WebFiles.listName}') {
      final build = shared && person == null ? null : await webFiles.of(person);
      if (build == null) {
        // This tells the worker that no app lives at this address; missing files are only a moment.
        final none = shared && person == null;
        if (none) res.headers.set('x-gymmane-app', 'none');
        res.statusCode = none ? HttpStatus.notFound : HttpStatus.serviceUnavailable;
        return;
      }
      final tag = '"${build.id}"';
      res.headers
        ..contentType = ContentType.json
        ..set('cache-control', 'no-cache')
        ..set(HttpHeaders.etagHeader, tag);
      // A proxy that packs the answer may mark or change the tag.
      if (req.headers.value(HttpHeaders.ifNoneMatchHeader)?.contains(build.id) ?? false) {
        res.statusCode = HttpStatus.notModified;
        return;
      }
      if (req.method == 'GET') res.write(build.list);
      return;
    }
    final root = Directory(config.webDir).absolute.path;
    var rel = Uri.decodeComponent(path);
    if (rel.isEmpty || rel.endsWith('/')) rel = '${rel}index.html';
    final parts = rel.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.any((p) => p == '..' || p.startsWith('.'))) {
      res.statusCode = HttpStatus.notFound;
      return;
    }
    var file = File([root, ...parts].join(Platform.pathSeparator));
    if (!await file.exists()) {
      final last = parts.isEmpty ? '' : parts.last;
      if (last.contains('.')) {
        res.statusCode = HttpStatus.notFound;
        return;
      }
      file = File('$root${Platform.pathSeparator}index.html');
      if (!await file.exists()) {
        res.statusCode = HttpStatus.serviceUnavailable;
        res.headers.contentType = ContentType.text;
        res.write('The GymMane web files are missing. Set GYMMANE_WEB to the folder with index.html.');
        return;
      }
    }
    final name = file.uri.pathSegments.last;
    final ext = name.contains('.') ? name.substring(name.lastIndexOf('.') + 1).toLowerCase() : '';
    final stat = await file.stat();
    final modified = stat.modified.toUtc();
    final since = req.headers.ifModifiedSince;
    // These carry the same name in every build, so a browser must not reuse them unasked.
    final code = _codeTypes.contains(ext);
    final own = (name == 'index.html' || (person != null && name == 'manifest.json')) &&
        file.path == '$root${Platform.pathSeparator}$name';
    res.headers
      ..set('content-type', _types[ext] ?? 'application/octet-stream')
      ..set('cache-control', code || own ? 'no-cache' : 'public, max-age=3600')
      ..set('cross-origin-opener-policy', 'same-origin')
      ..set('cross-origin-embedder-policy', 'require-corp')
      ..set('cross-origin-resource-policy', 'same-origin')
      ..set(HttpHeaders.varyHeader, 'accept-encoding');
    final accepts = req.headers[HttpHeaders.acceptEncodingHeader]?.join(',').contains('gzip') ?? false;
    if (own) {
      final build = name == 'index.html' ? await webFiles.of(person) : null;
      final String page;
      if (build != null) {
        page = build.page;
        res.headers.set('x-gymmane-build', build.id);
      } else {
        final text = await file.readAsString();
        page = name == 'manifest.json'
            ? personalManifest(text, person!)
            : serverPage(person == null ? text : personalPage(text, person));
      }
      var bytes = utf8.encode(page);
      if (accepts) {
        bytes = Uint8List.fromList(gzip.encode(bytes));
        res.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
      }
      res.contentLength = bytes.length;
      if (req.method == 'GET') res.add(bytes);
      return;
    }
    res.headers.set(HttpHeaders.lastModifiedHeader, HttpDate.format(modified));
    if (since != null && !modified.isAfter(since.add(const Duration(seconds: 1)))) {
      res.statusCode = HttpStatus.notModified;
      return;
    }
    if (accepts && _packable.contains(ext) && stat.size > 1024) {
      final packed = await _packed(file, modified);
      res.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
      res.contentLength = packed.length;
      if (req.method == 'HEAD') return;
      res.add(packed);
      return;
    }
    res.contentLength = stat.size;
    if (req.method == 'HEAD') return;
    await res.addStream(file.openRead());
  }

  static const _codeTypes = {'html', 'js', 'mjs', 'wasm', 'json', 'bin', 'ttf', 'otf', 'frag'};
  static const _packable = {'html', 'js', 'mjs', 'json', 'css', 'wasm', 'svg', 'txt', 'ttf', 'otf', 'frag', 'bin'};
  final Map<String, (DateTime, List<int>)> _gz = {};

  Future<List<int>> _packed(File file, DateTime modified) async {
    final hit = _gz[file.path];
    if (hit != null && hit.$1 == modified) return hit.$2;
    final bytes = gzip.encode(await file.readAsBytes());
    _gz[file.path] = (modified, bytes);
    return bytes;
  }
}
