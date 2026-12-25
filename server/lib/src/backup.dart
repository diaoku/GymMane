import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:pointycastle/export.dart';

import 'ai_access.dart' show AiAccess;
import 'serial.dart';

/// Daily encrypted copy of the data folder, without this month's AI use (see [AiAccess.useFileName]): `<data>/backups/gymmane-YYYY-MM-DD.zip.enc`.
/// Format: "GMB1" | salt(16) | nonce(12) | AES-256-GCM(zip). Key: PBKDF2-SHA256(password, salt, 200000).
class Backups {
  Backups(this.dataDir, this.password, {this.keep = 14});

  final String dataDir;
  final String? password;
  final int keep;

  Directory get dir => Directory('$dataDir${Platform.pathSeparator}backups');

  static Uint8List _key(String password, Uint8List salt) {
    final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, 200000, 32));
    return kdf.process(Uint8List.fromList(password.codeUnits));
  }

  static Uint8List encrypt(List<int> data, String password) {
    final r = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => r.nextInt(256)));
    final nonce = Uint8List.fromList(List.generate(12, (_) => r.nextInt(256)));
    final gcm = GCMBlockCipher(AESEngine())..init(true, AEADParameters(KeyParameter(_key(password, salt)), 128, nonce, Uint8List(0)));
    return Uint8List.fromList([...'GMB1'.codeUnits, ...salt, ...nonce, ...gcm.process(Uint8List.fromList(data))]);
  }

  static Uint8List decrypt(Uint8List data, String password) {
    if (data.length < 32 || String.fromCharCodes(data.sublist(0, 4)) != 'GMB1') throw const FormatException('not a GymMane backup');
    final salt = data.sublist(4, 20), nonce = data.sublist(20, 32);
    final gcm = GCMBlockCipher(AESEngine())..init(false, AEADParameters(KeyParameter(_key(password, salt)), 128, nonce, Uint8List(0)));
    return gcm.process(data.sublist(32));
  }

  File? latest() {
    if (!dir.existsSync()) return null;
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zip.enc')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    return files.firstOrNull;
  }

  /// Makes today's backup when it does not exist yet. Returns the file, or null without a password.
  Future<File?> daily() => _one.run(_daily);

  final _one = Serial();

  Future<File?> _daily() async {
    final pass = password;
    if (pass == null || pass.isEmpty) return null;
    await dir.create(recursive: true);
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final out = File('${dir.path}${Platform.pathSeparator}gymmane-$day.zip.enc');
    if (await out.exists()) return out;
    final archive = Archive();
    final root = Directory(dataDir);
    await for (final e in root.list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = e.path.substring(root.path.length + 1).replaceAll('\\', '/');
      if (rel.startsWith('backups/') || rel.endsWith('.tmp') || rel.endsWith('.part') || rel == AiAccess.useFileName) continue;
      archive.addFile(ArchiveFile(rel, await e.length(), await e.readAsBytes()));
    }
    final zip = ZipEncoder().encode(archive);
    // Under its name only when it is whole: nobody may download, or keep after a crash, half a backup.
    final part = File('${out.path}.part');
    await part.writeAsBytes(encrypt(zip, pass), flush: true);
    await whenFree(() => part.rename(out.path));
    final all = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.zip.enc')).toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in all.skip(keep)) {
      try {
        old.deleteSync();
      } catch (_) {}
    }
    return out;
  }
}
