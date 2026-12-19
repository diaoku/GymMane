import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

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

Future<String?> unsubscribePush() async {
  if (!pushSupported) return null;
  final regs = await web.window.navigator.serviceWorker.getRegistrations().toDart;
  String? endpoint;
  for (final reg in regs.toDart) {
    final sub = await reg.pushManager.getSubscription().toDart;
    if (sub != null) {
      endpoint = sub.endpoint;
      await sub.unsubscribe().toDart;
    }
  }
  return endpoint;
}
