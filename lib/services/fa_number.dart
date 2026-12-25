/// [s] with Persian and Arabic digits written as Latin ones and '٫' as a point. The rest stays as it is.
String latinDigits(String s) {
  const fa = '۰۱۲۳۴۵۶۷۸۹', ar = '٠١٢٣٤٥٦٧٨٩';
  return s.split('').map((c) {
    final i = fa.indexOf(c), j = ar.indexOf(c);
    return i >= 0 ? '$i' : j >= 0 ? '$j' : c == '٫' ? '.' : c;
  }).join();
}

/// A number typed on a Persian or a Latin keyboard, or null. '٫', ',' and '.' separate decimals;
/// commas (and '٬') before groups of three digits, as in 500,000, separate thousands.
num? parseFaNum(String s) {
  var clean = latinDigits(s).trim().replaceAll('٬', '').replaceAll('−', '-');
  if (RegExp(r'^[+-]?[1-9]\d{0,2}(,\d{3})+(\.\d*)?$').hasMatch(clean)) clean = clean.replaceAll(',', '');
  clean = clean.replaceAll(',', '.');
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)$').hasMatch(clean)) return null;
  return num.tryParse(clean.endsWith('.') ? clean.substring(0, clean.length - 1) : clean);
}
