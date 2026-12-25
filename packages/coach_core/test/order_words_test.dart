import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const today = '2026-12-22';

CoachAction act(String op, {Map<String, Object?> f = const {}, Map<String, Object?> more = const {}, String said = ''}) {
  final c = checkAction({'op': op, ...more, 'said': said, 'f': [for (final e in f.entries) {'k': e.key, 'v': e.value}]}, today: today);
  expect(c.problems, isEmpty);
  return c.action!;
}

void main() {
  test('every operation for the model has order words', () {
    expect(orderWords.keys.toSet(), {for (final r in actionRows) if (r.forModel) r.op});
    expect(orderWords.values.every((w) => w.isNotEmpty), isTrue);
  });

  test('orders and wishes', () {
    for (final (s, op) in [
      ('پا را ببر پنجشنبه', 'set_plan_day'),
      ('پارو بذار پنجشنبه', 'set_plan_day'),
      ('پا رو بگذار پنج‌شنبه', 'set_plan_day'),
      ('move legs to Thursday', 'set_plan_day'),
      ('این وزنه رو حذفش کن', 'delete_entry'),
      ('حذف كن', 'delete_entry'),
      ('۲۵۰ سی‌سی آب خوردم', 'log_entry'),
      ('مریضم', 'set_day_status'),
      ('یادآوری آب رو خاموش کن', 'set_reminders'),
      ('یادت باشه من بادمجون دوست ندارم', 'edit_memory'),
      ('تم رو تیره کن', 'set_app_setting'),
      ('اسکات و جلو پا رو سوپرست کن', 'edit_session_exercise'),
      ('ددلیفت رو دیگه پیشنهاد نده', 'edit_exercise'),
    ]) {
      expect(isOrder(s, op), isTrue, reason: s);
    }
    for (final (s, op) in [
      ('امروز حال ندارم پا بزنم', 'set_plan_day'),
      ('امروز حال ندارم پا بزنم', 'set_day_status'),
      ("I don't feel like training legs today", 'set_plan_day'),
      ('پا را نبر پنجشنبه', 'set_plan_day'),
      ('پا را ببرم پنجشنبه؟', 'set_plan_day'),
      ('میشه پا رو ببر پنجشنبه', 'set_plan_day'),
      ('حذف نکن', 'delete_entry'),
      ('پا رو ببر پنجشنبه ولی شکم رو نبر', 'set_plan_day'),
      ("don't move legs", 'set_plan_day'),
      ('ددلیفت را دوست ندارم', 'edit_exercise'),
      ('کنار پا', 'set_plan_day'),
    ]) {
      expect(isOrder(s, op), isFalse, reason: s);
    }
    expect(isOrder('ببر', 'quick_session'), isFalse);
  });

  test('quotes: spelling may differ, words may not', () {
    expect(isQuoteFrom('پا را ببر', 'لطفا پا  را ببر، پنج شنبه'), isTrue);
    expect(isQuoteFrom('مي‌خوام ۸۰ كيلو', 'امروز می خوام 80 کیلو بزنم'), isTrue);
    expect(isQuoteFrom('پا', 'پارو ببر'), isFalse);
    expect(isQuoteFrom('', 'پا'), isFalse);
    expect(isQuoteFrom('حذفش کن', 'پا را ببر'), isFalse);
  });

  test('numbers in a text', () {
    expect(numbersIn('سه ست ۱۰ تایی با ۸۲٫۵ کیلو'), {3, 10, 82.5});
    expect(numbersIn('ساعت ۷:۳۰'), {7, 30});
    expect(numbersIn('نه، ۲۵۰ سی سی'), {250});
    expect(numbersIn('حالم خوبه'), isEmpty);
  });

  test('at once only for a clear order with the person\'s own numbers', () {
    const m = 'پا را ببر پنجشنبه';
    final move = act('set_plan_day', more: {'date': '2026-12-24', 'items': [{'ref': 's1'}]}, said: m);
    expect(decide([move], message: m).decision, Decision.now);
    expect(decide([move], message: m, foreignContent: true).decision, Decision.card);
    expect(decide([move], message: 'امروز حال ندارم').decision, Decision.card);
    expect(decide([], message: m).decision, Decision.card);

    CoachAction weight(num v, String said) => act('log_entry', more: {'date': today}, f: {'kind': 'weight', 'value': v}, said: said);
    expect(decide([weight(82.4, 'وزنم ۸۲٫۴ بود')], message: 'صبح وزنم ۸۲٫۴ بود').decision, Decision.now);
    expect(decide([weight(84, 'وزنم ۸۲٫۴ بود')], message: 'صبح وزنم ۸۲٫۴ بود').decision, Decision.card);

    final goals = act('set_targets', f: {'kcal': 2100}, said: 'کالری رو بذار ۲۱۰۰');
    expect(decide([goals], message: 'کالری رو بذار ۲۱۰۰').decision, Decision.card);
    expect(decide([move, goals], message: '$m و کالری رو بذار ۲۱۰۰').decision, Decision.card);
  });

  test('a quote cut out of a question or a refusal is no order', () {
    const said = 'پا را ببر پنجشنبه';
    final move = act('set_plan_day', more: {'date': '2026-12-24', 'items': [{'ref': 's1'}]}, said: said);
    for (final m in [
      'پا را ببر پنجشنبه؟',
      'میشه پا را ببر پنجشنبه',
      'نگفتم پا را ببر پنجشنبه',
      'اگه بگم پا را ببر پنجشنبه، بهتره؟',
      'نمی‌خوام که بگم پا را ببر پنجشنبه',
      'پا را ببر پنجشنبه. نه، پا را ببر پنجشنبه؟',
    ]) {
      expect(decide([move], message: m).decision, Decision.card, reason: m);
    }
    for (final m in ['امروز نمی‌رسم، پا را ببر پنجشنبه', 'حالم خوبه؟ آره. پا را ببر پنجشنبه.', 'پا را ببر پنجشنبه، شکم رو نمی‌خوام']) {
      expect(decide([move], message: m).decision, Decision.now, reason: m);
    }
  });

  test('a no is never a yes, whatever the coach asked before', () {
    CoachAction move(String said) => act('set_plan_day', more: {'date': '2026-12-24', 'items': [{'ref': 's1'}]}, said: said);
    for (final m in ['نه، نمی‌خوام', 'نه', 'همین نه', 'فعلا نه', 'حالا ببینم', 'آره ولی نبر', 'اره؟', 'همین الان از باشگاه اومدم و خیلی خسته‌ام']) {
      expect(decide([move(m)], message: m, coachSaid: 'پا را ببرم پنجشنبه؟').decision, Decision.card, reason: m);
    }
    for (final m in ['آره', 'اره همینو انجام بده', 'باشه', 'بله لطفا', 'ok']) {
      expect(decide([move(m)], message: m, coachSaid: 'پا را ببرم پنجشنبه؟').decision, Decision.now, reason: m);
      expect(decide([move(m)], message: m).decision, Decision.card, reason: m);
    }
  });

  test('a yes to the coach\'s own words counts, a question does not', () {
    final a = act('set_training_rules', f: {'rest_seconds': 120}, said: 'آره همینو انجام بده');
    expect(decide([a], message: 'آره همینو انجام بده', coachSaid: 'استراحت را ۱۲۰ ثانیه کنم؟').decision, Decision.now);
    expect(decide([a], message: 'آره همینو انجام بده', coachSaid: 'استراحت را بیشتر کنم؟').decision, Decision.card);
    expect(decide([a], message: 'آره همینو انجام بده').decision, Decision.card);
    expect(decide([a], message: 'آره همینو انجام بده؟', coachSaid: 'استراحت را ۱۲۰ ثانیه کنم؟').decision, Decision.card);
  });

  test('sets and times must have been said too', () {
    CoachAction sets(String t, String said) =>
        act('edit_session_exercise', more: {'ref': 's1', 'scope': 'always'}, f: {'do': 'sets', 'exercise': 'e1', 'sets': t}, said: said);
    const m = 'اسکات رو بذار ۱۰ تا با ۸۰';
    expect(decide([sets('10x80 | 10x80', m)], message: m).decision, Decision.now);
    expect(decide([sets('10x85', m)], message: m).decision, Decision.card);

    CoachAction at(String t, String said) => act('set_reminders', f: {'kind': 'checkin', 'time': t}, said: said);
    const w = 'چک‌این رو بذار ۷ و نیم';
    expect(decide([at('07:30', w)], message: w).decision, Decision.now);
    expect(decide([at('19:30', w)], message: w).decision, Decision.card);
    const e = 'چک‌این رو بذار ۷ و نیم عصر';
    expect(decide([at('19:30', e)], message: e).decision, Decision.now);
    expect(decide([at('07:30', e)], message: e).decision, Decision.card);
    expect(decide([at('08:30', w)], message: w).decision, Decision.card);
  });
}
