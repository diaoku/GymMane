import 'numbers.dart';

/// How the coach talks to a person. The person picks it and can change it at any time.
enum Tone {
  /// «رفیق حرفه‌ای»: "to", short, with numbers, no blame.
  friend('رفیق حرفه‌ای', '۳ تا از ۴ جلسه رو زدی. فردا سینه‌ست.'),

  /// «سخت‌گیر»: "to", direct, never insulting.
  strict('سخت‌گیر', 'یک جلسه جا ماند. فردا ساعت ۶، سینه.'),

  /// «رسمی»: "shoma".
  polite('رسمی', 'شما ۳ جلسه از ۴ جلسه را انجام دادید.');

  const Tone(this.fa, this.example);

  final String fa;
  final String example;

  /// Reads a stored value and the answers of the questionnaire, which explain the tone behind its name:
  /// «سخت‌گیر (تو، رک و مستقیم)».
  static Tone of(Object? v) {
    final s = '${v ?? ''}'.trim();
    if (s == 'strict' || s == 'دقیق و سخت‌گیر' || s.startsWith(strict.fa)) return strict;
    if (s == 'polite' || s.startsWith(polite.fa) || s.startsWith('مؤدب')) return polite;
    return friend;
  }
}

/// One fixed text in all three tones. All of them have the same `{places}`.
class ToneText {
  const ToneText({required this.friend, required this.strict, required this.polite});

  final String friend;
  final String strict;
  final String polite;

  String of(Tone tone) => switch (tone) { Tone.friend => friend, Tone.strict => strict, Tone.polite => polite };
}

final _place = RegExp(r'\{([a-z]+)\}');

Set<String> placesIn(String text) => {for (final m in _place.allMatches(text)) m[1]!};

/// The text [id] in [tone] with its places filled in. Numbers are written in Persian. A missing or unknown value is
/// a mistake in the program and throws, so that no one ever reads "{n}".
String say(String id, Tone tone, [Map<String, Object> values = const {}]) {
  final t = coachTexts[id];
  if (t == null) throw ArgumentError.value(id, 'id', 'no such text');
  final text = t.of(tone);
  final places = placesIn(text);
  for (final k in values.keys) {
    if (!places.contains(k)) throw ArgumentError.value(k, 'values', 'not in "$id"');
  }
  return text.replaceAllMapped(_place, (m) {
    final v = values[m[1]!];
    if (v == null) throw ArgumentError.value(m[1], 'values', 'missing for "$id"');
    return v is num ? faNum(v) : '$v';
  });
}

/// Every fixed text the coach says: notifications, cards, reasons, change lines and errors. Plain button labels
/// belong to the page.
const coachTexts = <String, ToneText>{
  // ---------- notifications ----------
  'push.checkin.title': ToneText(friend: 'چک‌این امروز', strict: 'چک‌این امروز', polite: 'چک‌این امروز'),
  'push.checkin': ToneText(
      friend: 'وزن، خواب و حالت رو ثبت کن تا برنامه‌ی امروز رو باهاش جور کنم.',
      strict: 'وزن، خواب و حالت را ثبت کن. یک دقیقه.',
      polite: 'لطفاً وزن، خواب و حالتان را ثبت کنید تا برنامه‌ی امروز با آن هماهنگ شود.'),
  'push.training.title': ToneText(friend: '{name}', strict: '{name}', polite: '{name}'),
  'push.training': ToneText(
      friend: '{moves}، حدود {min} دقیقه. آماده‌ای؟',
      strict: '{moves}، {min} دقیقه. شروع کن.',
      polite: '{moves}، حدود {min} دقیقه. هر وقت آماده بودید شروع کنید.'),
  'push.meal.title': ToneText(friend: '{meal}، {time}', strict: '{meal}، {time}', polite: '{meal}، {time}'),
  'push.meal': ToneText(friend: '{items}. نوش جونت.', strict: '{items}. بعدش ثبتش کن.', polite: '{items}. نوش جانتان.'),
  'push.water.title': ToneText(friend: 'آب', strict: 'آب', polite: 'آب'),
  'push.water': ToneText(
      friend: 'یه لیوان آب بخور. تا الان {done} از {goal} لیتر.',
      strict: 'یک لیوان آب. {done} از {goal} لیتر.',
      polite: 'لطفاً یک لیوان آب بنوشید. تا الان {done} از {goal} لیتر.'),
  'push.supplements.title': ToneText(friend: 'مکمل', strict: 'مکمل', polite: 'مکمل'),
  'push.supplements': ToneText(friend: 'وقتشه: {names}', strict: 'الان: {names}', polite: 'زمان مصرف: {names}'),
  'push.sleep.title': ToneText(friend: 'وقت خواب', strict: 'وقت خواب', polite: 'وقت خواب'),
  'push.sleep': ToneText(
      friend: 'خواب خوب نصف ریکاوریه. گوشی رو بذار کنار.',
      strict: 'گوشی را بگذار کنار و بخواب.',
      polite: 'خواب خوب نیمی از ریکاوری است. بهتر است گوشی را کنار بگذارید.'),
  'push.missed.title': ToneText(friend: '{name} چطور شد؟', strict: '{name} ثبت نشده', polite: '{name} چطور پیش رفت؟'),
  'push.missed': ToneText(
      friend: 'اگه زدی، با یه لمس ثبتش کن. اگه نشد، بقیه‌ی هفته رو می‌چینیم.',
      strict: 'زدی؟ ثبتش کن. نزدی؟ بقیه‌ی هفته را می‌چینیم.',
      polite: 'اگر انجام دادید با یک لمس ثبت کنید. اگر نشد، بقیه‌ی هفته را با هم می‌چینیم.'),
  'push.evening.title': ToneText(friend: 'امروز چی جا موند؟', strict: 'جمع‌بندی امروز', polite: 'جمع‌بندی امروز'),
  'push.evening': ToneText(
      friend: '{gaps} هنوز خالیه. یه جمله بگو، خودم ثبتش می‌کنم.',
      strict: '{gaps} خالی است. در یک جمله بگو.',
      polite: '{gaps} هنوز ثبت نشده است. در یک جمله بفرمایید تا ثبت شود.'),
  'push.report.title': ToneText(friend: 'هفته‌ت آماده‌ست', strict: 'گزارش هفته', polite: 'گزارش هفتگی شما'),
  'push.report': ToneText(
      friend: 'گزارش این هفته و برنامه‌ی هفته‌ی بعد آماده‌ست. یه نگاه بنداز.',
      strict: 'گزارش و هفته‌ی بعد آماده است. ببین و قبول کن.',
      polite: 'گزارش این هفته و برنامه‌ی هفته‌ی بعد آماده است. لطفاً نگاهی بیندازید.'),
  'push.smoking.title': ToneText(friend: 'ترک سیگار', strict: 'ترک سیگار', polite: 'ترک سیگار'),
  'push.smoking': ToneText(
      friend: 'سیگارهای امروز رو ثبت کن. تا الان {n} نخ کمتر کشیدی.',
      strict: 'امروز را ثبت کن. تا الان {n} نخ کمتر.',
      polite: 'لطفاً سیگارهای امروز را ثبت کنید. تا امروز {n} نخ کمتر کشیده‌اید.'),
  'push.blood.title': ToneText(friend: 'آزمایش خون', strict: 'آزمایش خون', polite: 'آزمایش خون'),
  'push.blood': ToneText(
      friend: 'از آزمایش آخرت بیشتر از {months} ماه گذشته. وقتشه دوباره بدی.',
      strict: 'بیش از {months} ماه از آزمایش آخرت گذشته. نوبت بگیر.',
      polite: 'بیش از {months} ماه از آخرین آزمایش شما گذشته است. وقت آن است که دوباره انجام دهید.'),
  'push.blood.first': ToneText(
      friend: 'هنوز آزمایشی ثبت نکردی. اگه داری، نتیجه‌ش رو بفرست.',
      strict: 'آزمایشی ثبت نشده. نتیجه را بفرست.',
      polite: 'هنوز آزمایشی ثبت نشده است. اگر دارید، نتیجه را بفرستید.'),
  'push.tests.title': ToneText(friend: 'تست‌های دوره‌ای', strict: 'تست‌های دوره‌ای', polite: 'تست‌های دوره‌ای'),
  'push.tests': ToneText(
      friend: 'وقت تست‌های شش هفته‌ایه: قدرت، کوپر، انعطاف و ضربان.',
      strict: 'تست شش هفته: قدرت، کوپر، انعطاف، ضربان. انجام بده و ثبت کن.',
      polite: 'زمان تست‌های شش هفته‌ای است: قدرت، کوپر، انعطاف و ضربان. لطفاً نتیجه را ثبت کنید.'),
  'push.suppend.title': ToneText(friend: 'پایان {name}', strict: 'پایان {name}', polite: 'پایان {name}'),
  'push.suppend': ToneText(
      friend: 'دوره‌ی {name} امروز تموم می‌شه. ادامه بدیم؟',
      strict: 'دوره‌ی {name} امروز تمام است. ادامه یا نه؟',
      polite: 'دوره‌ی {name} امروز تمام می‌شود. مایلید ادامه دهید؟'),
  'push.photo.title': ToneText(friend: 'عکس پیشرفت', strict: 'عکس پیشرفت', polite: 'عکس پیشرفت'),
  'push.photo': ToneText(
      friend: 'وقت عکس جدیده. همون نور و همون زاویه‌ی قبل.',
      strict: 'عکس تازه بگیر. همان نور، همان زاویه.',
      polite: 'زمان عکس تازه است. لطفاً با همان نور و زاویه‌ی قبل بگیرید.'),
  'push.test.title': ToneText(friend: 'مربیتم', strict: 'مربیتم', polite: 'مربیتم'),
  'push.test': ToneText(friend: 'اعلان‌ها کار می‌کنه.', strict: 'اعلان‌ها کار می‌کند.', polite: 'اعلان‌های شما کار می‌کند.'),

  // ---------- the talk ----------
  'chat.wait': ToneText(friend: 'دارم نگاه می‌کنم…', strict: 'بررسی می‌کنم…', polite: 'در حال بررسی هستم…'),
  'chat.offline': ToneText(
      friend: 'روی گوشی ذخیره شد؛ وقتی اینترنت وصل شد می‌فرستم.',
      strict: 'روی گوشی ذخیره شد. با وصل‌شدن اینترنت می‌رود.',
      polite: 'روی گوشی شما ذخیره شد و پس از وصل‌شدن اینترنت فرستاده می‌شود.'),
  'chat.failed': ToneText(
      friend: 'جوابی نرسید. چیزی تغییر نکرد.', strict: 'جواب نرسید. چیزی عوض نشد.', polite: 'پاسخی نرسید. چیزی تغییر نکرده است.'),
  'chat.nochange': ToneText(friend: 'چیزی تغییر نکرد.', strict: 'چیزی عوض نشد.', polite: 'چیزی تغییر نکرده است.'),
  'chat.refused': ToneText(
      friend: 'این یکی رو نتونستم انجام بدم: {what}',
      strict: 'این انجام نشد: {what}',
      polite: 'متأسفانه این مورد انجام نشد: {what}'),
  'chat.which': ToneText(friend: 'منظورت کدومه: {names}؟', strict: 'کدام: {names}؟', polite: 'منظورتان کدام است: {names}؟'),
  'chat.novoice': ToneText(
      friend: 'بدون اینترنت گفتار کار نمی‌کنه؛ بنویس.',
      strict: 'بدون اینترنت گفتار نیست. بنویس.',
      polite: 'بدون اینترنت گفتار کار نمی‌کند؛ لطفاً بنویسید.'),
  'chat.cap': ToneText(
      friend: 'سهم هوش مصنوعی این ماهت تموم شد. برنامه و ثبت‌ها مثل قبل کار می‌کنن.',
      strict: 'سهم هوش مصنوعی این ماه تمام شد. برنامه و ثبت‌ها سر جایش است.',
      polite: 'سهم هوش مصنوعی این ماه شما تمام شد. برنامه و ثبت‌ها مثل قبل کار می‌کنند.'),
  'chat.nocap': ToneText(
      friend: 'هوش مصنوعی برات هنوز روشن نشده؛ به مدیر بگو.',
      strict: 'هوش مصنوعی هنوز روشن نیست. به مدیر بگو.',
      polite: 'هوش مصنوعی هنوز برای شما روشن نشده است؛ لطفاً به مدیر بگویید.'),

  // ---------- changes ----------
  'change.done': ToneText(friend: '{n} تغییر انجام شد', strict: '{n} تغییر انجام شد', polite: '{n} تغییر برای شما انجام شد'),
  'change.moved': ToneText(friend: '{name} رفت {day}', strict: '{name}: {day}', polite: '{name} به {day} منتقل شد'),
  'change.from': ToneText(friend: '{what}: {old} شد {now}', strict: '{what}: {old} ← {now}', polite: '{what} از {old} به {now} تغییر کرد'),
  'change.added': ToneText(friend: '{what} اضافه شد', strict: '{what}: اضافه شد', polite: '{what} اضافه شده است'),
  'change.removed': ToneText(friend: '{what} حذف شد', strict: '{what}: حذف شد', polite: '{what} حذف شده است'),
  'change.undone': ToneText(friend: 'برگشت سر جاش', strict: 'برگشت', polite: 'به حالت قبل برگشت'),
  'change.old': ToneText(
      friend: 'برنامه از وقتی این پیشنهاد رو دادم عوض شده. دوباره نگاه کنم؟',
      strict: 'برنامه بعد از این پیشنهاد عوض شده. دوباره بررسی لازم است.',
      polite: 'برنامه پس از این پیشنهاد تغییر کرده است. مایلید دوباره بررسی شود؟'),
  'change.keep': ToneText(
      friend: 'این مورد بعداً عوض شده؛ همون بمونه یا برگرده؟',
      strict: 'این مورد بعداً عوض شده. بماند یا برگردد؟',
      polite: 'این مورد بعداً تغییر کرده است؛ مایلید بماند یا برگردد؟'),
  'change.gone': ToneText(
      friend: 'این روز دیگه تو برنامه نیست؛ برنمی‌گرده.',
      strict: 'این روز دیگر در برنامه نیست. برنمی‌گردد.',
      polite: 'این روز دیگر در برنامه نیست و برگرداندن آن ممکن نیست.'),
  'change.later': ToneText(
      friend: 'بعد از تمرینت انجامش می‌دم.',
      strict: 'بعد از پایان تمرین اعمال می‌شود.',
      polite: 'پس از پایان تمرین شما اعمال می‌شود.'),
  'change.other': ToneText(
      friend: 'روی اون یکی دستگاهت «{name}» رو انتخاب کردی.',
      strict: 'روی دستگاه دیگر «{name}» انتخاب شده.',
      polite: 'روی دستگاه دیگر شما «{name}» انتخاب شده است.'),
  'change.delete': ToneText(friend: 'از تاریخچه حذفش کنم؟ {what}', strict: 'حذف شود؟ {what}', polite: 'مایلید از تاریخچه حذف شود؟ {what}'),

  // ---------- options ----------
  'option.goal': ToneText(friend: 'هدفت سر جاش می‌مونه', strict: 'هدف ثابت می‌ماند', polite: 'هدف شما حفظ می‌شود'),
  'option.week': ToneText(friend: 'هفته‌ت: {what}', strict: 'هفته: {what}', polite: 'هفته‌ی شما: {what}'),
  'option.lighter': ToneText(
      friend: 'نسخه‌ی سبک: {n} حرکت، حدود {min} دقیقه', strict: 'سبک: {n} حرکت، {min} دقیقه', polite: 'نسخه‌ی سبک: {n} حرکت، حدود {min} دقیقه برای شما'),
  'option.less': ToneText(friend: 'این هفته {n} ست {muscle} کمتر می‌زنی', strict: '{muscle}: {n} ست کمتر', polite: 'این هفته {n} ست {muscle} کمتر انجام می‌دهید'),
  'option.nofree': ToneText(
      friend: 'تو ۷ روز آینده روز خالی نداری؛ با این گزینه حجم این هفته کمتر می‌شه.',
      strict: 'روز خالی در ۷ روز آینده نیست. حجم این هفته کم می‌شود.',
      polite: 'در ۷ روز آینده روز خالی ندارید؛ با این گزینه حجم این هفته کمتر می‌شود.'),
  'option.chosen': ToneText(friend: 'انتخابت شد: {name}', strict: 'انتخاب شد: {name}', polite: 'انتخاب شما: {name}'),

  // ---------- reasons of the fixed rules ----------
  'why.said': ToneText(friend: 'چون خودت گفتی.', strict: 'خودت گفتی.', polite: 'چون خودتان فرمودید.'),
  'why.plan': ToneText(friend: 'تا با بقیه‌ی هفته‌ت جور باشه.', strict: 'برای هماهنگی با هفته.', polite: 'تا با بقیه‌ی هفته‌ی شما هماهنگ باشد.'),
  'why.sick': ToneText(
      friend: 'چون مریضی؛ بدنت الان استراحت می‌خواد.', strict: 'مریضی. تمرین نداریم.', polite: 'چون بیمار هستید؛ بدنتان به استراحت نیاز دارد.'),
  'why.travel': ToneText(
      friend: 'چون سفری؛ حرکت‌ها بدون دستگاهن.', strict: 'سفر: حرکت‌ها بدون دستگاه.', polite: 'چون در سفر هستید، حرکت‌ها بدون دستگاه‌اند.'),
  'why.light': ToneText(friend: 'چون امروز رو سبک خواستی.', strict: 'امروز سبک است.', polite: 'چون امروز را سبک خواستید.'),
  'why.injury': ToneText(
      friend: 'به‌خاطر {area}: «{old}» رفت، «{now}» اومد.',
      strict: '{area}: به جای «{old}»، «{now}».',
      polite: 'به خاطر {area} شما «{old}» با «{now}» جایگزین شد.'),
  'why.injury.none': ToneText(
      friend: 'به‌خاطر {area}، «{old}» رو برداشتم.', strict: '{area}: «{old}» حذف شد.', polite: 'به خاطر {area} شما «{old}» برداشته شد.'),
  'why.sleep': ToneText(friend: 'چون فقط {hours} ساعت خوابیدی.', strict: 'خواب: {hours} ساعت.', polite: 'چون فقط {hours} ساعت خوابیده‌اید.'),
  'why.time': ToneText(friend: 'تا تو {min} دقیقه تموم بشه.', strict: 'برای {min} دقیقه.', polite: 'تا در {min} دقیقه‌ی شما جا شود.'),

  // ---------- day status ----------
  'day.better': ToneText(friend: 'بهتری؟', strict: 'خوب شدی؟', polite: 'بهتر هستید؟'),
  'day.back': ToneText(friend: 'از سفر برگشتی؟', strict: 'سفر تمام شد؟', polite: 'از سفر برگشته‌اید؟'),
  'day.sick': ToneText(
      friend: 'استراحت کن و آب زیاد بخور. برنامه منتظرت می‌مونه.',
      strict: 'استراحت کن. برنامه نگه داشته می‌شود.',
      polite: 'لطفاً استراحت کنید و آب کافی بنوشید. برنامه‌ی شما محفوظ است.'),
  'day.until': ToneText(friend: 'تا کی؟', strict: 'تا کی؟', polite: 'تا چه روزی؟'),

  // ---------- injury ----------
  'injury.ask': ToneText(friend: '{area} امروز چطوره؟', strict: '{area}: بهتر، همان، بدتر؟', polite: '{area} شما امروز چطور است؟'),
  'injury.open': ToneText(
      friend: 'از این به بعد حرکت‌هایی که به {area} فشار میاره رو نمی‌ذارم، تا خودت بگی خوب شده.',
      strict: 'حرکت‌های فشارآور به {area} بسته شد. وقتی خوب شد خودت ببند.',
      polite: 'حرکت‌هایی که به {area} فشار می‌آورند تا زمانی که خودتان بگویید کنار گذاشته می‌شوند.'),
  'injury.close': ToneText(
      friend: '{area} کامل خوب شده؟ حرکت‌ها برمی‌گردن.',
      strict: '{area} خوب شد؟ حرکت‌ها برمی‌گردد.',
      polite: '{area} شما کاملاً خوب شده است؟ حرکت‌ها برمی‌گردند.'),
  'injury.own': ToneText(
      friend: 'این حرکت با آسیب {area} جور نیست. نسخه‌ی امن رو باز کنم؟',
      strict: 'این حرکت برای {area} مناسب نیست. نسخه‌ی امن هست.',
      polite: 'این حرکت برای {area} شما مناسب نیست. مایلید نسخه‌ی امن باز شود؟'),
  'injury.pain': ToneText(
      friend: 'چند روزه از {area} درد داری. آسیب ثبت کنم؟',
      strict: '{area} چند روز است درد دارد. آسیب ثبت شود؟',
      polite: 'چند روز است {area} شما درد دارد. مایلید آسیب ثبت شود؟'),
  'injury.unchecked': ToneText(
      friend: 'هنوز متخصصی این جدول رو بررسی نکرده؛ جای نظر پزشکت رو نمی‌گیره.',
      strict: 'هنوز متخصص این جدول را بررسی نکرده. جای پزشک نیست.',
      polite: 'هنوز متخصص این جدول را بررسی نکرده است و جای نظر پزشک شما را نمی‌گیرد.'),
  'doctor.stop': ToneText(
      friend: 'این علامت‌ها رو باید پزشک ببینه. تمرین رو همین حالا متوقف کن و برو دکتر. اگه حالت بده، زنگ بزن ۱۱۵.',
      strict: 'تمرین را متوقف کن. این علامت‌ها را باید پزشک ببیند. حالت بد است؟ ۱۱۵.',
      polite: 'این علامت‌ها را باید پزشک ببیند. لطفاً تمرین را همین حالا متوقف کنید. اگر حالتان بد است با ۱۱۵ تماس بگیرید.'),
  'doctor.chest': ToneText(
      friend: 'درد عضله‌ست یا فشار و درد داخل قفسه‌ی سینه؟',
      strict: 'درد عضله است یا فشار داخل قفسه‌ی سینه؟',
      polite: 'درد عضله است یا فشار و درد داخل قفسه‌ی سینه را حس می‌کنید؟'),

  // ---------- sessions ----------
  'session.temporary': ToneText(
      friend: 'این جلسه موقته؛ مربی بعداً دقیقش می‌کنه.',
      strict: 'جلسه‌ی موقت. مربی بعداً دقیقش می‌کند.',
      polite: 'این جلسه موقت است؛ مربی بعداً آن را برای شما دقیق می‌کند.'),
  'session.ten': ToneText(friend: 'فقط ۱۰ دقیقه. بعدش اگه خواستی بس کن.', strict: '۱۰ دقیقه. شروع کن.', polite: 'فقط ۱۰ دقیقه. بعد از آن هر وقت خواستید تمام کنید.'),
  'session.ten.done': ToneText(friend: 'همین بس بود، ثبت شد. دمت گرم.', strict: 'ثبت شد. همین کافی بود.', polite: 'همین کافی بود و ثبت شد. خسته نباشید.'),
  'session.approx': ToneText(
      friend: 'تقریبی: تو حجمت حساب شده، تو رکوردت نه.',
      strict: 'تقریبی: در حجم بله، در رکورد نه.',
      polite: 'تقریبی: در حجم شما حساب شده است، در رکورد نه.'),
  'comeback.wait': ToneText(
      friend: '{n} روز از آخرین تمرینت گذشته. دارم جلسه‌ی برگشتت رو می‌چینم…',
      strict: '{n} روز از آخرین تمرین گذشته. جلسه‌ی برگشت در راه است…',
      polite: '{n} روز از آخرین تمرین شما گذشته است. جلسه‌ی برگشت شما در حال آماده‌شدن است…'),
  'comeback.week': ToneText(
      friend: 'خوب برگشتی. هفته‌ی تازه بچینیم؟', strict: 'برگشت تمام شد. هفته‌ی تازه؟', polite: 'خوش برگشتید. مایلید هفته‌ی تازه چیده شود؟'),
  'recap.ask': ToneText(friend: 'تمرین {name} چطور شد؟', strict: 'تمرین {name}: زدی؟', polite: 'تمرین {name} چطور پیش رفت؟'),
  'recap.left': ToneText(friend: 'فقط این {n} ست مونده.', strict: '{n} ست مانده.', polite: 'فقط این {n} ست از تمرین شما مانده است.'),
  'recap.no': ToneText(
      friend: 'اشکالی نداره. بقیه‌ی هفته رو چطور بچینیم؟',
      strict: 'باشد. بقیه‌ی هفته را بچینیم.',
      polite: 'اشکالی ندارد. مایلید بقیه‌ی هفته چطور چیده شود؟'),
  'recap.sentence': ToneText(
      friend: 'یا تو یه جمله بگو: ست آخر اسکوات ۶ تا، پرس پا نزدم',
      strict: 'یا در یک جمله: ست آخر اسکوات ۶ تا، پرس پا نزدم',
      polite: 'یا در یک جمله بفرمایید: ست آخر اسکوات ۶ تا، پرس پا نزدم'),

  // ---------- evening, week, calories, patterns ----------
  'evening.ask': ToneText(friend: 'امروز چی جا موند؟ تو یه جمله بگو.', strict: 'امروز چه چیزی جا ماند؟', polite: 'امروز چه چیزی جا ماند؟ در یک جمله بفرمایید.'),
  'evening.full': ToneText(friend: 'همه‌چیز ثبت شده. شبت خوش.', strict: 'همه‌چیز ثبت است. شب خوش.', polite: 'همه‌چیز ثبت شده است. شبتان خوش.'),
  'week.ready': ToneText(friend: 'هفته‌ت آماده‌ست.', strict: 'هفته آماده است.', polite: 'هفته‌ی شما آماده است.'),
  'week.adherence': ToneText(
      friend: '{done} تا از {all} جلسه رو زدی. بعدی: {next}.',
      strict: '{done} از {all} جلسه. بعدی: {next}.',
      polite: 'شما {done} جلسه از {all} جلسه را انجام دادید. جلسه‌ی بعد: {next}.'),
  'week.free': ToneText(
      friend: 'این گزارش رو از روی عددهات ساختم؛ برنامه‌ی این هفته ادامه داره.',
      strict: 'گزارش از روی عددهاست. برنامه‌ی این هفته ادامه دارد.',
      polite: 'این گزارش از روی عددهای شما ساخته شده و برنامه‌ی این هفته ادامه دارد.'),
  'calories.ask': ToneText(
      friend: '{reason} کالری روزانه‌ت از {old} بشه {now}؟',
      strict: '{reason} کالری: {old} بشود {now}؟',
      polite: '{reason} مایلید کالری روزانه‌ی شما از {old} به {now} تغییر کند؟'),
  'calories.flat': ToneText(
      friend: 'وزنت {n} هفته‌ست ثابت مونده و هدفت کم کردنه.',
      strict: 'وزن {n} هفته ثابت، هدف: کم کردن.',
      polite: 'وزن شما {n} هفته ثابت مانده و هدفتان کم کردن است.'),
  'calories.gain': ToneText(
      friend: 'وزنت {n} هفته‌ست بالا نرفته و هدفت اضافه کردنه.',
      strict: 'وزن {n} هفته بالا نرفته، هدف: اضافه کردن.',
      polite: 'وزن شما {n} هفته بالا نرفته و هدفتان اضافه کردن است.'),
  'calories.fast': ToneText(
      friend: 'وزنت هفته‌ای {kg} کیلو عوض می‌شه؛ تندتر از هدفته.',
      strict: 'هفته‌ای {kg} کیلو؛ تندتر از هدف.',
      polite: 'وزن شما هفته‌ای {kg} کیلو تغییر می‌کند که از هدفتان تندتر است.'),
  'calories.trend': ToneText(
      friend: 'روند وزنت: {now} در هفته، هدفت: {goal}.',
      strict: 'روند وزن: {now} در هفته، هدف: {goal}.',
      polite: 'روند وزن شما {now} در هفته است و هدفتان {goal}.'),
  'pattern.day': ToneText(
      friend: '{n} تا {day} پشت هم نشد. {day}ها رو سبک‌تر کنم یا ببرم یه روز دیگه؟',
      strict: '{n} {day} پشت هم نشد. سبک‌تر، یا روز دیگر؟',
      polite: '{n} {day} پشت سر هم انجام نشد. مایلید {day}ها سبک‌تر شود یا به روز دیگری برود؟'),

  // ---------- price and jobs ----------
  'price.known': ToneText(
      friend: '{what}، حدود {price} تومن (میانگین {n} بار قبلی خودت)',
      strict: '{what}، حدود {price} تومان، میانگین {n} بار قبل',
      polite: '{what}، حدود {price} تومان (میانگین {n} بار قبلی شما)'),
  'price.unknown': ToneText(
      friend: 'هنوز نمی‌دونم چقدر می‌شه؛ بار اولته.', strict: 'قیمت معلوم نیست؛ بار اول است.', polite: 'هزینه هنوز معلوم نیست؛ برای شما بار اول است.'),
  'job.ready': ToneText(friend: '{what} آماده‌ست. یه نگاه بنداز.', strict: '{what} آماده است. ببین.', polite: '{what} آماده است. لطفاً نگاهی بیندازید.'),
  'job.broken': ToneText(
      friend: 'ساختن {what} نصفه موند. هر وقت خواستی دوباره بزن.',
      strict: '{what} نصفه ماند. دوباره بزن.',
      polite: 'ساختن {what} ناتمام ماند. هر وقت مایل بودید دوباره بزنید.'),

  // ---------- craving ----------
  'craving.start': ToneText(friend: 'سه دقیقه با من بمون. اوجش زود رد می‌شه.', strict: 'سه دقیقه صبر کن. می‌گذرد.', polite: 'سه دقیقه همراه من باشید. اوج آن زود می‌گذرد.'),
  'craving.breath': ToneText(
      friend: 'آروم نفس بکش: ۴ ثانیه تو، ۶ ثانیه بیرون.', strict: 'نفس: ۴ ثانیه تو، ۶ ثانیه بیرون.', polite: 'آرام نفس بکشید: ۴ ثانیه دم، ۶ ثانیه بازدم.'),
  'craving.water': ToneText(friend: 'یه لیوان آب خنک رو جرعه‌جرعه بخور.', strict: 'یک لیوان آب خنک بخور.', polite: 'یک لیوان آب خنک را جرعه‌جرعه بنوشید.'),
  'craving.move': ToneText(friend: 'پاشو چند قدم راه برو.', strict: 'بلند شو و راه برو.', polite: 'بلند شوید و چند قدم راه بروید.'),
  'craving.hands': ToneText(friend: 'دستت رو مشغول کن: خودکار، تسبیح، آدامس.', strict: 'دستت را مشغول کن.', polite: 'دستتان را مشغول کنید: خودکار، تسبیح، آدامس.'),
  'craving.place': ToneText(friend: 'از جایی که هستی برو یه جای دیگه.', strict: 'جایت را عوض کن.', polite: 'از جایی که هستید به جای دیگری بروید.'),
  'craving.why': ToneText(friend: 'یادت بیار چرا شروع کردی.', strict: 'یادت باشد چرا شروع کردی.', polite: 'به یاد بیاورید چرا شروع کردید.'),
  'craving.passed': ToneText(friend: 'گذشت. این یکی رو بردی.', strict: 'گذشت. خوب بود.', polite: 'گذشت. آفرین به شما.'),
  'craving.slip': ToneText(
      friend: 'یه بار لغزیدن چیزی رو صفر نمی‌کنه. روزهای پاکت: {clean} از {all}.',
      strict: 'ثبت شد. روزهای پاک: {clean} از {all}. ادامه بده.',
      polite: 'یک لغزش چیزی را صفر نمی‌کند. روزهای پاک شما: {clean} از {all}.'),

  // ---------- sharing ----------
  'share.partner': ToneText(
      friend: 'فقط روز، نوع جلسه و عضله‌ها. هر وقت خواستی خاموشش کن.',
      strict: 'فقط روز، نوع جلسه و عضله‌ها. هر وقت خواستی خاموش می‌شود.',
      polite: 'فقط روز، نوع جلسه و عضله‌ها. هر وقت خواستید خاموشش کنید.'),
  'share.seen': ToneText(
      friend: 'با روشن‌کردنش بقیه {what} تو رو می‌بینن. چیزی که دیده شده برنمی‌گرده.',
      strict: 'بقیه {what} تو را می‌بینند. چیزی که دیده شده برنمی‌گردد.',
      polite: 'با روشن‌کردن آن دیگران {what} شما را می‌بینند. چیزی که دیده شده برنمی‌گردد.'),
};
