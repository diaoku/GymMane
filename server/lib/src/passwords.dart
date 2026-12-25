import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'serial.dart';

/// Slow salted password hashes: `scrypt$log2N$r$p$salt$hash`.
abstract final class Passwords {
  static const _logN = 15, _r = 8, _p = 1; // 32 MB and a fraction of a second for each guess

  // One at a time: many sign-ins at once must not fill the memory of a small server.
  static final _work = Serial();

  /// Whether [text] was made by [hash].
  static bool isHash(String text) => RegExp(r'^scrypt\$\d{2}\$\d{1,2}\$\d\$[\w-]{22}==\$[\w-]{43}=$').hasMatch(text);

  static Future<String> hash(String password) async {
    final random = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => random.nextInt(256)));
    final key = await _derive(password, salt, _logN, _r, _p, 32);
    return 'scrypt\$$_logN\$$_r\$$_p\$${base64Url.encode(salt)}\$${base64Url.encode(key)}';
  }

  /// False too for an empty or damaged [hash]: such an entry lets nobody in.
  static Future<bool> matches(String password, String hash) async {
    final parts = hash.split(r'$');
    if (parts.length != 6 || parts[0] != 'scrypt') return false;
    try {
      final want = base64Url.decode(parts[5]);
      if (want.length < 16) return false;
      final n = int.parse(parts[1]), r = int.parse(parts[2]), p = int.parse(parts[3]);
      // Not more than 128 MB, whatever the file says.
      if (n < 10 || n > 17 || r < 1 || r > 8 || p < 1 || p > 4 || want.length > 64) return false;
      final got = await _derive(password, base64Url.decode(parts[4]), n, r, p, want.length);
      return same(got, want);
    } on FormatException {
      return false;
    }
  }

  static Future<Uint8List> _derive(String password, Uint8List salt, int logN, int r, int p, int length) {
    final bytes = Uint8List.fromList(utf8.encode(password));
    return _work.run(() => _inIsolate(bytes, salt, logN, r, p, length));
  }

  static Future<Uint8List> _inIsolate(Uint8List bytes, Uint8List salt, int logN, int r, int p, int length) =>
      Isolate.run(() => (Scrypt()..init(ScryptParameters(1 << logN, r, p, length, salt))).process(bytes));

  /// Takes the same time wherever the difference is.
  static bool same(List<int> a, List<int> b) {
    var diff = a.length ^ b.length;
    for (var i = 0; i < a.length && i < b.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
