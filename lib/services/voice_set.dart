import '../l10n/l10n.dart';

/// A set said out loud, e.g. «صد کیلو هشت تا آرپی‌ای هشت» or «100 kg 8 reps RPE 8».
class SpokenSet {
  const SpokenSet({this.weightKg, this.reps, this.rpe});

  final double? weightKg;
  final int? reps;
  final double? rpe;

  bool get isEmpty => weightKg == null && reps == null && rpe == null;

  @override
  String toString() => [
        if (weightKg != null) amountText('${weightKg! % 1 == 0 ? weightKg!.toInt() : weightKg} kg'),
        if (reps != null) '$reps reps',
        if (rpe != null) 'RPE ${rpe! % 1 == 0 ? rpe!.toInt() : rpe}',
      ].join(' · ');
}

const _units = {
  'صفر': 0, 'یک': 1, 'یه': 1, 'دو': 2, 'سه': 3, 'چهار': 4, 'چار': 4, 'پنج': 5, 'شش': 6, 'شیش': 6, 'هفت': 7,
  'هشت': 8, 'نه': 9, 'ده': 10, 'یازده': 11, 'دوازده': 12, 'سیزده': 13, 'چهارده': 14, 'پانزده': 15, 'پونزده': 15,
  'شانزده': 16, 'شونزده': 16, 'هفده': 17, 'هیفده': 17, 'هجده': 18, 'هیجده': 18, 'نوزده': 19,
  'بیست': 20, 'سی': 30, 'چهل': 40, 'پنجاه': 50, 'شصت': 60, 'هفتاد': 70, 'هشتاد': 80, 'نود': 90,
  'صد': 100, 'یکصد': 100, 'دویست': 200, 'سیصد': 300, 'چهارصد': 400, 'پانصد': 500, 'پونصد': 500,
  // English
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9,
  'ten': 10, 'eleven': 11, 'twelve': 12, 'fifteen': 15, 'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50,
  'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90, 'hundred': 100,
};

const _weightWords = {'کیلو', 'کیلوگرم', 'کیلویی', 'kg', 'kgs', 'kilo', 'kilos', 'کیلوگرمی'};
const _repWords = {'تا', 'تکرار', 'بار', 'عدد', 'rep', 'reps', 'times', 'تایی'};
const _rpeWords = {'rpe', 'آرپی‌ای', 'آرپیای', 'آر', 'سختی', 'فشار'};
const _halfWords = {'نیم', 'نیمه', 'half'};

String _normalize(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹', ar = '٠١٢٣٤٥٦٧٨٩';
  final out = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = fa.indexOf(ch), j = ar.indexOf(ch);
    out.write(i >= 0 ? '$i' : j >= 0 ? '$j' : ch == '٫' || ch == '/' ? '.' : ch);
  }
  return out
      .toString()
      .replaceAll('\u200c', '')
      .replaceAll('آرپی ای', 'آرپیای')
      .replaceAll('ار پی ای', 'آرپیای')
      .replaceAll('آر پی ای', 'آرپیای')
      .replaceAll('r p e', 'rpe')
      .replaceAllMapped(RegExp(r'(\d)(kg|کیلو|تا)'), (m) => '${m[1]} ${m[2]}');
}

/// Reads weight, reps and RPE from speech. Labels win; numbers without a label fill weight, reps, RPE in order.
SpokenSet parseSpokenSet(String text) {
  final tokens = _normalize(text).split(RegExp(r'[\s,،.]+(?!\d)|\s+')).where((t) => t.isNotEmpty).toList();
  double? weight, rpe;
  int? reps;
  final loose = <double>[];
  double? current;
  var rpeNext = false;
  var joined = false;

  void flush(String? label) {
    final v = current;
    current = null;
    if (v == null) return;
    if (rpeNext || (label != null && _rpeWords.contains(label))) {
      rpe ??= v;
      rpeNext = false;
    } else if (label != null && _weightWords.contains(label)) {
      weight ??= v;
    } else if (label != null && _repWords.contains(label)) {
      reps ??= v.round();
    } else {
      loose.add(v);
    }
  }

  for (var i = 0; i < tokens.length; i++) {
    final t = tokens[i];
    final n = double.tryParse(t);
    final word = _units[t];
    if (n != null || word != null) {
      final v = n ?? word!.toDouble();
      // «صد و پنج» or «صد بیست» build one number; «۱۰۰ ۸» or «هشت هشت» are two.
      if (current != null && !joined && (n != null || v >= current! || current! < 20)) flush(null);
      current = (current ?? 0) + v;
      joined = false;
      continue;
    }
    if (t == 'و' && current != null) {
      joined = true;
      continue;
    }
    if (_halfWords.contains(t) && current != null) {
      current = current! + 0.5;
      continue;
    }
    if (_rpeWords.contains(t)) {
      if (current != null) {
        flush(null);
      }
      rpeNext = true;
      continue;
    }
    if (_weightWords.contains(t) || _repWords.contains(t)) {
      flush(t);
      continue;
    }
    if (current != null) flush(null);
  }
  flush(null);
  for (final v in loose) {
    if (weight == null && v >= 1) {
      weight = v;
    } else if (reps == null && v >= 1 && v <= 100 && v % 1 == 0) {
      reps = v.toInt();
    } else if (rpe == null && v >= 1 && v <= 10) {
      rpe = v;
    }
  }
  if (rpe != null && (rpe! < 1 || rpe! > 10)) rpe = null;
  return SpokenSet(weightKg: weight, reps: reps, rpe: rpe);
}
