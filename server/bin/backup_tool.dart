import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:gymmane_server/src/backup.dart';

/// Restores an encrypted backup into a folder:
///   dart run bin/backup_tool.dart BACKUP.zip.enc PASSWORD OUTPUT_FOLDER
Future<void> main(List<String> args) async {
  if (args.length != 3) {
    stderr.writeln('usage: dart run bin/backup_tool.dart <backup.zip.enc> <password> <output folder>');
    exit(64);
  }
  final zip = Backups.decrypt(await File(args[0]).readAsBytes(), args[1]);
  final archive = ZipDecoder().decodeBytes(zip);
  for (final f in archive.files) {
    if (!f.isFile) continue;
    final out = File('${args[2]}/${f.name}');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(f.content as List<int>);
  }
  stdout.writeln('restored ${archive.files.length} files into ${args[2]}');
}
