import 'dart:io';

/// Runs jobs one after the other, in the order they were asked for. A failed job does not stop the next one.
/// A job must not wait for another job of the same [Serial].
class Serial {
  Future<void> _last = Future.value();

  Future<T> run<T>(Future<T> Function() job) {
    final done = _last.then((_) => job());
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }
}

/// Writes beside the file first, so a crash leaves the old or the new text, never half of it.
Future<void> writeWhole(File file, String text) async {
  final tmp = File('${file.path}.tmp');
  await tmp.writeAsString(text, flush: true);
  await tmp.rename(file.path);
}
