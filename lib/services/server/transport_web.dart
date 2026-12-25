import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'transport.dart';

bool get transportAvailable => true;

String _url(String path) => Uri.parse(web.document.baseURI).resolve(path).toString();

String? get personName {
  final tag = web.document.querySelector('meta[name="gymmane-person"]');
  final name = tag?.getAttribute('content')?.trim();
  return name == null || name.isEmpty ? null : name;
}

/// True for pages of a GymMane server; it writes these tags into the page.
bool get fromServer => personName != null || web.document.querySelector('meta[name="gymmane-server"]') != null;

String pageUrl(String path) => _url(path);

String mediaUrl(String name) => _url('api/media/${Uri.encodeComponent(name)}');

Future<Reply> send(String method, String path,
    {Uint8List? body, Map<String, String> headers = const {}, Duration? timeout}) async {
  final stop = web.AbortController();
  final timer = timeout == null ? null : Timer(timeout, () => stop.abort());
  try {
    final h = web.Headers();
    headers.forEach((k, v) => h.append(k, v));
    final res = await web.window
        .fetch(
          _url(path).toJS,
          web.RequestInit(
            method: method,
            headers: h,
            body: body?.toJS,
            credentials: 'same-origin',
            cache: 'no-store',
            signal: stop.signal,
          ),
        )
        .toDart;
    final buffer = await res.arrayBuffer().toDart;
    return Reply(res.status, buffer.toDart.asUint8List(), {
      'x-gymmane-rev': res.headers.get('x-gymmane-rev') ?? '',
      'x-gymmane-source': res.headers.get('x-gymmane-source') ?? '',
      'content-type': res.headers.get('content-type') ?? '',
    });
  } catch (_) {
    return const Reply.failed();
  } finally {
    timer?.cancel();
  }
}

void signOut() => web.window.location.assign(_url('logout'));

/// Goes to the server's sign-in page. Reloading would show the app again when the page comes from a cache.
void signIn() => web.window.location.assign(_url('login'));

void onPageVisible(void Function() callback) {
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (web.document.visibilityState == 'visible') callback();
    }).toJS,
  );
}

void onPageHidden(void Function() callback) {
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (web.document.visibilityState == 'hidden') callback();
    }).toJS,
  );
}

void onConnection({required void Function() back, required void Function() lost}) {
  web.window.addEventListener('online', ((web.Event _) => back()).toJS);
  web.window.addEventListener('offline', ((web.Event _) => lost()).toJS);
}

/// Asks the browser not to clear this site's data on its own. Firefox would show a question, so not there.
void keepStorage() {
  final nav = web.window.navigator;
  if (nav.userAgent.contains('Firefox') || !(nav as JSObject).has('storage')) return;
  unawaited(nav.storage.persist().toDart.then((_) {}, onError: (_) {}));
}

const _types = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'gif': 'image/gif',
  'heic': 'image/heic',
  'mp4': 'video/mp4',
  'm4v': 'video/mp4',
  'mov': 'video/quicktime',
  'webm': 'video/webm',
};

/// Address of a file that is only on this phone so far.
String fileUrl(String name, Uint8List bytes) {
  final type = _types[name.split('.').last.toLowerCase()] ?? 'application/octet-stream';
  return web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: type)));
}

void beforeLeave(void Function() callback) {
  web.window.addEventListener('pagehide', ((web.Event _) => callback()).toJS);
}

void download(String name, Uint8List bytes, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..style.display = 'none';
  web.document.body?.append(a);
  a.click();
  a.remove();
  Future<void>.delayed(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
