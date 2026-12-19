import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart';

/// Web Push (RFC 8030) with message encryption (RFC 8291, aes128gcm) and VAPID (RFC 8292).
class WebPush {
  WebPush._(this._private, this.publicKey, {required this.subject});

  final ECPrivateKey _private;

  /// Uncompressed P-256 public key (65 bytes), given to the browser as `applicationServerKey`.
  final Uint8List publicKey;

  /// Contact for the push services (a mailto: or https: URL).
  final String subject;

  static final _curve = ECCurve_prime256v1();

  String get publicKeyBase64 => b64(publicKey);

  /// Loads the server's VAPID key pair from [file], creating it the first time.
  static Future<WebPush> open(File file, {String subject = 'https://github.com/diaoku/GymMane'}) async {
    if (await file.exists()) {
      try {
        final j = jsonDecode(await file.readAsString()) as Map;
        final d = BigInt.parse(j['d'] as String, radix: 16);
        final priv = ECPrivateKey(d, _curve);
        return WebPush._(priv, _publicOf(priv), subject: subject);
      } catch (_) {}
    }
    final pair = _generate();
    final priv = pair.privateKey as ECPrivateKey;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'d': priv.d!.toRadixString(16)}), flush: true);
    return WebPush._(priv, _publicOf(priv), subject: subject);
  }

  static Uint8List _publicOf(ECPrivateKey priv) => (_curve.G * priv.d)!.getEncoded(false);

  static SecureRandom _random() {
    final r = Random.secure();
    return FortunaRandom()..seed(KeyParameter(Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)))));
  }

  static AsymmetricKeyPair<PublicKey, PrivateKey> _generate() {
    final gen = ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(_curve), _random()));
    return gen.generateKeyPair();
  }

  static String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

  static Uint8List unb64(String s) => base64Url.decode(s + '=' * ((4 - s.length % 4) % 4));

  static Uint8List _hmac(List<int> key, List<int> data) =>
      Uint8List.fromList(crypto.Hmac(crypto.sha256, key).convert(data).bytes);

  static Uint8List _bigTo32(BigInt v) {
    final out = Uint8List(32);
    var x = v;
    for (var i = 31; i >= 0; i--) {
      out[i] = (x & BigInt.from(0xff)).toInt();
      x = x >> 8;
    }
    return out;
  }

  /// Encrypts [payload] for a subscription's `p256dh` and `auth` keys (RFC 8291).
  static Uint8List encrypt(List<int> payload, String p256dh, String auth) {
    final uaPublic = unb64(p256dh);
    final authSecret = unb64(auth);
    final pair = _generate();
    final asPriv = pair.privateKey as ECPrivateKey;
    final asPublic = (pair.publicKey as ECPublicKey).Q!.getEncoded(false);
    final uaPoint = _curve.curve.decodePoint(uaPublic)!;
    final shared = _bigTo32((uaPoint * asPriv.d)!.x!.toBigInteger()!);

    final keyInfo = [...utf8.encode('WebPush: info'), 0, ...uaPublic, ...asPublic];
    final prkKey = _hmac(authSecret, shared);
    final ikm = _hmac(prkKey, [...keyInfo, 1]);
    final salt = Uint8List.fromList(List.generate(16, (_) => Random.secure().nextInt(256)));
    final prk = _hmac(salt, ikm);
    final cek = _hmac(prk, [...utf8.encode('Content-Encoding: aes128gcm'), 0, 1]).sublist(0, 16);
    final nonce = _hmac(prk, [...utf8.encode('Content-Encoding: nonce'), 0, 1]).sublist(0, 12);

    final cipher = GCMBlockCipher(AESEngine())..init(true, AEADParameters(KeyParameter(cek), 128, nonce, Uint8List(0)));
    final body = cipher.process(Uint8List.fromList([...payload, 2]));

    const rs = 4096;
    return Uint8List.fromList([
      ...salt,
      (rs >> 24) & 0xff, (rs >> 16) & 0xff, (rs >> 8) & 0xff, rs & 0xff, //
      asPublic.length,
      ...asPublic,
      ...body,
    ]);
  }

  /// Signed VAPID token for the push service at [audience] (scheme://host).
  String vapidToken(String audience) {
    final header = b64(utf8.encode(jsonEncode({'typ': 'JWT', 'alg': 'ES256'})));
    final exp = DateTime.now().toUtc().add(const Duration(hours: 12)).millisecondsSinceEpoch ~/ 1000;
    final claims = b64(utf8.encode(jsonEncode({'aud': audience, 'exp': exp, 'sub': subject})));
    final input = utf8.encode('$header.$claims');
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))..init(true, PrivateKeyParameter<ECPrivateKey>(_private));
    final sig = signer.generateSignature(Uint8List.fromList(input)) as ECSignature;
    // Low-s form, as many verifiers expect.
    var s = sig.s;
    final n = _curve.n;
    if (s > n >> 1) s = n - s;
    return '$header.$claims.${b64([..._bigTo32(sig.r), ..._bigTo32(s)])}';
  }

  /// Sends one notification. Returns the HTTP status (201 = accepted; 404/410 = subscription gone).
  Future<int> send(Map subscription, Map<String, Object?> message, {int ttl = 6 * 3600, String urgency = 'normal'}) async {
    final endpoint = Uri.parse('${subscription['endpoint']}');
    final keys = (subscription['keys'] as Map?) ?? const {};
    final body = encrypt(utf8.encode(jsonEncode(message)), '${keys['p256dh']}', '${keys['auth']}');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(endpoint);
      req.headers
        ..set('content-type', 'application/octet-stream')
        ..set('content-encoding', 'aes128gcm')
        ..set('ttl', '$ttl')
        ..set('urgency', urgency)
        ..set('authorization', 'vapid t=${vapidToken('${endpoint.scheme}://${endpoint.host}')}, k=$publicKeyBase64');
      req.contentLength = body.length;
      req.add(body);
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode;
    } catch (_) {
      return 0;
    } finally {
      client.close(force: true);
    }
  }
}
