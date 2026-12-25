import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'push_links.dart';

bool get pushSupported =>
    globalContext.has('PushManager') && web.window.navigator.has('serviceWorker') && globalContext.has('Notification');

/// True when running as an app added to the home screen (iPhone needs this for notifications).
bool get installedApp => web.window.matchMedia('(display-mode: standalone)').matches;

bool get isIos => RegExp(r'iPhone|iPad|iPod').hasMatch(web.window.navigator.userAgent);

String get permission => globalContext.has('Notification') ? web.Notification.permission : 'unsupported';

Uint8List _key(String b64url) => base64Url.decode(b64url + '=' * ((4 - b64url.length % 4) % 4));

/// Asks for permission, registers the service worker and subscribes. Returns the subscription as JSON,
/// or a string with the reason it failed.
Future<Object> subscribePush(String serverKey) async {
  if (!pushSupported) return 'unsupported';
  final p = await web.Notification.requestPermission().toDart;
  if (p.toDart != 'granted') return 'denied';
  final container = web.window.navigator.serviceWorker;
  await container.register('push_sw.js'.toJS).toDart;
  final reg = await container.ready.toDart;
  var sub = await reg.pushManager.getSubscription().toDart;
  sub ??= await reg.pushManager
      .subscribe(web.PushSubscriptionOptionsInit(userVisibleOnly: true, applicationServerKey: _key(serverKey).toJS))
      .toDart;
  final json = (globalContext['JSON'] as JSObject).callMethod<JSString>('stringify'.toJS, sub);
  return jsonDecode(json.toDart) as Map<String, dynamic>;
}

/// Switches notifications off for the person of this page. Others in the same browser have pages, and so
/// registrations, of their own and keep theirs.
Future<String?> unsubscribePush() async {
  if (!pushSupported) return null;
  final regs = await web.window.navigator.serviceWorker.getRegistrations().toDart;
  String? endpoint;
  for (final reg in regs.toDart) {
    if (!isOwnScope(reg.scope, web.document.baseURI)) continue;
    final sub = await reg.pushManager.getSubscription().toDart;
    if (sub != null) {
      endpoint = sub.endpoint;
      await sub.unsubscribe().toDart;
    }
  }
  return endpoint;
}

/// The page a notification asked for in the address (`?open=`). It is taken out of the address, so loading
/// the page again does not open it twice.
String? takeOpen() {
  final link = openIn(Uri.parse(web.window.location.href));
  if (link == null) return null;
  web.window.history.replaceState(web.window.history.state, '', link.rest);
  return link.page;
}

/// Pages asked for by a notification while the app is already open.
void listenOpen(void Function(String page) open) {
  if (!web.window.navigator.has('serviceWorker')) return;
  final container = web.window.navigator.serviceWorker;
  container.addEventListener(
    'message',
    ((web.MessageEvent e) {
      final data = e.data.dartify();
      if (data is Map && data['open'] is String) open(data['open'] as String);
    }).toJS,
  );
  container.startMessages();
}
