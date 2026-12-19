import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

bool get voiceSupported => globalContext.has('SpeechRecognition') || globalContext.has('webkitSpeechRecognition');

/// Listens once and returns what was said (null when nothing was understood or it is not supported).
Future<String?> listenOnce({String lang = 'fa-IR', Duration timeout = const Duration(seconds: 12)}) async {
  if (!voiceSupported) return null;
  final ctor = (globalContext.has('SpeechRecognition') ? globalContext['SpeechRecognition'] : globalContext['webkitSpeechRecognition'])
      as JSFunction;
  final rec = ctor.callAsConstructor<JSObject>();
  rec['lang'] = lang.toJS;
  rec['interimResults'] = false.toJS;
  rec['maxAlternatives'] = 1.toJS;
  rec['continuous'] = false.toJS;
  final done = Completer<String?>();
  rec['onresult'] = ((JSObject e) {
    try {
      final results = e['results'] as JSObject;
      final first = results.callMethod<JSObject>('item'.toJS, 0.toJS);
      final alt = first.callMethod<JSObject>('item'.toJS, 0.toJS);
      if (!done.isCompleted) done.complete((alt['transcript'] as JSString).toDart);
    } catch (_) {
      if (!done.isCompleted) done.complete(null);
    }
  }).toJS;
  rec['onerror'] = ((JSObject _) {
    if (!done.isCompleted) done.complete(null);
  }).toJS;
  rec['onend'] = ((JSObject _) {
    if (!done.isCompleted) done.complete(null);
  }).toJS;
  rec.callMethod<JSAny?>('start'.toJS);
  return done.future.timeout(timeout, onTimeout: () {
    try {
      rec.callMethod<JSAny?>('stop'.toJS);
    } catch (_) {}
    return null;
  });
}
