import 'actions.dart';
import 'numbers.dart';
import 'set_text.dart';
import 'words.dart';

/// Verbs that stand alone. Every person and politeness of the imperative that people type.
const _put = ['بذار', 'بذارش', 'بذارید', 'بگذار', 'بگذارش', 'بگذارید', 'بزار', 'بزارش', 'بزارید'];
const _take = ['ببر', 'ببرش', 'ببرید', 'ببرین', 'بیار', 'بیارش', 'بیارید', 'بنداز', 'بندازش', 'بندازید', 'بفرست', 'بفرستش'];
const _hit = ['بزن', 'بزنش', 'بزنید', 'بزنین'];
const _give = ['بده', 'بدید', 'بدین', 'بدهید'];
const _remove = ['بردار', 'بردارش', 'بردارید', 'برش دار', 'ورش دار', 'دربیار', 'درش بیار'];
const _write = ['بنویس', 'بنویسش', 'بنویسید'];
const _make = ['بساز', 'بسازش', 'بسازید', 'بچین', 'بچینش', 'بچینید'];
const _open = ['باز کن', 'بازش کن', 'باز کنید', 'نشون بده', 'نشان بده', 'نشونم بده', 'نشان بدهید', 'ببینم', 'برو به', 'open', 'show'];

/// "حذف کن", "حذفش کن", "حذف بکنید" ... from the noun alone.
List<String> _do(List<String> nouns) => [
      for (final n in nouns)
        for (final suffix in const ['', 'ش', ' ش', 'شون', 'شان', ' شون', ' شان'])
          for (final verb in const ['کن', 'کنید', 'کنین', 'بکن', 'بکنید']) '$n$suffix $verb',
    ];

final _change = [..._do(const ['عوض', 'تغییر', 'جایگزین', 'جابجا', 'جابه جا', 'منتقل', 'اصلاح', 'درست', 'تنظیم']), 'تغییر بده', 'تغییرش بده', 'change', 'replace', 'swap', 'set', 'update'];
final _delete = [..._do(const ['حذف', 'پاک', 'کم', 'لغو', 'کنسل']), ..._remove, 'delete', 'remove', 'cancel'];
final _add = [..._do(const ['اضافه', 'وارد']), 'add'];
final _log = [..._do(const ['ثبت', 'یادداشت', 'وارد', 'اضافه']), ..._write, ..._hit, 'log', 'record', 'add'];
final _switch = [..._do(const ['روشن', 'خاموش', 'فعال', 'غیرفعال', 'قطع', 'وصل']), 'turn on', 'turn off'];
final _create = [..._do(const ['درست', 'ایجاد', 'اضافه']), ..._make, 'create', 'make'];
final _archive = [..._do(const ['بایگانی', 'ارشیو', 'مخفی', 'پنهان', 'برگردون', 'فعال']), 'برگردون', 'archive', 'restore', 'hide'];
const _move = ['move', 'shift'];

/// Order words per operation. Only with one of them in the person's own words may a change run at once. A wish,
/// a feeling or a question has none and becomes a card.
final Map<String, List<String>> orderWords = {
  'set_day_status': [
    ..._put, ..._hit, ..._change, ..._log, ..._do(const ['استراحت', 'سبک', 'تعطیل', 'عادی']), //
    // Telling one's state is meant as an entry.
    'مریضم', 'مریض شدم', 'مریض شده ام', 'سرما خوردم', 'سرما خورده ام', 'سفرم', 'مسافرتم', 'در سفرم', 'توی سفرم', 'رفتم سفر',
    'خوب شدم', 'حالم خوب شد', 'از سفر برگشتم', 'i am sick', 'im sick', 'i m sick',
  ],
  'set_plan_day': [..._put, ..._take, ..._change, ..._move, ..._do(const ['خالی', 'تعطیل', 'استراحت']), ..._remove, 'برگردون'],
  'set_session': [..._change, ..._make, ..._put, ..._give, ..._write, ..._do(const ['سبک', 'سبکتر', 'سبک تر', 'کوتاه', 'کوتاهتر', 'کوتاه تر', 'کم', 'اماده', 'سنگین', 'سنگینتر', 'سنگین تر'])],
  'edit_session_exercise': [..._put, ..._take, ..._change, ..._delete, ..._add, ..._write, ..._move, ..._do(const ['سوپر', 'سوپرست', 'جدا', 'کم', 'زیاد', 'بیشتر', 'کمتر', 'سنگین', 'سنگین تر', 'سبک', 'سبک تر', 'سبکتر'])],
  // People tell what they did; that is the entry.
  'log_entry': [
    ..._log, 'خوردم', 'خورده ام', 'نوشیدم', 'خوابیدم', 'کشیدم', 'زدم', 'رفتم', 'انجام دادم', 'وزنم', 'وزن کردم', 'اندازه گرفتم', //
    'فشارم', 'هوس کردم', 'ate', 'drank', 'slept', 'smoked', 'weighed', 'did', 'had',
  ],
  'fix_entry': [..._change, ..._write, ..._put, 'اشتباه زدم', 'اشتباه ثبت کردم', 'اشتباه نوشتم', 'اشتباه وارد کردم', 'fix', 'correct'],
  'open_page': _open,
  'log_past_workout': [..._log, 'زدم', 'رفتم', 'تمرین کردم', 'انجام دادم', 'did', 'trained'],
  'edit_live_workout': [..._put, ..._take, ..._change, ..._delete, ..._add, ..._hit, ..._do(const ['سوپر', 'سوپرست', 'جدا', 'کم', 'زیاد', 'دراپ', 'دراپ ست', 'سبک', 'سبک تر', 'سبکتر', 'سنگین تر'])],
  'edit_routine': [..._create, ..._change, ..._archive, ..._delete, ..._put, 'اسمش رو بذار', 'rename', 'duplicate', ..._do(const ['کپی'])],
  'set_week_plan': [..._put, ..._take, ..._change, ..._make, ..._switch, ..._move],
  'set_training_rules': [..._put, ..._change, ..._switch, ..._do(const ['زیاد', 'کم', 'بیشتر', 'کمتر'])],
  'edit_exercise': [..._create, ..._change, ..._archive, ..._put, ..._add, 'پیشنهاد نده', 'دیگه پیشنهاد نده', 'favorite', 'favourite', "don t suggest", 'never suggest'],
  'edit_circuit': [..._create, ..._change, ..._archive, ..._delete, ..._put],
  'edit_place': [..._create, ..._change, ..._add, ..._delete, ..._put, ..._switch, ..._log, 'انتخاب کن', 'use'],
  'set_menu_meal': [..._put, ..._change, ..._delete, ..._give, ..._make, ..._add, ..._do(const ['نصف', 'دو برابر', 'کم', 'زیاد', 'بیشتر', 'کمتر'])],
  'edit_own_menu': [..._create, ..._change, ..._archive, ..._put],
  'set_targets': [..._put, ..._change, ..._do(const ['زیاد', 'کم', 'بیشتر', 'کمتر'])],
  'edit_food_library': [..._create, ..._change, ..._archive, ..._add, ..._log, ..._put, ..._do(const ['ذخیره']), 'save'],
  'edit_supplement': [..._create, ..._change, ..._archive, ..._add, ..._put, ..._delete, ..._do(const ['قطع'])],
  'delete_entry': _delete,
  'set_profile': [..._change, ..._log, ..._put, 'باش', 'حرف بزن', 'صدام کن', 'صدایم کن'],
  'edit_quit_plan': [..._change, ..._create, ..._do(const ['شروع', 'متوقف', 'قطع']), ..._put, 'start', 'stop'],
  'set_reminders': [..._switch, ..._change, ..._put, ..._delete, 'یادم بنداز', 'یادم بیار', 'یادآوری کن', 'یاداوری کن', 'خبرم کن', 'remind', ..._do(const ['کم', 'زیاد', 'کمتر', 'بیشتر'])],
  'set_injury': [..._log, ..._change, ..._create, 'اسیب دیدم', 'اسیب دیده', 'پیچ خورد', 'پیچ خورده', 'injured'],
  'edit_health': [..._log, ..._change, ..._delete, ..._add],
  'edit_memory': ['یادت باشه', 'یادت باشد', 'یادت بمونه', 'یادت بماند', 'به خاطر بسپار', 'بخاطر بسپار', 'یادت نره', 'فراموش کن', 'remember', 'forget', ..._change, ..._delete, ..._log],
  'edit_note': [..._log, ..._change, ..._create, ..._put, ..._do(const ['پین', 'سنجاق']), 'pin'],
  'set_app_setting': [..._change, ..._switch, ..._put, ..._do(const ['بزرگ', 'بزرگتر', 'بزرگ تر', 'کوچک', 'کوچیک', 'کوچکتر', 'کوچک تر', 'تاریک', 'تیره', 'روشن', 'سیاه', 'فارسی', 'انگلیسی'])],
  'start_job': [..._make, ..._create, ..._write, ..._give, ..._do(const ['شروع', 'اماده', 'تحلیل', 'بررسی']), 'start'],
  'set_challenge': [..._create, ..._do(const ['ثبت نام', 'اضافه', 'شروع']), 'شرکت می کنم', 'هستم', 'خارج شو', 'بیرون بیا', 'join', 'leave'],
  'set_sharing': _switch,
};

final Map<String, List<String>> _plain = {
  for (final e in orderWords.entries) e.key: {for (final w in e.value) plainText(w)}.toList(),
};

/// Imperatives said with "no", and refusals. One of them beside an order makes it unclear enough for a card.
final _negative = RegExp(r'^(نکن(م|ی|ید|ین|یم|ه)?|نبر(ش|م|ی|ید|ین|یم)?|نذار(ش|م|ی|ید|ین|یم)?|نگذار(ش|م|ی|ید|ین|یم)?|نزار(ش|ی|ید|ین)?|'
    r'نزن(ش|ی|ید|ین)?|ننداز(ش|ی|ید|ین)?|نساز(ش|ی|ید|ین)?|ننویس(ش|ی|ید|ین)?|برندار(ش|ی|ید|ین)?|نیار(ش|ی|ید|ین)?|نفرست(ش|ی|ید|ین)?|'
    r'نده|ندی|ندید|ندین|ندهید|نگفتم|نخواستم|نمیخوا\S*|نمیخام|نباید|مبادا|هرگز|هیچوقت|never|not|cannot|without|(do|did|does|wo|have|has|had|was|is|should|would|could|ca)nt)$');

/// "do not", "didn't" and the like: the sign inside the word has become a space.
final _notInEnglish = RegExp(r' (don|didn|doesn|won|haven|hasn|hadn|wasn|isn|shouldn|wouldn|couldn|can) t ');

bool _refuses(String clause) {
  final words = wordsOf(clause), text = ' ${words.join(' ')} ';
  return words.any(_negative.hasMatch) ||
      _notInEnglish.hasMatch(text) ||
      const [' نمی خوا', ' نمی خام ', ' لازم نیست ', ' نیازی نیست ', ' نیاز نیست ', ' قرار نیست ', ' هیچ وقت '].any(text.contains);
}

/// Words that take back what was said just before.
const _takeBacks = [
  'نه', 'نخیر', 'ولش', 'ولش کن', 'بیخیال', 'بی خیال', 'منصرف', 'پشیمون', 'پشیمان', 'نمیخواد', 'نمی خواد', 'اشتباه گفتم', //
  'no', 'never mind', 'nevermind', 'forget it', 'scratch that',
];

/// Whether the words after the quote [said] take it back: "no, leave it", or a bare "don't" of two words.
bool _takenBack(String said, String message) {
  final part = ' ${wordsOf(said).join(' ')} ', whole = ' ${wordsOf(message).join(' ')} ';
  final at = whole.indexOf(part);
  if (at < 0) return false;
  // «بیست و نه» is a number.
  final after = whole.substring(at + part.length - 1).replaceAll(' و نه ', ' ');
  if (_takeBacks.any((w) => after.contains(' $w '))) return true;
  final clauses = clausesOf(message);
  final from = clauses.indexWhere((c) => isQuoteFrom(said, c));
  return from >= 0 && clauses.skip(from + 1).any((c) => wordsOf(c).length <= 2 && _refuses(c));
}

/// Words that make an order depend on something, or tell what somebody else said.
const _notNow = {
  'اگه', 'اگر', 'if', 'unless', //
  'گفت', 'گفته', 'گفتن', 'گفتند', 'میگه', 'میگن', 'میگفت', 'نوشته', 'نوشت', 'نوشتن', 'said', 'says', 'told', 'wrote',
};

bool _conditionalOrReported(String sentence) {
  final words = wordsOf(sentence), text = ' ${words.join(' ')} ';
  return words.any(_notNow.contains) || const [' می گه ', ' می گن ', ' می گفت '].any(text.contains);
}

/// Whether a line above the one with [said] announces a list or the words of somebody else, as in pasted text.
bool _underForeignLine(String said, String message) {
  final lines = message.split('\n');
  final at = lines.indexWhere((l) => isQuoteFrom(said, l));
  return lines.take(at < 0 ? 0 : at).any((l) => l.trim().endsWith(':') || _conditionalOrReported(l));
}

/// Order words that only name a thing. «وزنم ۸۲ نیست» and «می‌خوام وزنم ۷۵ بشه» name it too, but record nothing.
const _nouns = {'وزنم', 'فشارم'};
const _notSo = {'نیست', 'نبود', 'نشد', 'نشده', 'میخوام', 'میخواهم', 'کاش', 'کاشکی', 'بشه', 'بشود', 'برسه', 'برسد', 'باید', 'هدف', 'هدفم'};

bool _onlyNamed(String said, String message, String op) {
  final own = ' ${wordsOf(said).join(' ')} ';
  if ((_plain[op] ?? const []).any((w) => !_nouns.contains(w) && own.contains(' $w '))) return false;
  return clausesOf(message).any((c) {
    final words = wordsOf(c), text = ' ${words.join(' ')} ';
    return words.any(_nouns.contains) && (words.any(_notSo.contains) || text.contains(' می خوام ') || text.contains(' می خواهم '));
  });
}

final _quoted = RegExp('[«“„"]([^«»“”„"]+)[»”"]');

final _questionWords = {
  for (final w in const ['آیا', 'چی', 'چیه', 'چطور', 'چطوره', 'چطوری', 'چه', 'کی', 'کجا', 'چرا', 'چقدر', 'چند', 'کدوم', 'کدام', 'میشه', 'میشود', 'بهتره', 'بهتر است', 'should', 'what', 'why', 'how', 'can', 'could'])
    plainText(w),
};

bool _asks(String sentence) {
  final text = ' ${wordsOf(sentence).join(' ')} ';
  return sentence.contains('?') || sentence.contains('؟') || text.contains(' می شه ') || _questionWords.any((w) => text.contains(' $w '));
}

/// Order words that are a "do not" themselves, such as "do not suggest it again".
bool _ordersNot(String said, String op) {
  final text = ' ${wordsOf(said).join(' ')} ';
  return (_plain[op] ?? const []).any((w) => (w.contains('نده') || w.contains('don t')) && text.contains(' $w '));
}

/// Whether [said] orders this operation: it holds one of its order words, is no question and has no "do not".
bool isOrder(String said, String op) {
  final list = _plain[op];
  if (list == null || _asks(said)) return false;
  if (_ordersNot(said, op)) return true;
  if (_refuses(said)) return false;
  final text = ' ${wordsOf(said).join(' ')} ';
  return list.any((w) => text.contains(' $w '));
}

/// Whether the quote [said] stands in [message] inside a question, beside a refusal, in quotation marks, under a
/// condition or in the words of somebody else, or is taken back afterwards. The model chooses the quote, so what it
/// left out is looked at too.
bool _tornOut(String said, String message, String op) {
  List<String> around(List<String> parts) {
    final hits = [for (final p in parts) if (isQuoteFrom(said, p)) p];
    return hits.isEmpty ? [message] : hits;
  }

  final sentences = around(sentencesOf(message));
  if (sentences.any(_asks) || sentences.any(_conditionalOrReported) || _takenBack(said, message)) return true;
  if (_underForeignLine(said, message) || _onlyNamed(said, message, op)) return true;
  if (_quoted.allMatches(message).any((m) => isQuoteFrom(said, m[1]!))) return true;
  return !_ordersNot(said, op) && around(clausesOf(message)).any(_refuses);
}

final _yes = {
  for (final w in const ['آره', 'آرع', 'بله', 'باشه', 'باشد', 'اوکی', 'اوکیه', 'حتما', 'همین', 'همینو', 'همونو', 'همون', 'همان', 'قبوله', 'قبول', 'موافقم', 'yes', 'yep', 'ok', 'okay', 'sure'])
    plainText(w),
};

/// What may stand beside a yes without saying anything more.
final _besideYes = {
  for (final w in const [
    'رو', 'را', 'و', 'کار', 'کارو', 'این', 'اینو', 'انجام', 'انجامش', 'بده', 'بدید', 'بدهید', 'بدین', 'کن', 'کنید', 'کنین', 'بکن', 'بکنید', 'بزن', //
    'بزنید', 'لطفا', 'خوبه', 'خوب', 'خب', 'عالیه', 'عالی', 'درسته', 'است', 'ممنون', 'ممنونم', 'مرسی', 'مربی', 'جان', 'دیگه', //
    'please', 'do', 'it', 'that', 'this', 'thanks', 'thank', 'you', 'go', 'ahead', 'sounds', 'good', 'great', 'fine',
  ])
    plainText(w),
};

final _doIt = RegExp(r' (انجام(ش)? (بده|بدید|بدهید|بدین)|بکن|بکنید|do it|go ahead) ');

/// Whether a short message says yes and nothing else. «همین الان رسیدم» and «باشه بعدا» hold a word of agreement
/// too, but agree to nothing.
bool isAgreement(String message) {
  final words = wordsOf(message);
  return words.length <= 6 &&
      words.any(_yes.contains) &&
      words.every((w) => _yes.contains(w) || _besideYes.contains(w)) &&
      !_asks(message);
}

/// The numbers in a text, Persian ones and those written as words included. «هشتاد و پنج» is 85 and neither 80 nor
/// 5, «۸۲/۵» is 82.5.
Set<num> numbersIn(String text) => _numbers(text);

/// With [halves] the hour and the "half" of «۷ و نیم» stay apart, for times of the day.
Set<num> _numbers(String text, {bool halves = false}) {
  final signs = latinDigits(text)
      .replaceAllMapped(RegExp(r'\d{1,3}(?:[,،]\d{3})+(?!\d)'), (m) => m[0]!.replaceAll(RegExp('[,،]'), ''))
      .replaceAllMapped(RegExp(r'\d+(?:/\d+)+'), (m) {
    final p = m[0]!.split('/');
    if (p.length != 2) return p.join(' ');
    if (p[1].length == 1) return '${p[0]}.${p[1]}';
    return const {'25', '50', '75'}.contains(p[1]) ? '${p[0]}.${p[1]} ${p[0]} ${p[1]}' : p.join(' ');
  });
  // «سی سی» is a unit here, not thirty twice.
  final words = plainText(signs)
      .replaceAll('سی سی', ' ')
      // "10x80", "45s"
      .replaceAllMapped(RegExp(r'\d+(?:\.\d+)?'), (m) => ' ${m[0]} ')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  String at(int i) => i < words.length ? words[i] : '';
  final out = <num>{};
  for (var i = 0; i < words.length; i++) {
    final digits = num.tryParse(words[i]);
    var n = digits ?? _numberWords[words[i]];
    if (n == null) continue;
    // «پنج شنبه» is a day.
    if (at(i + 1).startsWith('شنبه')) continue;
    if (n != 1000 && at(i + 1) == 'هزار') {
      n *= 1000;
      i++;
    }
    var place = _place(n);
    while (at(i + 1) == 'و') {
      final w = at(i + 2);
      if (w == 'نیم' && wholeOf(n) != null) {
        if (halves) {
          out.addAll([n!, 0.5]);
        }
        n = n! + 0.5;
        i += 2;
        break;
      }
      // Digits joined by "and" are two numbers, words are one: «۱۰ و ۸», «هشتاد و پنج».
      final next = w == 'نه' ? 9 : _numberWords[w];
      if (next == null || next < 1 || next >= place || (digits != null && place < 1000)) break;
      n = n! + next;
      place = _place(next);
      i += 2;
    }
    out.add(n!);
  }
  return out;
}

/// What may still follow after «و»: below 1000 after thousands, below 100 after hundreds, below 10 after tens.
num _place(num n) => n >= 1000 && n % 1000 == 0
    ? 1000
    : n >= 100 && n % 100 == 0
        ? 100
        : n >= 20 && n % 10 == 0
            ? 10
            : 0;

/// «نه» alone is left out because it mostly means no.
const _numberWords = {
  'یک': 1, 'یه': 1, 'دو': 2, 'سه': 3, 'چهار': 4, 'پنج': 5, 'شش': 6, 'شیش': 6, 'هفت': 7, 'هشت': 8, 'ده': 10, //
  'یازده': 11, 'دوازده': 12, 'سیزده': 13, 'چهارده': 14, 'پانزده': 15, 'پونزده': 15, 'شانزده': 16, 'شونزده': 16, 'هفده': 17, 'هیفده': 17,
  'هجده': 18, 'هیجده': 18, 'نوزده': 19, 'بیست': 20, 'سی': 30, 'چهل': 40, 'پنجاه': 50, 'شصت': 60, 'هفتاد': 70,
  'هشتاد': 80, 'نود': 90, 'صد': 100, 'یکصد': 100, 'دویست': 200, 'سیصد': 300, 'چهارصد': 400, 'پانصد': 500, 'پونصد': 500, 'ششصد': 600,
  'شیشصد': 600, 'هفتصد': 700, 'هشتصد': 800, 'نهصد': 900, 'هزار': 1000, 'نیم': 0.5, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5,
  'ten': 10,
};

/// Units the actions do not take. With one of them in the message its numbers mean something else.
const _otherUnits = {'پوند', 'اونس', 'اینچ', 'مایل', 'lb', 'lbs', 'pound', 'pounds', 'oz', 'ounce', 'ounces', 'inch', 'inches', 'mile', 'miles'};

/// Weights, amounts and settings of an action that the person must have said themselves before it may run at once.
/// Dates and places in a list are shown in the change line instead, and so are the estimated macros of a food.
Set<num> spokenNumbers(CoachAction a) {
  final out = <num>{};
  void sets(Iterable<SetSpec> list) {
    for (final s in list) {
      out.addAll([?s.reps, ?s.repsMax, ?s.rightReps, ?s.weight, ?s.rpe, ?s.sec, ?s.km]);
    }
  }

  for (final e in a.fields.entries) {
    if (const {'set', 'position', 'colour'}.contains(e.key)) continue;
    // The only amount that is a text.
    if (e.key == 'dose') out.addAll(numbersIn('${e.value}'));
    switch (e.value) {
      case final num v:
        out.add(v);
      case final List<SetSpec> v:
        sets(v);
      case final List<num> v:
        out.addAll(v);
      case final List<(num, int)> v:
        for (final (x, n) in v) {
          out.addAll([x, n]);
        }
    }
  }
  for (final i in a.items) {
    out.addAll([?i.amount, ?i.rest]);
    sets(i.sets);
  }
  return out;
}

final _night = RegExp(r'(^| )(شب|نصفه شب|نیمه شب|night|midnight)( |$)');
final _evening = RegExp(r'(^| )(عصر|شب|ظهر|بعد از ظهر|بعدازظهر|غروب|pm|evening|night)( |$)');

/// Times of the day that are settings must have been said: "7:30", or "19:30" for half past seven in the evening.
bool _timesSaid(CoachAction a, String message) {
  if (!const {'set_reminders', 'edit_supplement'}.contains(a.op)) return true;
  final spoken = _numbers(message, halves: true), text = plainText(message);
  final late = _evening.hasMatch(text), night = _night.hasMatch(text);
  for (final v in a.fields.values) {
    final m = v is String && v.contains(':') ? minuteOf(v) : null;
    if (m == null) continue;
    final h = m ~/ 60, min = m % 60;
    // «۱۲ شب» is midnight and «۲ شب» comes before the morning.
    final hour = (spoken.contains(h) && !(late && h < 12 && !(night && h < 5)) && !(night && h == 12)) ||
        (late && h > 12 && spoken.contains(h - 12) && !(night && h < 17)) ||
        (night && h == 0 && spoken.contains(12));
    if (!hour) return false;
    if (min != 0 && !spoken.contains(min) && !(min == 30 && spoken.contains(0.5))) return false;
  }
  return true;
}

enum Decision { now, card }

typedef DecisionReason = ({Decision decision, String because});

/// Decides whether a checked group may run at once or must be shown as a card first. At once only when every point
/// is met: each operation allows it, its quote is really in the message and holds an order for it, all numbers were
/// said by the person, and nothing foreign was part of the request. A wrong answer costs one tap, never data.
///
/// [coachSaid] is the coach's last message. When the person clearly agrees to it («آره همینو انجام بده»), that is
/// the order, and its numbers count as said. Whether the action is the one that was offered is not known here: the
/// caller compares it with the stored proposal.
DecisionReason decide(List<CoachAction> group,
    {required String message, String coachSaid = '', bool foreignContent = false}) {
  DecisionReason card(String why) => (decision: Decision.card, because: why);
  if (group.isEmpty) return card('empty');
  if (foreignContent) return card('foreign content');
  // «باشه» after a mere remark is no order; «آره همینو انجام بده» is one after any proposal.
  final agreed = coachSaid.trim().isNotEmpty &&
      isAgreement(message) &&
      (coachSaid.contains(RegExp('[?؟]')) || _doIt.hasMatch(' ${wordsOf(message).join(' ')} '));
  final told = agreed ? '$message $coachSaid' : message;
  final spoken = numbersIn(told), otherUnits = wordsOf(told).any(_otherUnits.contains);
  for (final a in group) {
    if (a.mode == Mode.ask) return card('${a.op} always asks');
    if (!isQuoteFrom(a.said, message)) return card('${a.op}: quote not in the message');
    if (!agreed) {
      if (!isOrder(a.said, a.op)) return card('${a.op}: no order');
      if (_tornOut(a.said, message, a.op)) return card('${a.op}: a question or a refusal');
    }
    final numbers = spokenNumbers(a);
    if (!numbers.every((n) => spoken.contains(n) || spoken.contains(n.abs())) || !_timesSaid(a, told)) {
      return card('${a.op}: a number nobody said');
    }
    if (otherUnits && numbers.isNotEmpty) return card('${a.op}: a number in another unit');
  }
  return (decision: Decision.now, because: '');
}
