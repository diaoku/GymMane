import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'media_store.dart';
import 'photo_convert_stub.dart' if (dart.library.js_interop) 'photo_convert_web.dart' as convert;

/// Kind of image by its first bytes.
String? imageKind(Uint8List b) {
  if (b.length < 12) return null;
  if (b[0] == 0xFF && b[1] == 0xD8) return 'jpg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
  if (b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 && b[8] == 0x57 && b[9] == 0x45) return 'webp';
  if (b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (const {'heic', 'heix', 'hevc', 'heim', 'heis', 'mif1', 'msf1', 'avif'}.contains(brand)) return 'heic';
  }
  return null;
}

/// Saves a photo at its original resolution. HEIC (iPhone) is turned into a full-size JPEG at 95% quality
/// so AI models can read it; JPEG, PNG and WebP are kept byte for byte. Returns the media name.
Future<String?> saveOriginalPhoto(String kind, XFile file) async {
  var bytes = await file.readAsBytes();
  var ext = imageKind(bytes);
  if (ext == 'heic' || ext == null) {
    final jpeg = await convert.toFullJpeg(bytes, file.mimeType ?? (ext == 'heic' ? 'image/heic' : 'image/*'));
    if (jpeg == null) return null;
    bytes = jpeg;
    ext = 'jpg';
  }
  return MediaStore.saveBytes(kind, ext, bytes);
}

/// Picks one or many photos with no resizing and no quality loss.
Future<List<String>> pickOriginalPhotos(String kind, {ImageSource source = ImageSource.gallery, bool many = true}) async {
  final picker = ImagePicker();
  final files = source == ImageSource.camera || !many
      ? [?await picker.pickImage(source: source, requestFullMetadata: false)]
      : await picker.pickMultiImage(requestFullMetadata: false);
  final out = <String>[];
  for (final f in files) {
    final name = await saveOriginalPhoto(kind, f);
    if (name != null) out.add(name);
  }
  return out;
}
