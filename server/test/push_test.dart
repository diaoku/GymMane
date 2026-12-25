import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:gymmane_server/gymmane_server.dart';
import 'package:gymmane_server/src/coach/push.dart';
import 'package:pointycastle/export.dart';
import 'package:test/test.dart';

Uint8List _hmac(List<int> k, List<int> d) => Uint8List.fromList(crypto.Hmac(crypto.sha256, k).convert(d).bytes);

Uint8List _b32(BigInt v) {
  final out = Uint8List(32);
  for (var i = 31; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v = v >> 8;
  }
  return out;
}

class _FakePush implements WebPush {
  final sent = <Map<String, Object?>>[];

  /// Endpoint → what happens instead of a normal answer.
  final Map<Object?, Future<int> Function()> answers = {};

  @override
  String get publicKeyBase64 => 'key';

  @override
  Future<int> send(Map subscription, Map<String, Object?> message, {int ttl = 0, String urgency = ''}) async {
    sent.add(message);
    return await answers[subscription['endpoint']]?.call() ?? 201;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('reminders', () {
    late Directory tmp;
    late StateStore state;
    late Coach coach;
    late _FakePush push;

    // Local wall clock of the person; tz is 0 in these tests.
    final monday = DateTime.utc(2026, 12, 21);

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('reminders');
      state = StateStore(tmp.path);
      await state.open();
      coach = Coach(store: CoachStore(tmp.path), state: state, media: MediaFiles('${tmp.path}/media'), env: const CoachKeys());
      await coach.open();
      push = _FakePush();
      coach.push = push;
      await coach.store.write('push', <String, Object?>{
        'subs': [
          {'endpoint': 'https://push.test/1', 'keys': {'p256dh': 'x', 'auth': 'y'}},
        ],
        'reminders': {'tz': 0, 'waterEvery': 0},
      });
    });

    tearDown(() => tmp.delete(recursive: true));

    Future<List<Map<String, Object?>>> tickAt(int day, int hour, [int minute = 0]) async {
      push.sent.clear();
      await coach.tick(monday.add(Duration(days: day, hours: hour, minutes: minute)));
      return [...push.sent];
    }

    List<Object?> tags(List<Map<String, Object?>> sent) => [for (final m in sent) m['tag']];

    test('every reminder opens its page', () async {
      final friday = DateTime(2026, 12, 25, 12);
      await state.write(jsonEncode({
        'bodyweight': [
          for (var i = 0; i < 5; i++) {'d': friday.subtract(Duration(days: i * 4)).toIso8601String(), 'kg': 80 + i * 0.6},
        ],
        'nutrition': {
          'goalsSet': true,
          'goals': {'k': 2500, 'p': 150, 'c': 300, 'f': 70},
          'log': [
            for (var i = 1; i <= 14; i++) {'at': friday.subtract(Duration(days: i)).toIso8601String(), 'ml': 'dinner', 'm': {'k': 2400}},
          ],
          'supps': [
            {'id': 's1', 'n': 'کراتین', 'at': 9 * 60},
          ],
        },
      }));
      await coach.editMemory({'profile': {'تغییر وزن هفتگی (کیلو)': '0.5'}});
      await coach.saveReminders({'waterEvery': 2});
      await coach.store.write('habits', {'quit': {'active': true, 'quitDate': '2026-12-01', 'perDay': 10}});
      await coach.store.write('plans', <String, Object?>{
        'week': {
          'days': [
            for (var w = 1; w <= 7; w++)
              for (final slot in ['am', 'pm']) {'weekday': w, 'slot': slot, 'type': 'strength', 'title': 'پا'},
          ],
          'nutrition': <String, Object?>{'kcal': 2500, 'carbs_g': 300, 'fat_g': 70},
        },
      });
      await coach.store.write('meals', {
        'week': {
          'days': [
            for (var w = 1; w <= 7; w++)
              {
                'weekday': w,
                'meals': [
                  {'slot': 'lunch', 'time': '13:00', 'title_fa': 'ناهار', 'items': []},
                ],
              },
          ],
        },
      });

      final open = <String, Set<Object?>>{};
      for (var day = 0; day < 7; day++) {
        for (var minute = 0; minute < 24 * 60; minute += 5) {
          for (final m in await tickAt(day, 0, minute)) {
            (open['${m['tag']}'.replaceAll(RegExp(r'_\d+$'), '')] ??= {}).add(m['url']);
          }
        }
      }
      const pages = {
        'checkin': 'today',
        'train_am': 'today',
        'train_pm': 'today',
        'meal_lunch': 'today',
        'water': 'today',
        'missed': 'today',
        'bed': 'today',
        'supp': 'food',
        'calories': 'food',
        'quit': 'coach/habits',
        'blood': 'coach/health',
        'tests': 'coach/tests',
        'report': 'coach/report',
      };
      expect(open, {for (final p in pages.entries) p.key: {'./?open=${p.value}'}});
    });

    test("supplements of the app are reminded until they are taken", () async {
      Future<void> save(Map<String, Object?> nutrition, {int cutoff = 0}) =>
          state.write(jsonEncode({'dayCutoff': cutoff, 'nutrition': nutrition}));
      final supps = [
        {'id': 'a', 'n': 'کراتین', 'q': 5, 'un': 'g', 'at': 600},
        {'id': 'b', 'n': 'امگا ۳', 'd': 'یک عدد'}, // uses the common reminder time
        {'id': 'c', 'n': 'قدیمی', 'at': 600},
        {'id': 'd', 'n': 'سه‌شنبه‌ها', 'at': 600, 'w': 1 << DateTime.tuesday},
        {'id': 'e', 'n': 'یک روز در میان', 'at': 600, 'e': 2, 'f': '2026-12-20'},
        {'id': 'f', 'n': 'تمام‌شده', 'at': 600, 'u': '2026-12-20'},
        {'id': 'g', 'n': 'قانون قبلی', 'at': 600, 'h': [{'u': '2026-12-21', 'w': 1 << DateTime.sunday}]},
      ];
      await save({'supps': supps, 'suppAt': 600, 'suppArch': ['c']});
      expect((await tickAt(0, 10)).single['body'], 'کراتین 5 گرم، امگا ۳ یک عدد');
      expect(await tickAt(0, 10, 5), isEmpty, reason: 'once a day');
      expect((await tickAt(1, 10)).single['body'], 'کراتین 5 گرم، امگا ۳ یک عدد، سه‌شنبه‌ها، یک روز در میان، قانون قبلی');

      await save({'supps': supps, 'suppAt': 600, 'suppArch': ['c'], 'taken': {'2026-12-23': ['a', 'g']}});
      expect((await tickAt(2, 10)).single['body'], 'امگا ۳ یک عدد');
      await save({'supps': supps.take(1).toList(), 'betaOff': true});
      expect(await tickAt(3, 10), isEmpty);

      // The old free text still works, joins the same minute, and does not repeat a supplement of the app.
      await coach.saveReminders({'supplements': 'کراتین 10:00، زینک 10:00، 15:00'});
      await save({'supps': supps.take(1).toList()});
      expect((await tickAt(4, 10)).single['body'], 'کراتین 5 گرم، زینک');
      expect((await tickAt(4, 15)).single['body'], 'وقت مکمل‌هاست.');
      await save({'supps': supps.take(1).toList(), 'taken': {'2026-12-26': ['a']}});
      expect((await tickAt(5, 10)).where((m) => m['tag'] == 'supp_600').single['body'], 'زینک');

      // At 01:00 with the day starting at 04:00 the app still marks the day before.
      await coach.saveReminders({'supplements': '15:00'});
      final night = [{'id': 'n', 'n': 'منیزیم', 'at': 60}];
      await save({'supps': night, 'taken': {'2026-12-27': ['n']}}, cutoff: 4);
      expect(await tickAt(7, 1), isEmpty);
      await save({'supps': night, 'taken': {'2026-12-28': ['n']}}, cutoff: 4);
      expect((await tickAt(7, 1)).single['body'], 'منیزیم');
    });

    test('a meal that is already logged is not reminded', () async {
      await coach.store.write('meals', {
        'week': {
          'days': [
            for (var w = 1; w <= 7; w++)
              {
                'weekday': w,
                'meals': [
                  for (final (slot, time) in [('lunch', '13:00'), ('snack', '16:00'), ('pre_workout', '18:00')])
                    {'slot': slot, 'time': time, 'items': []},
                ],
              },
          ],
        },
      });
      Future<void> log(List<String> slots, String at) => state.write(jsonEncode({
            'nutrition': {
              'log': [for (final s in slots) {'id': s, 'at': at, 'ml': s, 'n': 'x'}],
            },
          }));
      await log(['snacks'], '2026-12-21T12:00:00.000');
      expect(tags(await tickAt(0, 13)), ['meal_lunch_780']);
      expect(await tickAt(0, 16), isEmpty);
      await log(['lunch', 'pre_workout'], '2026-12-22T12:00:00.000');
      expect(await tickAt(1, 13), isEmpty);
      expect(tags(await tickAt(1, 16)), ['meal_snack_960']);
      expect(await tickAt(1, 18), isEmpty);
      expect(tags(await tickAt(2, 13)), ['meal_lunch_780'], reason: "yesterday's lunch does not count");
    });

    test('times and supplements typed with Persian digits work', () async {
      await coach.saveReminders({'supplements': '۰۹:۰۰ کراتین ۵ گرم، ٢٢:٠٠ منیزیم'});
      expect((await tickAt(0, 9)).single['body'], 'کراتین ۵ گرم');
      expect(((await tickAt(0, 22)).where((m) => m['tag'] == 'supp_1320')).single['body'], 'منیزیم');
      await coach.store.write('meals', {
        'week': {
          'days': [
            {'weekday': 2, 'meals': [{'slot': 'lunch', 'time': '۱۳:۰۰', 'items': []}]},
          ],
        },
      });
      expect(tags(await tickAt(1, 13)), ['meal_lunch_780']);
    });

    test('the free text with a dose is the same supplement as in the app', () async {
      Future<void> save(List<String> taken) => state.write(jsonEncode({
            'nutrition': {
              'supps': [{'id': 'a', 'n': 'کراتین', 'q': 5, 'un': 'g', 'at': 540}],
              'taken': {for (final d in const ['2026-12-21', '2026-12-22', '2026-12-23']) d: taken},
            },
          }));
      await coach.saveReminders({'supplements': '09:00 کراتین ۵ گرم'});
      await save([]);
      expect((await tickAt(0, 9)).single['body'], 'کراتین 5 گرم');
      await save(['a']);
      expect(await tickAt(1, 9), isEmpty);
      // Another product whose name only starts the same is still reminded.
      await coach.saveReminders({'supplements': '09:00 کراتین هیدروکلراید'});
      expect((await tickAt(2, 9)).single['body'], 'کراتین هیدروکلراید');
    });

    test('a workout belongs to the day it started, and an open one is not missed', () async {
      await coach.store.write('plans', <String, Object?>{
        'week': {
          'days': [
            for (var w = 1; w <= 7; w++) {'weekday': w, 'type': 'strength', 'title': 'پا'},
          ],
        },
      });
      Future<List<Object?>> missed(int day, Map<String, Object?> app) async {
        await state.write(jsonEncode(app));
        return [for (final t in tags(await tickAt(day, 21))) if (t == 'missed') t];
      }

      final late = {
        'sessions': [{'d': '2026-12-22T00:30:00.000', 'dur': 3600, 'ex': []}],
      };
      expect(await missed(0, late), isEmpty);
      expect(await missed(1, late), ['missed'], reason: "it was Monday's workout");
      expect(await missed(2, {'live': {}, 'liveStart': '2026-12-23T20:15:00.000'}), isEmpty, reason: 'training right now');
      expect(await missed(3, {'live': {}, 'liveStart': '2026-12-24T08:00:00.000'}), ['missed'], reason: 'left open since the morning');
      expect(await missed(4, {'live': {}, 'livePaused': true}), ['missed']);
    });

    test('a slow or broken device does not repeat the reminders of the others', () async {
      final slow = Completer<int>();
      final doc = await coach.store.readMap('push');
      doc['subs'] = [
        for (final n in ['bad', 'gone', 'ok', 'slow']) {'endpoint': n, 'keys': {}},
      ];
      await coach.store.write('push', doc);
      push.answers['bad'] = () => throw const FormatException('bad key');
      push.answers['gone'] = () async => 410;
      push.answers['slow'] = () => slow.future;
      final first = coach.tick(monday.add(const Duration(hours: 8)));
      for (var i = 0; i < 200 && push.sent.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(push.sent.length, 4);
      await coach.tick(monday.add(const Duration(hours: 8, minutes: 1)));
      expect(push.sent.length, 4, reason: 'the first round is still being sent');
      await coach.subscribe({'endpoint': 'https://push.test/new', 'keys': {'p256dh': 'x', 'auth': 'y'}});
      slow.complete(201);
      await first;
      final left = [for (final s in (await coach.store.readMap('push'))['subs'] as List) (s as Map)['endpoint']];
      expect(left, ['bad', 'ok', 'slow', 'https://push.test/new']);
    });

    test('broken app data does not stop the other reminders', () async {
      await state.write(jsonEncode({
        'dayCutoff': 'x',
        'sessions': {},
        'nutrition': {'supps': [1, {'n': 'x', 'at': 'y'}, {'n': 'z', 'at': 480, 'w': 'a', 'f': 3, 'h': [2]}], 'taken': [], 'log': 'x'},
      }));
      expect(tags(await tickAt(0, 8)), ['checkin', 'supp_480']);
    });
  });

  final curve = ECCurve_prime256v1();

  test('a browser can decrypt the push message (RFC 8291)', () {
    final r = Random.secure();
    final rnd = FortunaRandom()..seed(KeyParameter(Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)))));
    final pair = (ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(curve), rnd))).generateKeyPair();
    final uaPriv = pair.privateKey;
    final uaPub = pair.publicKey.Q!.getEncoded(false);
    final auth = Uint8List.fromList(List.generate(16, (_) => r.nextInt(256)));

    final msg = utf8.encode(jsonEncode({'title': 'سلام', 'body': 'تمرین عصر'}));
    final enc = WebPush.encrypt(msg, WebPush.b64(uaPub), WebPush.b64(auth));

    final salt = enc.sublist(0, 16);
    final idlen = enc[20];
    final asPub = enc.sublist(21, 21 + idlen);
    final cipherText = enc.sublist(21 + idlen);
    final shared = _b32((curve.curve.decodePoint(asPub)! * uaPriv.d)!.x!.toBigInteger()!);
    final ikm = _hmac(_hmac(auth, shared), [...utf8.encode('WebPush: info'), 0, ...uaPub, ...asPub, 1]);
    final prk = _hmac(salt, ikm);
    final cek = _hmac(prk, [...utf8.encode('Content-Encoding: aes128gcm'), 0, 1]).sublist(0, 16);
    final nonce = _hmac(prk, [...utf8.encode('Content-Encoding: nonce'), 0, 1]).sublist(0, 12);
    final gcm = GCMBlockCipher(AESEngine())..init(false, AEADParameters(KeyParameter(cek), 128, nonce, Uint8List(0)));
    final plain = gcm.process(cipherText);
    expect(plain.last, 2);
    expect(utf8.decode(plain.sublist(0, plain.length - 1)), utf8.decode(msg));
  });

  test('VAPID token is a valid ES256 JWT for the push service', () async {
    final dir = await Directory.systemTemp.createTemp('vapid');
    try {
      final wp = await WebPush.open(File('${dir.path}/vapid.json'));
      final again = await WebPush.open(File('${dir.path}/vapid.json'));
      expect(again.publicKeyBase64, wp.publicKeyBase64, reason: 'the key pair is kept');
      final token = wp.vapidToken('https://web.push.apple.com');
      final parts = token.split('.');
      final claims = jsonDecode(utf8.decode(WebPush.unb64(parts[1]))) as Map;
      expect(claims['aud'], 'https://web.push.apple.com');
      final sig = WebPush.unb64(parts[2]);
      BigInt big(List<int> b) => b.fold(BigInt.zero, (a, x) => (a << 8) | BigInt.from(x));
      final pub = ECPublicKey(curve.curve.decodePoint(wp.publicKey), curve);
      final verifier = ECDSASigner(SHA256Digest())..init(false, PublicKeyParameter<ECPublicKey>(pub));
      final ok = verifier.verifySignature(
          Uint8List.fromList(utf8.encode('${parts[0]}.${parts[1]}')), ECSignature(big(sig.sublist(0, 32)), big(sig.sublist(32))));
      expect(ok, isTrue);
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
