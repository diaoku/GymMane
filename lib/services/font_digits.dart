import 'dart:typed_data';

/// A copy of a TrueType or OpenType font whose Latin and Arabic digits and percent sign show its own Persian ones.
///
/// Only the character table changes, in memory: the glyphs are the font's, and nothing is written anywhere. Returns
/// null when the data is not a plain font file or it has no Persian digits.
Uint8List? withPersianDigits(Uint8List font) {
  try {
    final chars = _readCmap(font);
    if (chars == null) return null;
    for (var i = 0; i < 10; i++) {
      final glyph = chars[0x06F0 + i];
      if (glyph == null) return null;
      chars[0x30 + i] = glyph;
      chars[0x0660 + i] = glyph;
    }
    if (chars[0x066A] case final percent?) chars[0x25] = percent;
    // The marks around amounts like '82.5 kg', as an empty glyph, or the engine looks for them in other fonts.
    if (chars[0x200E] ?? chars[0x200C] case final empty?) {
      for (var mark = 0x2066; mark <= 0x2069; mark++) {
        chars[mark] ??= empty;
      }
    }
    return _replaceTable(font, 'cmap', _writeCmap(chars));
  } on RangeError {
    return null;
  }
}

typedef _Table = ({String tag, int sum, int offset, int length});

List<_Table>? _tables(ByteData d) {
  if (d.lengthInBytes < 12) return null;
  final version = d.getUint32(0);
  if (version != 0x00010000 && version != 0x4F54544F && version != 0x74727565) return null;
  return [
    for (var i = 0, at = 12; i < d.getUint16(4); i++, at += 16)
      (
        tag: String.fromCharCodes([for (var c = 0; c < 4; c++) d.getUint8(at + c)]),
        sum: d.getUint32(at + 4),
        offset: d.getUint32(at + 8),
        length: d.getUint32(at + 12),
      ),
  ];
}

Map<int, int>? _readCmap(Uint8List font) {
  final d = ByteData.sublistView(font);
  final table = _tables(d)?.where((t) => t.tag == 'cmap').firstOrNull;
  if (table == null) return null;
  final base = table.offset;
  final out = <int, int>{};
  for (var i = 0; i < d.getUint16(base + 2); i++) {
    final platform = d.getUint16(base + 4 + i * 8);
    final encoding = d.getUint16(base + 6 + i * 8);
    final unicode = platform == 0 && encoding != 5 || platform == 3 && (encoding == 1 || encoding == 10);
    if (!unicode) continue;
    final at = base + d.getUint32(base + 8 + i * 8);
    switch (d.getUint16(at)) {
      case 4:
        final segments = d.getUint16(at + 6) ~/ 2;
        final ends = at + 14, starts = ends + segments * 2 + 2;
        final deltas = starts + segments * 2, ranges = deltas + segments * 2;
        for (var s = 0; s < segments; s++) {
          final start = d.getUint16(starts + s * 2), end = d.getUint16(ends + s * 2);
          final delta = d.getUint16(deltas + s * 2), range = d.getUint16(ranges + s * 2);
          for (var c = start; c <= end && c != 0xFFFF; c++) {
            var glyph = c;
            if (range != 0) {
              glyph = d.getUint16(ranges + s * 2 + range + (c - start) * 2);
              if (glyph == 0) continue;
            }
            glyph = (glyph + delta) & 0xFFFF;
            if (glyph != 0) out[c] = glyph;
          }
        }
      case 12:
        for (var g = 0; g < d.getUint32(at + 12); g++) {
          final group = at + 16 + g * 12;
          final start = d.getUint32(group), end = d.getUint32(group + 4), glyph = d.getUint32(group + 8);
          if (end < start || end > 0x10FFFF) return null;
          for (var c = start; c <= end; c++) {
            out[c] = glyph + c - start;
          }
        }
    }
  }
  return out.isEmpty ? null : out;
}

/// One full-Unicode table (platform 3, encoding 10, format 12).
Uint8List _writeCmap(Map<int, int> chars) {
  final groups = <List<int>>[];
  for (final c in chars.keys.toList()..sort()) {
    final glyph = chars[c]!;
    final last = groups.lastOrNull;
    if (last != null && c == last[1] + 1 && glyph == last[2] + c - last[0]) {
      last[1] = c;
    } else {
      groups.add([c, c, glyph]);
    }
  }
  final length = 16 + groups.length * 12;
  final d = ByteData(12 + length)
    ..setUint16(2, 1)
    ..setUint16(4, 3)
    ..setUint16(6, 10)
    ..setUint32(8, 12)
    ..setUint16(12, 12)
    ..setUint32(16, length)
    ..setUint32(24, groups.length);
  for (final (i, g) in groups.indexed) {
    for (var k = 0; k < 3; k++) {
      d.setUint32(28 + i * 12 + k * 4, g[k]);
    }
  }
  return d.buffer.asUint8List();
}

Uint8List? _replaceTable(Uint8List font, String tag, Uint8List data) {
  final tables = _tables(ByteData.sublistView(font));
  if (tables == null) return null;
  int padded(int n) => (n + 3) & ~3;
  final header = 12 + tables.length * 16;
  final size = tables.fold(header, (n, t) => n + padded(t.tag == tag ? data.length : t.length));
  final out = Uint8List(size)..setRange(0, 12, font);
  final d = ByteData.sublistView(out);
  var at = header;
  for (final (i, t) in tables.indexed) {
    final mine = t.tag == tag;
    final body = mine ? data : Uint8List.sublistView(font, t.offset, t.offset + t.length);
    out.setRange(at, at + body.length, body);
    var sum = t.sum;
    if (mine) {
      sum = 0;
      for (var k = 0; k < padded(body.length); k += 4) {
        sum = (sum + d.getUint32(at + k)) & 0xFFFFFFFF;
      }
    }
    final record = 12 + i * 16;
    out.setRange(record, record + 4, t.tag.codeUnits);
    d
      ..setUint32(record + 4, sum)
      ..setUint32(record + 8, at)
      ..setUint32(record + 12, body.length);
    at += padded(body.length);
  }
  return out;
}
