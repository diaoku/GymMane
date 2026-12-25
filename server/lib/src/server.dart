import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'ai_access.dart';
import 'coach/coach.dart';
import 'coach/coach_store.dart';
import 'coach/llm.dart';
import 'coach/push.dart';
import 'coach/routes.dart';
import 'config.dart';
import 'media_store.dart';
import 'phone_sync.dart';
import 'pages.dart';
import 'passwords.dart';
import 'backup.dart';
import 'challenges.dart';
import 'people.dart';
import 'serial.dart';
import 'state_store.dart';
import 'web_files.dart';

const serverVersion = '1.1.0';

/// The server must not start like this. [message] says what to change.
class UnsafeStart implements Exception {
  UnsafeStart(this.message);

  final String message;

  @override
  String toString() => message;
}

class Space {
  Space(
      {required this.person,
      required this.dataDir,
      required this.syncDir,
      required this.password,
      required int keepDays,
      required AiSeat access,
      LlmProvider Function(String provider, String key)? providerFor,
      OtherPeople? others})
      : store = StateStore(dataDir, keepDays: keepDays),
        media = MediaFiles('$dataDir/media') {
    coach = Coach(
        store: CoachStore(dataDir),
        state: store,
        media: media,
        access: access,
        providerFor: providerFor,
        others: others,
        person: person?.display ?? '');
  }

  final Person? person;
  final String dataDir;
  final String? syncDir;

  /// Readable: from the server's environment. A member has [Person.passwordHash] instead.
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

  bool get needsPassword => password != null || person?.passwordHash != null;

  // The last password that was right, as a keyed hash that lives only in memory: requests with basic
  // authentication carry it every time and must not pay for the slow hash.
  static final List<int> _key = List<int>.generate(32, (_) => Random.secure().nextInt(256));
  List<int>? _right;
  int _checking = 0;

  /// Whether [given] opens this space. Counts failures; always false while [locked].
  Future<bool> check(String given) async {
    final hash = person?.passwordHash;
    final plain = password;
    if (locked) return false;
    if (hash == null) {
      final ok = plain == null || Passwords.same(utf8.encode(given), utf8.encode(plain));
      if (!ok) failed();
      return ok;
    }
    final quick = Hmac(sha256, _key).convert(utf8.encode(given)).bytes;
    final right = _right;
    if (right != null && Passwords.same(quick, right)) return true;
    if (_fails.length + _checking >= maxFails) return false;
    _checking++;
    try {
      final ok = await Passwords.matches(given, hash);
      ok ? _right = quick : failed();
      return ok;
    } finally {
      _checking--;
    }
  }

  File get _loginKey => File('$dataDir/login.key');

  /// Stops the phone copies and ends every session. The space can be started again.
  Future<void> stop({bool signOut = false}) async {
    sync?.stop();
    if (!signOut) return;
    _token = null;
    _right = null;
    await whenFree(() async {
      if (await _loginKey.exists()) await _loginKey.delete();
    });
  }

  Future<void> start() async {
    await store.open();
    await media.open();
    await coach.open();
    // For a member the cookie comes from the stored hash: a quick hash of the password itself never exists.
    final pass = person?.passwordHash ?? password;
    if (pass != null) {
      final file = _loginKey;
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
  GymManeServer(this.config, {this.providerFor});

  /// Lets tests swap the network provider.
  final LlmProvider Function(String provider, String key)? providerFor;

  final Config config;
  final List<Space> spaces = [];

  /// Spaces of blocked people, to go on with the same documents when they are let in again.
  final Map<String, Space> _parked = {};
  HttpServer? _http;
  Timer? _reminders;
  WebPush? _push;
  late final PeopleStore people = PeopleStore(config.dataDir);
  late final AiAccess ai = AiAccess(config.dataDir, config.coach);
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
    await ai.open();
    spaces
      ..clear()
      ..addAll(await _layout());
    _needAdminPassword();
    for (final s in List.of(spaces)) {
      await s.start();
    }
    await _oldAiSettings();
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
        if (!spaces.contains(s)) continue; // blocked while the others were served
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

  /// Whoever opens the admin's app can let people in, set caps and change the key. Without a password that is only
  /// allowed where nobody else can reach it. In a container the address is always 0.0.0.0, so whether it is really
  /// open to the internet cannot be seen here.
  void _needAdminPassword() {
    final host = config.host.trim();
    if (host == 'localhost' || (InternetAddress.tryParse(host)?.isLoopback ?? false)) return;
    final admin = spaces.where((s) => s.coach.access.isAdmin).firstOrNull;
    if (admin == null || admin.needsPassword) return;
    final name = admin.person?.label;
    throw UnsafeStart('GymMane did not start: the admin${name == null ? '' : ' ($name)'} has no password, and other devices can reach $host.\n'
        '${name == null ? 'Set GYMMANE_PASSWORD.' : 'Write it in GYMMANE_PEOPLE as "$name:password", or set GYMMANE_PASSWORD.'}\n'
        'To use it on this computer only, without a password, set GYMMANE_HOST=127.0.0.1.\n'
        'سرور روشن نشد: مدیر رمز ندارد. اول برایش رمز بگذارید (GYMMANE_PASSWORD).');
  }

  Future<void> stop() async {
    _reminders?.cancel();
    for (final s in List.of(spaces)) {
      s.sync?.stop();
    }
    await _http?.close(force: true);
    await webFiles.settled;
  }

  /// The first start with ai.json takes over what the admin had set in his own coach settings.
  Future<void> _oldAiSettings() async {
    if (ai.broken) return;
    final mark = File('${config.dataDir}/owner.txt');
    final owner = shared ? _owner : (await mark.exists() ? (await mark.readAsString()).trim() : '');
    if (owner.isNotEmpty) await ai.moveSolo(owner);
    final admin = spaces.where((s) => s.coach.access.isAdmin).firstOrNull;
    if (admin == null) return;
    await ai.takeOver(admin.coach.store);
    await _dropKeyCopies();
  }

  /// The admin may have typed the same key in a friend's app: once shared, it stays only in ai.json.
  Future<void> _dropKeyCopies() async {
    final names = {if (shared) ..._names else AiAccess.solo};
    final stores = {for (final name in names) name: _storeOf(name)};
    // Folders of people who are no longer on the list too.
    final folders = Directory('${config.dataDir}/people');
    if (await folders.exists()) {
      await for (final d in folders.list()) {
        final name = d.uri.pathSegments.lastWhere((p) => p.isNotEmpty);
        if (d is Directory && !names.contains(name)) stores[name] = CoachStore(d.path);
      }
    }
    for (final MapEntry(key: name, value: store) in stores.entries) {
      try {
        if (await ai.dropCopies(store)) {
          stdout.writeln('A copy of the shared AI key was removed from the coach settings of $name.');
        }
      } on FileSystemException catch (_) {}
    }
  }

  /// Names whose data, cap or place in a challenge is still here although they may be on no list any more.
  Future<Set<String>> _usedNames() async => {
        _owner,
        ...await _folders(),
        ...ai.names,
        for (final c in challenges.list) ...[...Challenges.membersOf(c), '${c['by']}'],
      };

  Future<Set<String>> _folders() async {
    final dir = Directory('${config.dataDir}/people');
    if (!await dir.exists()) return const {};
    return {
      await for (final d in dir.list()) d.uri.pathSegments.lastWhere((p) => p.isNotEmpty).toLowerCase(),
    };
  }

  Iterable<String> get _names => {for (final p in config.people) p.name, for (final m in people.members) m.name};

  /// The documents of anybody, blocked people included. A loaded space must always use its own store.
  CoachStore _storeOf(String name) {
    final space = shared ? spaceOf(name) ?? _parked[name] : spaces.first;
    return space?.coach.store ?? CoachStore(_dirOf(name));
  }

  String _dirOf(String name) => !shared || name == _owner ? config.dataDir : '${config.dataDir}/people/$name';

  /// Approved and not blocked, read live. The admin always is.
  bool _allowed(String name) {
    if (!shared || name == _owner) return true;
    if (config.people.any((p) => p.name == name)) return !ai.broken && !ai.of(name).blocked;
    return people.byName(name)?.status == 'active';
  }

  Future<List<Space>> _layout() async {
    if (!shared) {
      // Passwords from when it was shared: not readable in the file or its backups either.
      final old = PeopleStore(config.dataDir);
      await old.open();
      await old.hashOld();
      return [
        Space(
            person: null,
            dataDir: config.dataDir,
            syncDir: config.syncDir,
            password: config.password,
            keepDays: config.keepDays,
            access: AiSeat(ai, AiAccess.solo),
            providerFor: providerFor),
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
    ai.admin = owner;
    await people.open();
    // Before the daily backup and before anybody signs in.
    await people.hashOld();
    return [
      for (final p in config.people)
        if (_allowed(p.name)) _spaceFor(p),
      for (final m in people.members)
        if (m.status == 'active' && !config.people.any((p) => p.name == m.name) && !taken.contains(m.name)) _spaceFor(m.person),
    ];
  }

  Space _spaceFor(Person p) {
    final own = p.name == _owner;
    final dir = _dirOf(p.name);
    return Space(
        person: p,
        dataDir: dir,
        syncDir: config.syncDir == null ? null : (own ? config.syncDir : '$dir/sync'),
        password: p.passwordHash != null ? null : p.password ?? config.password,
        keepDays: config.keepDays,
        access: AiSeat(ai, p.name, allowed: () => _allowed(p.name)),
        providerFor: providerFor,
        others: (self) => [for (final s in spaces) if (s.coach.access.name != self) s.coach]);
  }

  /// Group challenges: list, create, join, leave. Members see the standings; everybody else only the title, the rule
  /// and how many take part.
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
      final members = Challenges.membersOf(c);
      final joined = members.contains(me);
      final standings = <Map<String, Object?>>[];
      for (final name in joined ? members : const <String>[]) {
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
        var done = 0, streak = 0, open = 0;
        for (var i = 0; i < upTo; i++) {
          final ok = Challenges.dayResult(c, DateTime(start.year, start.month, start.day + i), state, checkins, habits);
          if (ok == null) {
            open++; // nobody knows: neither done nor a break
          } else if (ok) {
            done++;
            streak++;
          } else if (i < upTo - pending) {
            streak = 0;
          }
        }
        standings.add({'name': name, 'label': s.person?.display ?? name, 'done': done, 'streak': streak, 'open': open, 'me': name == me});
      }
      standings.sort((a, b) => (b['done'] as int).compareTo(a['done'] as int));
      out.add({
        for (final k in ['id', 'title', 'kind', 'target', 'start', 'days', if (joined) ...['by', 'members']]) k: c[k],
        'elapsed': upTo.clamp(0, days),
        'count': members.length,
        'joined': joined,
        'standings': standings,
      });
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

  bool _isAdmin(Space space) => space.coach.access.isAdmin;

  /// Everybody with their cap and their use of this month: first who waits for something from the admin.
  Future<Map<String, Object?>> _peopleList() async {
    Future<Map<String, Object?>> row(Map<String, Object?> base) async {
      final name = '${base['name']}';
      final seat = AiSeat(ai, name, allowed: () => _allowed(name));
      final p = seat.person;
      final pending = base['status'] == 'pending';
      final store = _storeOf(name);
      final used = pending ? const <Object?>[] : await store.readList('usage');
      final damaged = store.damaged('usage');
      final use = Coach.usageOf(used, seat, damaged: damaged);
      final oldKeys = pending ? null : (await store.readMap('settings'))['keys'];
      return {
        ...base,
        if (seat.isAdmin) 'admin': true,
        'ai': p.on,
        'cap': p.cap,
        'currency': p.currency.isEmpty ? ai.currency : p.currency,
        'friday': p.friday,
        'needsCap': !pending && base['status'] == 'active' && (seat.cap == null || damaged),
        // A key they typed in an older version; nothing uses it.
        'oldKey': oldKeys is Map && oldKeys.isNotEmpty,
        'usage': {for (final k in const ['month', 'usd', 'toman', 'tokens', 'calls', 'estimated', 'left', 'blocked']) k: use[k]},
      };
    }

    final all = [
      if (!shared) await row({'name': AiAccess.solo, 'label': 'شما', 'status': 'active', 'fixed': true}),
      for (final p in config.people)
        await row({'name': p.name, 'label': p.label, 'status': _allowed(p.name) ? 'active' : 'disabled', 'fixed': true}),
      for (final m in List.of(people.members))
        if (!config.people.any((p) => p.name == m.name)) await row(m.public),
    ];
    int rank(Map<String, Object?> p) => p['status'] == 'pending' ? 0 : p['needsCap'] == true ? 1 : 2;
    return {
      'admin': ai.admin,
      'currency': ai.currency,
      'people': [for (var i = 0; i < 3; i++) ...all.where((p) => rank(p) == i)],
    };
  }

  /// Admin: the shared AI account, and people with their approval, cap and switches.
  Future<void> _admin(HttpRequest req, Space space, String route) async {
    if (!_isAdmin(space)) return _json(req.response, {'error': 'admin only'}, status: HttpStatus.forbidden);
    try {
      if (req.method == 'GET') return await _adminRoute(req, route, const {});
      final Map<String, Object?> body;
      try {
        body = (jsonDecode(utf8.decode(await _body(req, 65536) ?? const [])) as Map).cast<String, Object?>();
      } catch (_) {
        throw CoachError('bad_body', 'درخواست خوانده نشد؛ چیزی تغییر نکرد.');
      }
      await _adminWork.run(() => _adminRoute(req, route, body));
    } on CoachError catch (e) {
      _json(req.response, {'error': e.code, 'message': e.message}, status: e.status);
    }
  }

  /// One change at a time: letting somebody in and blocking them must not overlap.
  final _adminWork = Serial();

  Future<void> _adminRoute(HttpRequest req, String route, Map<String, Object?> body) async {
    final res = req.response;
    if (req.method == 'GET') {
      if (route == 'people') return _json(res, await _peopleList());
      if (route == 'ai') return _json(res, ai.public(forAdmin: true));
      return _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
    }
    if (route == 'ai' && req.method == 'PUT') {
      await ai.change(body);
      if (body['keys'] != null) await _dropKeyCopies();
      return _json(res, ai.public(forAdmin: true));
    }
    if (req.method != 'POST') return _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
    final name = '${body['name'] ?? ''}';
    final fixed = shared ? config.people.where((p) => p.name == name).firstOrNull : null;
    final m = fixed == null ? people.byName(name) : null;
    if (m == null && fixed == null && name != ai.admin) return _json(res, {'error': 'unknown'}, status: HttpStatus.notFound);
    Never refuse(String code, String message) => throw CoachError(code, message);
    bool? flag(String key) {
      final v = body[key];
      if (v != null && v is! bool) refuse(key, 'مقدار «$key» درست نیست.');
      return v as bool?;
    }

    switch (route) {
      case 'people/approve':
        if (m == null || m.status == 'active') refuse('active', 'این فرد از قبل فعال است.');
        final on = flag('ai');
        if (on == null) refuse('ai', 'مشخص کنید هوش مصنوعی برای این فرد روشن باشد یا نه.');
        final friday = flag('friday');
        final cap = ai.checkCap(body['cap'], body['currency']);
        // Asked with an older version, or somebody of this name was removed meanwhile.
        if (m.status == 'pending' && (name == _owner || (await _folders()).contains(name) || challenges.list.any((c) => Challenges.membersOf(c).contains(name)))) {
          m.name = people.slugFor(m.label, {..._taken, for (final p in config.people) p.name, ...await _usedNames()});
          await _savePeople(() => m.name = name);
        }
        await Coach.saveCap(ai, m.name, _storeOf(m.name), cap: cap, on: on, friday: friday);
        await _letIn(m);
      case 'people/ai':
        if (m?.status == 'pending') refuse('pending', 'اول درخواست این فرد را تایید کنید.');
        final cap = body['cap'] == null ? null : ai.checkCap(body['cap'], body['currency']);
        final on = flag('ai'), friday = flag('friday');
        if (cap == null && on == null && friday == null) refuse('empty', 'چیزی برای تغییر فرستاده نشد.');
        await Coach.saveCap(ai, name, _storeOf(name), cap: cap, on: on, friday: friday);
      case 'people/enable':
        if (fixed != null) {
          await ai.setPerson(name, blocked: false);
          await _openSpace(fixed);
        } else if (m != null && m.status == 'disabled') {
          // Otherwise a request could get in this way without a cap.
          if (ai.of(name).cap == null) refuse('cap', 'اول سقف ماهانه را تعیین و درخواست را تایید کنید.');
          await _letIn(m);
        } else if (m?.status == 'pending') {
          refuse('pending', 'اول درخواست این فرد را تایید کنید.');
        }
      case 'people/disable':
        if (name == ai.admin) refuse('admin', 'مدیر را نمی‌شود مسدود کرد.');
        if (fixed != null) {
          await ai.setPerson(name, blocked: true);
        } else if (m!.status == 'active') {
          m.status = 'disabled';
          await _savePeople(() => m.status = 'active');
        } else if (m.status == 'pending') {
          refuse('pending', 'این درخواست هنوز تایید نشده؛ می‌توانید آن را رد کنید.');
        }
        final s = spaceOf(name);
        if (s != null) {
          _parked[name] = s;
          spaces.remove(s);
          await s.stop(signOut: true);
        }
      case 'people/reject':
        if (m == null || m.status != 'pending') refuse('only_pending', 'فقط درخواست تاییدنشده را می‌شود رد کرد.');
        people.members.remove(m);
        await _savePeople(() => people.members.add(m));
      default:
        return _json(res, {'error': 'not found'}, status: HttpStatus.notFound);
    }
    return _json(res, {'ok': true, ...await _peopleList()});
  }

  /// What was not saved must not stay in memory either.
  Future<void> _savePeople(void Function() undo) async {
    try {
      await people.save();
    } catch (_) {
      undo();
      rethrow;
    }
  }

  Future<void> _letIn(Member m) async {
    final before = m.status;
    m.status = 'active';
    await _savePeople(() => m.status = before);
    await _openSpace(m.person);
  }

  Future<void> _openSpace(Person p) async {
    if (spaceOf(p.name) != null) return;
    final s = _parked[p.name] ?? _spaceFor(p);
    await s.start();
    s.coach.push = _push;
    _parked.remove(p.name);
    spaces.add(s);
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
        taken: {..._taken, for (final p in config.people) p.name, for (final s in spaces) s.person?.name ?? ''},
        used: _usedNames);
    if (error != null) {
      res.write(signupPage(error: error, label: label));
      return;
    }
    res.write(signupPage(done: true, label: label.trim()));
    final admin = spaceOf(_owner);
    if (admin != null) unawaited(admin.coach.notify('درخواست عضویت', '${label.trim()} می‌خواهد عضو شود. برای تعیین سقف و تایید بزنید.', tag: 'signup', url: './?open=coach/admin'));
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
      if (parts.length > 1 && parts[1] == 'api' && _names.contains(parts.first.toLowerCase())) {
        // Waiting or blocked. 401 makes an open app load again, which ends on the start page.
        return _json(res, {'error': 'not_allowed', 'message': 'دسترسی شما فعال نیست؛ با مدیر صحبت کنید.'},
            status: HttpStatus.unauthorized);
      }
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
    if (!await _authorized(req, space)) {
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
    final locked = space.needsPassword;
    if (locked && space.locked) return _loginPage(res, space);
    if (locked && !await space.check(given)) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return _loginPage(res, space, wrong: true);
    }
    // Null when the person was blocked in this moment.
    final token = space.token;
    if (locked && token != null) _setCookie(req, space, token, 400 * 24 * 3600);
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

  Future<bool> _authorized(HttpRequest req, Space space) async {
    if (!space.needsPassword) return true;
    final token = space.token;
    for (final line in req.headers[HttpHeaders.cookieHeader] ?? const <String>[]) {
      for (final part in line.split(';')) {
        final eq = part.indexOf('=');
        if (eq < 0 || part.substring(0, eq).trim() != space.cookie) continue;
        if (token != null && Passwords.same(utf8.encode(part.substring(eq + 1).trim()), utf8.encode(token))) return true;
      }
    }
    final header = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (!header.toLowerCase().startsWith('basic ')) return false;
    final String given;
    try {
      final decoded = utf8.decode(base64.decode(header.substring(6).trim()));
      given = decoded.contains(':') ? decoded.substring(decoded.indexOf(':') + 1) : decoded;
    } catch (_) {
      return false;
    }
    return space.check(given);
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
        'auth': space.needsPassword,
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
    if (route.startsWith('coach/')) {
      await handleCoach(req, space.coach, route.substring(6));
      // The admin may have typed the key on the old settings page.
      if (route == 'coach/settings' && method == 'PUT' && _isAdmin(space)) await _adminWork.run(_dropKeyCopies);
      return;
    }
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

  static const _secrets = {AiAccess.fileName, AiAccess.useFileName, 'people.json', 'login.key', 'vapid.json'};

  /// Keys and personal data are never served, not even when the web files lie in the data folder itself.
  bool _private(String root, List<String> parts) {
    final names = [for (final p in parts) p.toLowerCase()];
    if (names.any((n) => _secrets.any(n.startsWith))) return true;
    final data = Directory(config.dataDir).absolute.path;
    String plain(String p) => '${p.replaceAll('\\', '/').toLowerCase()}/'.replaceAll(RegExp('/+'), '/');
    if (plain(data) != plain(root)) {
      // The data folder may lie in the web folder; the other way round the web files stay public.
      return plain(data).startsWith(plain(root)) && '${plain(root)}${names.join('/')}/'.startsWith(plain(data));
    }
    return const {'coach', 'people', 'history', 'backups', 'media', 'sync', 'fonts'}.contains(names.firstOrNull) ||
        (names.length == 1 && RegExp(r'^(state|sync|owner|challenges)\b').hasMatch(names.single));
  }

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
    // The last three mean another file on Windows.
    if (parts.any((p) => p.startsWith('.') || p.endsWith('.') || p.endsWith(' ') || p.contains(RegExp(r'[\\:]'))) || _private(root, parts)) {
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
