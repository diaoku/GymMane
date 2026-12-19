import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Decodes any image the browser can show (HEIC on Safari/iPhone) and re-encodes it as JPEG
/// at its full natural size and 95% quality.
Future<Uint8List?> toFullJpeg(Uint8List bytes, String mime) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  try {
    final img = web.HTMLImageElement()..src = url;
    try {
      await img.decode().toDart;
    } catch (_) {
      return null;
    }
    final w = img.naturalWidth, h = img.naturalHeight;
    if (w == 0 || h == 0) return null;
    final canvas = web.HTMLCanvasElement()
      ..width = w
      ..height = h;
    (canvas.getContext('2d') as web.CanvasRenderingContext2D).drawImage(img, 0, 0);
    final done = Completer<web.Blob?>();
    canvas.toBlob(((web.Blob? b) => done.complete(b)).toJS, 'image/jpeg', 0.95.toJS);
    final out = await done.future;
    if (out == null) return null;
    final buffer = await out.arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  } finally {
    web.URL.revokeObjectURL(url);
  }
}
