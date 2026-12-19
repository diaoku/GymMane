import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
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

void main() {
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
