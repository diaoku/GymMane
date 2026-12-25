import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'app_data.dart';
import 'config.dart';
import 'passwords.dart';
import 'serial.dart';

/// People who asked to join or were added by the admin, kept in `<data>/people.json`.
/// Anyone can ask to join from the start page; only the admin can let them in. There is no limit.
class Member {
  Member({required this.name, required this.label, required this.password, required this.status, required this.at, this.hashed = true});

  /// The web address, and the folder of their data. Only changed while nothing is stored under it yet.
  String name;
  String label;

  /// The hash from [Passwords]. Readable only in an entry of an older version ([hashed] is false), until
  /// [PeopleStore.hashOld] has run.
  String password;
  bool hashed;

  /// pending, active or disabled.
  String status;
  final String at;

  Person get person => Person(name, label, null, passwordHash: hashed ? password : '');

  // The hash stays in the field older versions read as the password: after going back to one of them nobody
  // gets in with it or with an empty one.
  Map<String, Object?> toJson() =>
      {'name': name, 'label': label, 'password': password, if (hashed) 'hashed': true, 'status': status, 'at': at};

  /// What the admin sees (never the password).
  Map<String, Object?> get public => {'name': name, 'label': label, 'status': status, 'at': at};

  static Member? fromJson(Object? raw) {
    if (raw is! Map || raw['name'] is! String) return null;
    final password = '${raw['password'] ?? ''}';
    return Member(
      name: raw['name'] as String,
      label: '${raw['label'] ?? raw['name']}',
      password: password,
      // An older version that ran in between writes the hash back without the mark.
      hashed: raw['hashed'] == true || Passwords.isHash(password),
      status: const {'pending', 'active', 'disabled'}.contains(raw['status']) ? raw['status'] as String : 'pending',
      at: '${raw['at'] ?? ''}',
    );
  }
}

class PeopleStore {
  PeopleStore(String dataDir) : file = File('$dataDir${Platform.pathSeparator}people.json');

  final File file;
  final List<Member> members = [];
  final Map<String, List<DateTime>> _askedBy = {};

  static const maxPending = 50;

  /// Requests whose password is being hashed. Few, because sign-ins wait in the same queue.
  int _asking = 0;
  static const _maxAsking = 5;

  final _writes = Serial();

  /// The file is there but cannot be read: nobody of it gets in, and it is not written over.
  bool broken = false;

  /// Entries this version does not understand, kept as they are.
  final List<Object?> _other = [];

  Future<void> open() async {
    members.clear();
    _other.clear();
    broken = false;
    if (!await file.exists()) return;
    try {
      for (final m in (jsonDecode(await file.readAsString()) as List)) {
        final x = Member.fromJson(m);
        x == null ? _other.add(m) : members.add(x);
      }
    } catch (_) {
      members.clear();
      _other.clear();
      broken = true;
      stderr.writeln('people.json cannot be read: members cannot sign in until it is repaired.');
    }
  }

  Future<void> save() => _writes.run(() async {
        if (broken) throw StateError('people.json cannot be read');
        await writeWhole(file, const JsonEncoder.withIndent(' ').convert([for (final m in members) m.toJson(), ..._other]));
      });

  /// Replaces the readable passwords of an older version by their hash. Everybody keeps their password.
  Future<void> hashOld() async {
    final old = members.where((m) => !m.hashed).toList();
    if (old.isEmpty) return;
    for (final m in old) {
      // An empty one lets nobody in.
      m.password = m.password.isEmpty ? '' : await Passwords.hash(m.password);
      m.hashed = true;
    }
    await save();
  }

  Member? byName(String name) => members.where((m) => m.name == name).firstOrNull;

  static final _random = Random.secure();

  /// A web address for the name: Latin letters as they are, otherwise "u" and a few random characters.
  String slugFor(String label, Set<String> taken) {
    var base = Person.slug(label);
    if (base.length < 2) base = 'u${List.generate(5, (_) => 'abcdefghjkmnpqrstuvwxyz23456789'[_random.nextInt(31)]).join()}';
    if (base.length > 30) base = base.substring(0, 30);
    var name = base;
    var n = 2;
    while (taken.contains(name) || byName(name) != null) {
      name = '$base$n';
      n++;
    }
    return name;
  }

  /// A request to join. Returns an error message in Persian, or null when it was accepted. [used] gives the names
  /// that belonged to somebody before: a new person of the same name gets another one, and never their data.
  Future<String?> ask(String label, String password,
      {required String ip, required Set<String> taken, Future<Set<String>> Function()? used}) async {
    label = label.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (label.length < 2 || label.length > 40 || nameKey(label).isEmpty) return 'نام باید بین ۲ تا ۴۰ حرف باشد.';
    if (password.length < 6) return 'رمز باید حداقل ۶ حرف باشد.';
    if (password.length > 200) return 'رمز خیلی بلند است.';
    if (broken) return 'فعلاً ثبت درخواست ممکن نیست؛ به مدیر بگویید.';
    // Names that look the same would be one person for everybody who reads or types them.
    bool exists() => members.any((m) => nameKey(m.label) == nameKey(label)) || taken.contains(Person.slug(label));
    const known = 'این نام قبلاً ثبت شده؛ نام دیگری بنویسید.';
    if (exists()) return known;
    final since = DateTime.now().subtract(const Duration(hours: 1));
    final asks = (_askedBy[ip] ??= [])..removeWhere((t) => t.isBefore(since));
    if (asks.length >= 5) return 'درخواست‌های زیادی از این دستگاه فرستاده شده؛ کمی بعد دوباره امتحان کنید.';
    bool full() => members.where((m) => m.status == 'pending').length >= maxPending;
    const wait = 'فعلاً درخواست‌های زیادی در انتظار تایید است؛ بعداً امتحان کنید.';
    if (full() || _asking >= _maxAsking) return wait;
    asks.add(DateTime.now());
    _asking++;
    final String hash;
    try {
      hash = await Passwords.hash(password);
    } finally {
      _asking--;
    }
    final before = await used?.call() ?? const <String>{};
    // All this takes a moment; the same name may have been sent twice.
    if (exists()) return known;
    if (full()) return wait;
    members.add(Member(
      name: slugFor(label, {...taken, ...before}),
      label: label,
      password: hash,
      status: 'pending',
      at: DateTime.now().toUtc().toIso8601String(),
    ));
    await save();
    return null;
  }
}

const _signupStyle = '''
* { box-sizing: border-box; }
html, body { margin: 0; min-height: 100%; background: #0A0A0A; color: #F2EEE9; }
body { display: flex; align-items: center; justify-content: center; min-height: 100vh; padding: 32px 16px;
  font-family: Vazirmatn, Tahoma, -apple-system, "Segoe UI", sans-serif; }
main { width: 100%; max-width: 380px; display: flex; flex-direction: column; align-items: center; text-align: center; }
.icon { width: 72px; height: 72px; border-radius: 16px; }
h1 { margin: 22px 0 6px; font-size: 26px; }
p { margin: 0 0 20px; color: #9C958F; font-size: 14px; line-height: 1.8; }
form { width: 100%; display: flex; flex-direction: column; gap: 10px; }
input { width: 100%; height: 52px; padding: 0 16px; border-radius: 16px; border: 1.5px solid transparent;
  background: #161514; color: #F2EEE9; font: inherit; font-size: 16px; outline: none; }
input:focus { border-color: #D9A184; }
button { height: 52px; margin-top: 6px; border: 0; border-radius: 999px; background: #F2EEE9; color: #0A0A0A;
  font: inherit; font-size: 16px; font-weight: 800; cursor: pointer; }
.err { color: #D97A6C; font-size: 14px; }
.ok { color: #8FC79A; font-size: 15px; line-height: 1.9; }
a { margin-top: 20px; color: #9C958F; font-size: 14px; }
''';

String _esc(String s) => const HtmlEscape().convert(s);

/// The page where a new person asks to join.
String signupPage({String error = '', bool done = false, String label = ''}) => '''<!DOCTYPE html>
<html lang="fa" dir="rtl"><head><meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#0A0A0A"><link rel="icon" type="image/png" href="/favicon.png">
<title>درخواست عضویت</title><style>$_signupStyle</style></head><body><main>
<img class="icon" src="/icons/Icon-192.png" alt="">
<h1>درخواست عضویت</h1>
${done ? '<p class="ok">درخواست ${_esc(label)} ثبت شد ✅<br>وقتی مدیر تایید کند، از صفحه‌ی اول با همین نام و رمز وارد شوید.</p><a href="/">بازگشت</a>' : '''
<p>نام و یک رمز بنویسید. بعد از تایید مدیر می‌توانید وارد شوید و مربی هوشمند با چند سؤال شما را می‌شناسد.</p>
<form method="post" action="/signup">
<input name="label" placeholder="نام (فارسی یا انگلیسی)" value="${_esc(label)}" autocomplete="name" required maxlength="40">
<input type="password" name="password" placeholder="رمز (حداقل ۶ حرف)" autocomplete="new-password" required minlength="6">
<input type="password" name="password2" placeholder="تکرار رمز" autocomplete="new-password" required minlength="6">
${error.isEmpty ? '' : '<div class="err">${_esc(error)}</div>'}
<button type="submit">ارسال درخواست</button></form>
<a href="/">بازگشت</a>'''}
</main></body></html>''';
