import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  test('every text is there in all tones, with the same places', () {
    expect(coachTexts.length, greaterThan(90));
    coachTexts.forEach((id, t) {
      for (final tone in Tone.values) {
        final s = t.of(tone);
        expect(s.trim(), isNotEmpty, reason: '$id ${tone.name}');
        expect(s, s.trim(), reason: '$id ${tone.name}');
        expect(placesIn(s), placesIn(t.friend), reason: '$id ${tone.name}');
        expect(s.contains(RegExp('[يك]')), isFalse, reason: '$id: Arabic letters');
        expect(s.contains(RegExp('[0-9]')), isFalse, reason: '$id: Latin digits');
      }
    });
  });

  test('sentences to the person differ between "to" and "shoma"', () {
    for (final e in coachTexts.entries) {
      if (e.key.endsWith('.title') || e.key == 'day.until') continue;
      expect(e.value.friend == e.value.polite, isFalse, reason: e.key);
    }
  });

  test('polite never says "to", the others never "shoma"', () {
    final to = RegExp(r'(^|[\s«])(تو|خودت|برات|ازت|بهت|کن|بگو|بزن|بنویس|ببین|بخور|برو|بفرست|بگیر|بذار|بگذار|پاشو|بیار|نکن|بکش|باش|داری|هستی|کردی|زدی|گفتی|خواستی)(?=[\s.،؛؟!…:]|$)');
    for (final e in coachTexts.entries) {
      expect(to.hasMatch(e.value.polite), isFalse, reason: '${e.key}: ${e.value.polite}');
      for (final s in [e.value.friend, e.value.strict]) {
        expect(s.contains(RegExp(r'شما|تان(?=[\s.،؛؟]|$)|کنید|هستید|بفرمایید|لطفاً|مایلید')), isFalse, reason: '${e.key}: $s');
      }
    }
  });

  test('no text blames, insults or speaks of making up for something', () {
    final bad = RegExp('جبران|عقب افتاد|تنبل|بهانه|شکست خورد|خجالت|متاسفم برای|چرا نکردی|تقصیر|ضعیفی');
    for (final e in coachTexts.entries) {
      for (final tone in Tone.values) {
        expect(bad.hasMatch(e.value.of(tone)), isFalse, reason: e.key);
      }
    }
  });

  test('places are filled, numbers are Persian, mistakes are loud', () {
    expect(say('week.adherence', Tone.polite, {'done': 3, 'all': 4, 'next': 'سینه'}), 'شما ۳ جلسه از ۴ جلسه را انجام دادید. جلسه‌ی بعد: سینه.');
    expect(say('push.water', Tone.strict, {'done': 1.25, 'goal': 2.5}), 'یک لیوان آب. ۱٫۲۵ از ۲٫۵ لیتر.');
    expect(() => say('nope', Tone.friend), throwsArgumentError);
    expect(() => say('push.water', Tone.friend, {'done': 1}), throwsArgumentError);
    expect(() => say('chat.wait', Tone.friend, {'x': 1}), throwsArgumentError);
    for (final e in coachTexts.entries) {
      for (final tone in Tone.values) {
        expect(say(e.key, tone, {for (final p in placesIn(e.value.friend)) p: 2}).contains(RegExp('[{}]')), isFalse);
      }
    }
  });

  test('every kind of notification has a title and a text', () {
    const names = {Reminder.meals: 'meal', Reminder.recap: 'missed'};
    for (final r in Reminder.values) {
      final id = 'push.${names[r] ?? r.name}';
      expect(coachTexts, contains(id));
      expect(coachTexts, contains('$id.title'));
    }
  });

  test('older answers of the questionnaire', () {
    expect(Tone.of('دقیق و سخت‌گیر'), Tone.strict);
    expect(Tone.of('دوستانه و تشویقی'), Tone.friend);
    expect(Tone.of('با توضیح علمی'), Tone.friend);
    expect(Tone.of('polite'), Tone.polite);
    expect(Tone.of('مؤدب (شما)'), Tone.polite);
    expect(Tone.of('سخت‌گیر (تو، رک و مستقیم)'), Tone.strict);
    expect(Tone.of('رفیق حرفه‌ای (تو، کوتاه، با عدد، بدون سرزنش)'), Tone.friend);
    expect(Tone.of(null), Tone.friend);
  });
}
