import 'dart:typed_data';

/// Only the browser can decode HEIC here; on other platforms the picker already returns JPEG.
Future<Uint8List?> toFullJpeg(Uint8List bytes, String mime) async => null;
