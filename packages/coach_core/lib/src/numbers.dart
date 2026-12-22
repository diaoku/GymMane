/// Numbers, digits and dates that behave the same on the server and in the browser, where every number is a double.
library;

/// The value as a whole number, or null. Never use `is int` for this: in the browser 5.0 is an int too.
int? wholeOf(Object? v) {
  if (v is! num || !v.isFinite || v != v.truncateToDouble() || v.abs() > 9007199254740991) return null;
  return v.toInt();
}

/// Shortest text of a number, the same on every platform: 5.0 and 5 give "5".
String numText(num v) {
  if (!v.isFinite) throw ArgumentError.value(v, 'v', 'not a finite number');
  if (v == 0) return '0';
  if (v == v.truncateToDouble() && v.abs() < 1e15) return '${v.toInt()}';
  final s = '${v.toDouble()}';
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// Persian and Arabic digits, and their decimal sign, as ASCII.
String latinDigits(String s) {
  final out = StringBuffer();
  for (final c in s.runes) {
    if (c >= 0x06F0 && c <= 0x06F9) {
      out.writeCharCode(c - 0x06F0 + 48);
    } else if (c >= 0x0660 && c <= 0x0669) {
      out.writeCharCode(c - 0x0660 + 48);
    } else if (c == 0x066B) {
      out.write('.');
    } else if (c != 0x066C) {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

/// A number for people: Persian digits, at most two decimals, thousands separated.
String faNum(num v) {
  final rounded = (v.abs() * 100).round();
  final whole = '${rounded ~/ 100}';
  var rest = '${rounded % 100}'.padLeft(2, '0');
  while (rest.endsWith('0') && rest.isNotEmpty) {
    rest = rest.substring(0, rest.length - 1);
  }
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write('٬');
    grouped.write(whole[i]);
  }
  final sign = v < 0 && rounded != 0 ? '−' : '';
  return faDigits('$sign$grouped${rest.isEmpty ? '' : '٫$rest'}');
}

String faDigits(String s) => s.replaceAllMapped(RegExp('[0-9]'), (m) => String.fromCharCode(0x06F0 + int.parse(m[0]!)));

final _date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// A calendar day as UTC midnight, or null. "2026-02-30" is no day. UTC because a local day can have 23 hours.
DateTime? parseDay(String? s) {
  final m = _date.firstMatch(s ?? '');
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  final at = DateTime.utc(y, mo, d);
  return at.year == y && at.month == mo && at.day == d ? at : null;
}

String dayText(DateTime d) =>
    '${'${d.year}'.padLeft(4, '0')}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

DateTime _day(String day) => parseDay(day) ?? (throw ArgumentError.value(day, 'day', 'not a day'));

String addDays(String day, int n) => dayText(_day(day).add(Duration(days: n)));

/// Days from [a] to [b], negative when [b] is earlier.
int daysBetween(String a, String b) => _day(b).difference(_day(a)).inDays;

/// The app writes the keys of `daysOff` and `checkins` without leading zeros, and those of `planMoves` with them.
String looseDay(String day) {
  final d = _day(day);
  return '${d.year}-${d.month}-${d.day}';
}

/// Reads both spellings; null when it is no day.
String? strictDay(String key) {
  final p = key.split('-');
  if (p.length != 3 || p.any((x) => int.tryParse(x) == null)) return null;
  final s = '${p[0].padLeft(4, '0')}-${p[1].padLeft(2, '0')}-${p[2].padLeft(2, '0')}';
  return parseDay(s) == null ? null : s;
}

/// Minutes after midnight of "HH:MM", or null.
int? minuteOf(String? s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(latinDigits(s ?? '').trim());
  if (m == null) return null;
  final h = int.parse(m[1]!), mi = int.parse(m[2]!);
  return h < 24 && mi < 60 ? h * 60 + mi : null;
}
