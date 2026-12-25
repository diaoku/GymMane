import 'numbers.dart';

/// Text as it is compared: one spelling of ی, ک and آ, ASCII digits, half spaces as spaces, no vowel marks or
/// punctuation, lower case. "می‌خوام" and "مي خوام" are the same.
String plainText(String s) {
  final out = StringBuffer();
  for (final c in latinDigits(s).toLowerCase().runes) {
    if ((c >= 0x064B && c <= 0x065F) || c == 0x0670 || c == 0x0640) continue;
    out.write(switch (c) {
      0x064A || 0x0649 => 'ی',
      0x0643 => 'ک',
      0x0629 || 0x06C0 => 'ه',
      0x0622 || 0x0623 || 0x0625 || 0x0671 => 'ا',
      0x0624 => 'و',
      0x0621 || 0x0654 => '',
      0x200B || 0x200C || 0x200D || 0x200E || 0x200F || 0xFEFF => ' ',
      _ => String.fromCharCode(c),
    });
  }
  // The decimal point of a number stays; every other sign separates words.
  return out
      .toString()
      .replaceAllMapped(RegExp(r'(\d)[.,](\d)'), (m) => '${m[1]}\u0001${m[2]}')
      .replaceAll(RegExp('[^0-9a-z\u0622-\u06D3\u0001]+'), ' ')
      .replaceAll('\u0001', '.')
      .trim();
}

List<String> wordsOf(String s) => plainText(s).split(' ').where((w) => w.isNotEmpty).toList();

/// Whether [part] stands in [whole] as whole words, spelling differences aside. Empty text is no quote.
bool isQuoteFrom(String part, String whole) {
  final p = wordsOf(part).join(' ');
  return p.isNotEmpty && ' ${wordsOf(whole).join(' ')} '.contains(' $p ');
}

/// The sentences of a text, each with its closing mark.
List<String> sentencesOf(String s) =>
    [for (final m in RegExp('[^.!?؟؛;\n]+(?:\\.(?=\\d)[^.!?؟؛;\n]+)*[.!?؟؛;]*').allMatches(latinDigits(s))) m[0]!.trim()].where((x) => x.isNotEmpty).toList();

/// The parts of a text in which a "no" belongs to what stands beside it.
List<String> clausesOf(String s) => [
      for (final x in sentencesOf(s)) ...x.split(RegExp(r'[،,]|\s(?:ولی|اما|but)(?=\s)')),
    ].map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
