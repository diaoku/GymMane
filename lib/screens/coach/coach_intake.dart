import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../services/fa_number.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'coach_page.dart';
import 'coach_screen.dart';

enum _Kind { text, long, number, one, many }

class _Q {
  const _Q(this.key, this.label, this.kind, {this.options = const [], this.hint = '', this.optional = false});

  /// Saved in the coach memory under this Persian label.
  final String key;
  final String label;
  final _Kind kind;
  final List<String> options;
  final String hint;
  final bool optional;
}

class _Step {
  const _Step(this.title, this.icon, this.questions, {this.note = ''});

  final String title;
  final IconData icon;
  final List<_Q> questions;
  final String note;
}

const _steps = [
  _Step('مشخصات', PhosphorIconsRegular.identificationCard, [
    _Q('جنسیت', 'جنسیت', _Kind.one, options: ['مرد', 'زن']),
    _Q('سن', 'سن', _Kind.number),
    _Q('قد (سانتی‌متر)', 'قد (سانتی‌متر)', _Kind.number),
    _Q('وزن (کیلو)', 'وزن فعلی (کیلو)', _Kind.number),
    _Q('دور کمر (سانتی‌متر)', 'دور کمر (سانتی‌متر)', _Kind.number, optional: true),
  ]),
  _Step('هدف‌ها', PhosphorIconsRegular.target, [
    _Q('هدف‌ها', 'هدف‌های شما', _Kind.many,
        options: ['حجم عضلانی', 'قدرت', 'کاهش چربی', 'اصلاح پوسچر و ناهنجاری', 'آمادگی و سلامت', 'استقامت و هوازی', 'ترک سیگار', 'آمادگی مسابقه']),
    _Q('هدف اصلی', 'مهم‌ترین هدف کدام است؟', _Kind.text, hint: 'مثلاً: کاهش چربی شکم بدون از دست دادن قدرت'),
    _Q('هدف عددی', 'هدف عددی و زمان', _Kind.text, hint: 'مثلاً: ۷۸ کیلو و چربی ۱۲٪ تا خرداد', optional: true),
    _Q('تغییر وزن هفتگی (کیلو)', 'تغییر وزن هفتگی دلخواه', _Kind.one,
        options: ['-1', '-0.75', '-0.5', '-0.25', '0', '+0.25', '+0.5']),
  ]),
  _Step('سابقه‌ی تمرین', PhosphorIconsRegular.barbell, [
    _Q('سابقه', 'چند وقت است تمرین می‌کنید؟', _Kind.one, options: ['تازه شروع کرده‌ام', 'کمتر از ۱ سال', '۱ تا ۳ سال', '۳ تا ۵ سال', 'بیشتر از ۵ سال']),
    _Q('رکوردها', 'رکوردها یا وزنه‌های فعلی', _Kind.long, hint: 'مثلاً: اسکات ۱۲۰×۵، پرس ۹۰×۶، ددلیفت ۱۵۰×۳، بارفیکس ۸ تا', optional: true),
    _Q('حرکات محبوب', 'حرکاتی که دوست دارید', _Kind.text, optional: true),
    _Q('حرکات نامحبوب', 'حرکاتی که دوست ندارید یا نمی‌توانید', _Kind.text, optional: true),
  ]),
  _Step('سلامت و آسیب', PhosphorIconsRegular.firstAid, [
    _Q('آسیب‌ها', 'آسیب یا درد فعلی یا قبلی', _Kind.long, hint: 'مثلاً: مینیسک زانوی چپ، درد کمر بعد از ددلیفت', optional: true),
    _Q('بیماری‌ها', 'بیماری‌ها', _Kind.text, hint: 'مثلاً: فشار خون، دیابت، آسم، تیروئید', optional: true),
    _Q('داروها', 'داروهای مصرفی', _Kind.text, optional: true),
    _Q('حساسیت‌ها', 'حساسیت غذایی یا دارویی', _Kind.text, optional: true),
    _Q('محدودیت پزشکی', 'منع یا محدودیتی که پزشک گفته', _Kind.text, optional: true),
  ], note: 'مربی هوش مصنوعی جایگزین پزشک نیست؛ این اطلاعات فقط برای برنامه‌ی ایمن‌تر است.'),
  _Step('برنامه‌ی زمانی', PhosphorIconsRegular.calendarDots, [
    _Q('روز در هفته', 'چند روز در هفته تمرین می‌کنید؟', _Kind.one, options: ['۳', '۴', '۵', '۶', '۷']),
    _Q('جلسه در روز', 'جلسه در روز', _Kind.one, options: ['یک جلسه', 'بعضی روزها دو جلسه', 'بیشتر روزها دو جلسه']),
    _Q('زمان تمرین', 'معمولاً چه ساعتی؟', _Kind.many, options: ['صبح زود', 'صبح', 'ظهر', 'عصر', 'شب']),
    _Q('مدت هر جلسه', 'مدت هر جلسه', _Kind.one, options: ['۴۵ دقیقه', '۶۰ دقیقه', '۷۵ دقیقه', '۹۰ دقیقه', '۱۲۰ دقیقه']),
    _Q('هم‌تمرینی', 'با چه کسی تمرین می‌کنید؟', _Kind.text, hint: 'مثلاً: بیشتر روزها با رضا', optional: true),
  ]),
  _Step('هوازی و تحرک', PhosphorIconsRegular.personSimpleRun, [
    _Q('هوازی', 'چه هوازی‌ای دوست دارید؟', _Kind.many, options: ['تردمیل', 'دوچرخه', 'الیپتیکال', 'روئینگ', 'دویدن بیرون', 'پیاده‌روی', 'HIIT و سیرکوئیت', 'شنا', 'طناب']),
    _Q('شغل', 'کار روزانه', _Kind.one, options: ['پشت میز', 'نیمه‌فعال', 'فعال و سرپا', 'کار بدنی سنگین']),
    _Q('قدم روزانه', 'تقریباً چند قدم در روز؟', _Kind.one, options: ['کمتر از ۴۰۰۰', '۴۰۰۰ تا ۸۰۰۰', '۸۰۰۰ تا ۱۲۰۰۰', 'بیشتر از ۱۲۰۰۰']),
  ]),
  _Step('تغذیه', PhosphorIconsRegular.forkKnife, [
    _Q('رژیم', 'نوع تغذیه', _Kind.one, options: ['معمولی', 'گیاه‌خوار', 'وگان', 'بدون گلوتن', 'کم‌کربو']),
    _Q('وعده در روز', 'چند وعده در روز؟', _Kind.one, options: ['۲', '۳', '۴', '۵', '۶']),
    _Q('غذاهای نامطلوب', 'غذاهایی که نمی‌خورید یا دوست ندارید', _Kind.text, optional: true),
    _Q('آشپزی', 'آشپزی', _Kind.one, options: ['خودم آشپزی می‌کنم', 'خانواده آشپزی می‌کند', 'بیشتر غذای بیرون', 'غذای ظرفی یا رستوران']),
    _Q('بودجه‌ی غذا', 'بودجه‌ی غذا', _Kind.one, options: ['محدود', 'متوسط', 'راحت']),
    _Q('مکمل‌ها', 'مکمل‌هایی که مصرف می‌کنید', _Kind.text, hint: 'مثلاً: وی، کراتین ۵ گرم، ویتامین D', optional: true),
  ]),
  _Step('سبک زندگی', PhosphorIconsRegular.moonStars, [
    _Q('خواب', 'معمولاً چند ساعت می‌خوابید؟', _Kind.one, options: ['کمتر از ۵', '۵ تا ۶', '۶ تا ۷', '۷ تا ۸', 'بیشتر از ۸']),
    _Q('استرس', 'سطح استرس معمول', _Kind.one, options: ['کم', 'متوسط', 'زیاد']),
    _Q('سیگار', 'سیگار یا قلیان', _Kind.one, options: ['نمی‌کشم', 'سیگار', 'قلیان', 'ویپ', 'ترک کرده‌ام']),
    _Q('مقدار سیگار', 'اگر می‌کشید، چقدر در روز؟', _Kind.text, optional: true),
    _Q('کافئین', 'قهوه یا چای پررنگ در روز', _Kind.one, options: ['هیچ', '۱ تا ۲', '۳ تا ۴', 'بیشتر از ۴']),
    _Q('الکل', 'نوشیدنی الکلی', _Kind.one, options: ['هیچ', 'گاهی', 'هفتگی', 'بیشتر'], optional: true),
  ]),
  _Step('مربی شما', PhosphorIconsRegular.chatTeardropText, [
    _Q('سبک مربی', 'مربی چطور با شما حرف بزند؟', _Kind.one, options: ['رفیق حرفه‌ای (تو، کوتاه، با عدد، بدون سرزنش)', 'سخت‌گیر (تو، رک و مستقیم)', 'مؤدب (شما)']),
    _Q('انگیزه', 'چه چیزی بیشتر انگیزه‌تان را بالا می‌برد؟', _Kind.text, optional: true),
    _Q('توضیح بیشتر', 'هر چیز دیگری که مربی باید بداند', _Kind.long, optional: true),
  ]),
];

/// Sensible limits for the numbers, by question.
const _limits = {
  'سن': (10, 95),
  'قد (سانتی‌متر)': (100, 250),
  'وزن (کیلو)': (25, 350),
  'دور کمر (سانتی‌متر)': (40, 250),
};

/// Not offered any more, but an older answer stays saved until another one is chosen.
const _retired = {'روزه‌داری متناوب'};

/// What was answered so far.
class _Draft {
  int step = 0;

  /// Chosen options: a text, or a list where several can be chosen.
  final Map<String, Object> picked = {};
  final Map<String, String> typed = {};
  List<Map<String, Object?>>? places;

  /// The ids of the coach's places when [places] was made.
  Set<Object?> known = {};
  bool share = false;

  Map<String, Object> get answers => {
        for (final e in picked.entries)
          if (e.value is! List || (e.value as List).isNotEmpty) e.key: e.value,
        for (final e in typed.entries)
          if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
      };
}

/// The first questionnaire while it is being filled in, so leaving the page does not lose it.
_Draft? _draft;

@visibleForTesting
void forgetIntakeDraft() {
  _draft = null;
  _editTyped.clear();
  _editPicked.clear();
}

/// Answers that were changed on the profile page but not saved when it was left.
final Map<String, String> _editTyped = {};
final Map<String, Object> _editPicked = {};

/// The answers the health record is made of.
Map<String, String> _healthOf(Map a) => {
      'history': [a['آسیب‌ها'], a['بیماری‌ها'], a['محدودیت پزشکی']]
          .whereType<String>()
          .where((x) => x.trim().isNotEmpty)
          .join(' · '),
      'medication': '${a['داروها'] ?? ''}',
      'allergies': '${a['حساسیت‌ها'] ?? ''}',
    };

/// What changes in the health record when these answers go from [from] to [to]. The record has a page of its
/// own: what was written there by hand stays.
Map<String, String> _healthNews(Map<String, String> from, Map<String, String> to) {
  final news = <String, String>{};
  for (final MapEntry(key: k, value: next) in to.entries) {
    final before = from[k] ?? '';
    if (before == next) continue;
    final old = '${coach.health[k] ?? ''}'.trim();
    if (old.isEmpty || old == before) {
      if (old != next) news[k] = next;
    } else if (next.isNotEmpty && !old.contains(next)) {
      news[k] = '$old · $next';
    }
  }
  return news;
}

/// The questionnaire every new person fills in once, before the coach starts. With [edit] it shows the saved
/// answers, open to change one at a time.
class CoachIntake extends StatefulWidget {
  const CoachIntake({super.key, this.edit = false});

  final bool edit;

  @override
  State<CoachIntake> createState() => _CoachIntakeState();
}

class _CoachIntakeState extends State<CoachIntake> {
  late final _Draft _d = widget.edit ? _Draft() : _draft ??= _firstDraft();
  final Map<String, TextEditingController> _c = {};
  String? _error;

  // Edit mode: the saved answers as text, whether they are here, the open part, and a note after saving.
  Map<String, String> _saved = {};
  bool _ready = false;
  int? _open;
  bool _done = false;

  static _Draft _firstDraft() {
    final d = _Draft();
    // Only real data: a new person's profile still holds the app's placeholder values.
    final p = fit.profile;
    if (fit.onboarded) {
      d.picked['جنسیت'] = p.sex == 'female' ? 'زن' : 'مرد';
      d.typed['سن'] = '${p.age}';
      d.typed['قد (سانتی‌متر)'] = p.heightCm.round().toString();
    }
    final w = fit.latestBodyweightKg ?? (fit.onboarded ? p.weightKg : null);
    if (w != null) d.typed['وزن (کیلو)'] = w.toStringAsFixed(1);
    return d;
  }

  @override
  void initState() {
    super.initState();
    if (widget.edit) _loadSaved();
  }

  @override
  void dispose() {
    if (widget.edit && _ready) {
      String text(Object? v) => (v is List ? v.join('، ') : '${v ?? ''}').trim();
      bool changed(MapEntry<String, Object> e) => text(e.value) != text(_saved[e.key]);
      _editTyped.addEntries(_d.typed.entries.where(changed));
      _editPicked.addEntries(_d.picked.entries.where(changed));
    }
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(String key) =>
      _c[key] ??= TextEditingController(text: _d.typed[key])..addListener(() => _d.typed[key] = _c[key]!.text);

  bool get _placesStep => _d.step == _steps.length;

  /// Null when the answers of [questions] are fine.
  String? _problem(List<_Q> questions, {required bool complete}) {
    final a = _d.answers;
    for (final q in questions) {
      final v = a[q.key];
      if (v == null) {
        if (complete && !q.optional) return 'لطفاً سؤال‌های ضروری این مرحله را جواب دهید.';
        continue;
      }
      final limit = _limits[q.key];
      if (limit == null || (widget.edit && v == _saved[q.key])) continue;
      final n = parseFaNum('$v');
      if (n == null || n < limit.$1 || n > limit.$2) return 'عدد «${q.label}» درست نیست.';
    }
    return null;
  }

  // ---------- first questionnaire ----------

  Future<void> _next() async {
    final problem = _placesStep
        ? _d.places!.any((p) => '${p['name']}'.trim().isEmpty)
            ? 'نام همه‌ی جاها را بنویسید.'
            : null
        : _problem(_steps[_d.step].questions, complete: true);
    setState(() => _error = problem);
    if (problem != null) return;
    if (_placesStep) return _finish();
    final next = _d.step + 1;
    if (next == _steps.length) await _startPlaces();
    if (mounted) setState(() => _d.step = next);
  }

  /// The places the app or the coach already knows, with their ids, else one gym.
  Future<void> _startPlaces() async {
    if (_d.places != null) return;
    if (coach.gyms.isEmpty && fit.places.isNotEmpty) {
      try {
        await coach.mergePlaces();
      } catch (_) {
        // Without them the person starts with one gym; the next load merges the lists.
      }
    }
    _readPlaces();
    if (_d.places!.isEmpty) _d.places!.add(_newPlace('باشگاه', 'gym'));
  }

  void _readPlaces() {
    List<String> texts(Object? v) => [for (final x in (v as List?) ?? const []) '$x'];
    _d.known = {for (final g in coach.gyms) g['id']};
    _d.places = [
      for (final g in coach.gyms)
        {
          ...g,
          'kind': const {'gym', 'home', 'travel'}.contains(g['kind']) ? g['kind'] : 'gym',
          'missing': texts(g['missing']),
          'extra': texts(g['extra']),
        },
    ];
  }

  static Map<String, Object?> _newPlace(String name, String kind) =>
      {'name': name, 'kind': kind, 'missing': <String>[], 'extra': <String>[], 'notes': ''};

  bool _finishing = false;

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    try {
      await _send();
    } finally {
      _finishing = false;
    }
  }

  Future<void> _send() async {
    final a = _d.answers;
    // The server replaces each part of the health record it gets, so the empty answers stay out.
    final health = _healthOf(a);
    if (health.values.any((x) => x.isNotEmpty) && !await loadHealthRecord()) return;
    // The questionnaire matches places by name only, so a renamed one would be saved twice under one id.
    final known = coach.gyms.isNotEmpty;
    if (known) {
      if (!await coach.saveGyms(_d.places!, known: _d.known)) return;
      _readPlaces();
    }
    await coach.finishIntake({
      'answers': a,
      if (!known) 'gyms': _d.places,
      'sharePartner': _d.share,
      'health': _healthNews(const {}, health),
    });
    if (coach.onboarded) _draft = null;
  }

  // ---------- edit mode ----------

  Future<void> _loadSaved() async {
    await coach.loadMemory();
    if (!mounted) return;
    // A loaded memory always has its parts, so an empty one means that there was no answer.
    if (coach.memory.isEmpty) return setState(() {});
    final profile = (coach.memory['profile'] as Map?) ?? const {};
    _saved = {
      for (final e in profile.entries)
        '${e.key}': e.value is List ? (e.value as List).join('، ') : '${e.value ?? ''}',
    };
    final questions = {for (final s in _steps) for (final q in s.questions) q.key: q};
    for (final MapEntry(:key, :value) in _saved.entries) {
      switch (questions[key]?.kind) {
        case _Kind.one:
          _d.picked[key] = value;
        case _Kind.many:
          _d.picked[key] = [for (final x in value.split('،')) if (x.trim().isNotEmpty) x.trim()];
        default:
          _d.typed[key] = value;
      }
    }
    _d.typed.addAll(_editTyped);
    _d.picked.addAll(_editPicked);
    _editTyped.clear();
    _editPicked.clear();
    setState(() => _ready = true);
  }

  Future<void> _saveEdit() async {
    final problem = _problem([for (final s in _steps) ...s.questions], complete: false);
    setState(() {
      _error = problem;
      _done = false;
    });
    if (problem != null) return;
    final now = {for (final e in _d.answers.entries) e.key: e.value is List ? (e.value as List).join('، ') : '${e.value}'};
    // Only what was changed is sent; an empty text removes the answer.
    final changed = {
      for (final key in {..._saved.keys, ...now.keys})
        if ((now[key] ?? '') != (_saved[key] ?? '').trim()) key: now[key] ?? '',
    };
    if (changed.isNotEmpty) {
      if (!await coach.editMemory({'profile': changed})) return;
      _healthBefore ??= _healthOf(_saved);
      _saved = {..._saved, ...changed}..removeWhere((_, v) => v.isEmpty);
      _toApp(changed);
    }
    if (_healthBefore case final before?) {
      if (!await _toHealth(before, _healthOf(now))) return;
      _healthBefore = null;
    }
    if (mounted) setState(() => _done = true);
  }

  /// The app's own profile holds these too.
  void _toApp(Map<String, String> changed) {
    final age = parseFaNum(changed['سن'] ?? ''), height = parseFaNum(changed['قد (سانتی‌متر)'] ?? '');
    final weight = parseFaNum(changed['وزن (کیلو)'] ?? '');
    final sex = switch (changed['جنسیت']) { 'زن' => 'female', 'مرد' => 'male', _ => null };
    if (sex != null || age != null || height != null) {
      fit.updateProfile(
        sex: sex,
        ageDelta: age == null ? null : age.round() - fit.profile.age,
        heightDelta: height == null ? null : height - fit.profile.heightCm,
      );
    }
    if (weight != null) fit.setBodyweightOn(todayDate(), weight.toDouble());
  }

  /// The health answers the health record knows, while newer ones still have to go there.
  Map<String, String>? _healthBefore;

  /// Injuries, medication and allergies are also in the health record. Returns whether it has them now.
  Future<bool> _toHealth(Map<String, String> from, Map<String, String> to) async {
    if (from.keys.every((k) => from[k] == to[k])) return true;
    if (!await loadHealthRecord()) return false;
    final news = _healthNews(from, to);
    return news.isEmpty || await coach.saveHealth(news);
  }

  /// Answers of older versions, under names the questionnaire no longer has.
  List<String> get _others {
    final known = {for (final s in _steps) for (final q in s.questions) q.key};
    return [for (final key in _saved.keys) if (!known.contains(key)) key];
  }

  Widget _editView(GymColors gc) {
    if (!_ready) {
      return CoachWaiting(busy: coach.busy.contains('memory'), onRetry: _loadSaved);
    }
    final others = _others;
    Widget part(int i, IconData icon, String title, List<Widget> Function() body) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SoftCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Pressable(
                onTap: () => setState(() => _open = _open == i ? null : i),
                child: Row(children: [
                  Icon(icon, color: gc.ember),
                  const SizedBox(width: 10),
                  Expanded(child: Text(title, style: AppTheme.f(15.5, weight: FontWeight.w800, color: gc.text))),
                  Icon(_open == i ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown,
                      size: 16, color: gc.textSecondary),
                ]),
              ),
              if (_open == i) ...body(),
            ]),
          ),
        );
    List<Widget> fields(List<_Q> questions) =>
        [for (final q in questions) Padding(padding: const EdgeInsets.only(top: 14), child: _question(gc, q))];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      CoachLinks([
        ('حافظه‌ی مربی', () => openCoachPage('memory')),
        ('جاهای تمرین', () => openCoachPage('gyms')),
      ]),
      for (final (i, s) in _steps.indexed) part(i, s.icon, s.title, () => fields(s.questions)),
      if (others.isNotEmpty)
        part(_steps.length, PhosphorIconsRegular.notebook, 'جواب‌های دیگر',
            () => fields([for (final key in others) _Q(key, key, _Kind.long, optional: true)])),
      if (_error != null) CoachBanner(text: _error!, danger: true),
      if (_done) CoachBanner(text: 'ذخیره شد. برنامه‌ی بعدی با همین جواب‌ها ساخته می‌شود.', onClose: () => setState(() => _done = false)),
      const SizedBox(height: 10),
      CoachButton(label: 'ذخیره', busyKey: 'memory', onTap: _saveEdit),
    ]);
  }

  static String _optionLabel(_Q q, String o) {
    if (q.key != 'تغییر وزن هفتگی (کیلو)') return o;
    final v = double.tryParse(o);
    if (v == null) return o;
    if (v == 0) return 'حفظ وزن';
    final kg = faNum(v.abs());
    return v < 0 ? 'کاهش $kg کیلو در هفته' : 'افزایش $kg کیلو در هفته';
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (widget.edit) return _editView(gc);
    if (coach.busy.contains('intake')) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: gc.ember),
            const SizedBox(height: 18),
            Text('در حال ذخیره…', style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text)),
          ]),
        ),
      );
    }
    if (coach.onboarded) return _after(gc);
    final total = _steps.length + 1;
    final title = _placesStep ? 'جاهای تمرین' : _steps[_d.step].title;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      Text('بیا آشنا شویم 👋', style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text)),
      Text('مربی قبل از هر برنامه‌ای شما را می‌شناسد. جواب‌ها را بعداً هر وقت خواستید می‌توانید عوض کنید.',
          style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.7)),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: (_d.step + 1) / total, minHeight: 6, color: gc.ember, backgroundColor: gc.bgRaised2),
      ),
      const SizedBox(height: 6),
      Text('مرحله‌ی ${faNum(_d.step + 1)} از ${faNum(total)} · $title', style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textSecondary)),
      const SizedBox(height: 12),
      if (_error != null) CoachBanner(text: _error!, danger: true),
      SoftCard(
        padding: const EdgeInsets.all(16),
        child: _placesStep ? _placesView(gc) : _stepView(gc, _steps[_d.step]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        if (_d.step > 0) ...[
          Expanded(
            child: PrimaryButton(
                label: 'قبلی',
                bg: gc.bgRaised2,
                fg: gc.text,
                onTap: () => setState(() {
                      _error = null;
                      _d.step--;
                    })),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          flex: 2,
          child: PrimaryButton(
            label: _placesStep ? 'تمام؛ اولین برنامه را بساز' : 'بعدی',
            onTap: _next,
          ),
        ),
      ]),
    ]);
  }

  /// The answers are saved: how far the first plan is, and where it can be seen.
  Widget _after(GymColors gc) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        Text('مربی حالا تو را می‌شناسد', style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text)),
        const SizedBox(height: 12),
        if (FirstPlanCard.shown)
          FirstPlanCard()
        else ...[
          Text('برنامه‌ات آماده است.', style: AppTheme.f(14, weight: FontWeight.w600, color: gc.textSecondary)),
          const SizedBox(height: 12),
          PrimaryButton(label: 'دیدن برنامه‌ی هفته', onTap: () => openCoachPage('week')),
          const SizedBox(height: 10),
          PrimaryButton(label: 'دیدن منوی غذا', bg: gc.bgRaised2, fg: gc.text, onTap: () => openCoachPage('menu')),
        ],
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: LinkButton('تغییر جواب‌ها', onTap: () => openCoachPage('profile')),
        ),
      ]);

  Widget _stepView(GymColors gc, _Step s) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(s.icon, color: gc.ember),
          const SizedBox(width: 8),
          Text(s.title, style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
        ]),
        if (s.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(s.note, style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary, height: 1.6)),
          ),
        for (final q in s.questions) Padding(padding: const EdgeInsets.only(top: 14), child: _question(gc, q)),
      ]);

  Widget _question(GymColors gc, _Q q) {
    final label = Text('${q.label}${q.optional ? ' (اختیاری)' : ''}', style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text));
    switch (q.kind) {
      case _Kind.one:
      case _Kind.many:
        final many = q.kind == _Kind.many;
        final picked = many ? ((_d.picked[q.key] as List<String>?) ?? const <String>[]) : [if (_d.picked[q.key] != null) '${_d.picked[q.key]}'];
        // An answer from an older version of the question stays visible.
        final options = [for (final o in picked) if (!q.options.contains(o) && !_retired.contains(o)) o, ...q.options];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          label,
          if (q.hint.isNotEmpty) Text(q.hint, style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textTertiary)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in options)
              ChoiceChip(
                label: Text(_optionLabel(q, o)),
                selected: picked.contains(o),
                onSelected: (on) => setState(() {
                  if (many) {
                    final list = List<String>.of(picked);
                    on ? list.add(o) : list.remove(o);
                    _d.picked[q.key] = list;
                  } else {
                    _d.picked[q.key] = o;
                  }
                }),
              ),
          ]),
        ]);
      default:
        return TextField(
          controller: _controller(q.key),
          keyboardType: q.kind == _Kind.number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.multiline,
          minLines: q.kind == _Kind.long ? 2 : 1,
          maxLines: q.kind == _Kind.long ? 5 : 1,
          decoration: InputDecoration(
            labelText: '${q.label}${q.optional ? ' (اختیاری)' : ''}',
            hintText: q.hint.isEmpty ? null : q.hint,
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
    }
  }

  Widget _placesView(GymColors gc) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(PhosphorIconsRegular.buildings, color: gc.ember),
          const SizedBox(width: 8),
          Text('جاهای تمرین', style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
        ]),
        Text('باشگاه کامل فرض می‌شود جز آنچه ندارد؛ خانه و سفر فقط وسایلی را دارند که می‌نویسید.',
            style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
        for (final p in _d.places!)
          Padding(
            key: ObjectKey(p),
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: TextFormField(
                    initialValue: '${p['name']}',
                    decoration: const InputDecoration(labelText: 'نام', isDense: true),
                    onChanged: (v) => p['name'] = v.trim(),
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: '${p['kind']}',
                  items: const [
                    DropdownMenuItem(value: 'gym', child: Text('باشگاه')),
                    DropdownMenuItem(value: 'home', child: Text('خانه')),
                    DropdownMenuItem(value: 'travel', child: Text('سفر')),
                  ],
                  onChanged: (v) => setState(() => p['kind'] = v ?? 'gym'),
                ),
                IconButton(
                  icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                  onPressed: _d.places!.length > 1 ? () => setState(() => _d.places!.remove(p)) : null,
                ),
              ]),
              TextFormField(
                key: ValueKey(p['kind'] == 'gym'),
                initialValue: ((p[p['kind'] == 'gym' ? 'missing' : 'extra'] as List?) ?? const []).join('، '),
                decoration: InputDecoration(
                  labelText: p['kind'] == 'gym' ? 'چه چیزهایی ندارد؟ (با ، جدا کنید)' : 'چه وسایلی هست؟ (با ، جدا کنید)',
                  hintText: p['kind'] == 'gym' ? 'مثلاً: هاک، اسمیت' : 'مثلاً: دمبل تا ۲۰ کیلو، کش، بارفیکس',
                  isDense: true,
                ),
                onChanged: (v) => p[p['kind'] == 'gym' ? 'missing' : 'extra'] =
                    [for (final x in v.split(RegExp(r'[,،]'))) if (x.trim().isNotEmpty) x.trim()],
              ),
            ]),
          ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final k in const [('gym', '+ باشگاه دیگر'), ('home', '+ خانه'), ('travel', '+ سفر')])
            Pill(
              label: k.$2,
              bg: gc.bgRaised2,
              fg: gc.text,
              fontSize: 12,
              onTap: () => setState(() => _d.places!.add(_newPlace(
                  k.$1 == 'home' ? 'خانه' : k.$1 == 'travel' ? 'سفر' : 'باشگاه ${faNum(_d.places!.length + 1)}', k.$1))),
            ),
        ]),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _d.share,
          onChanged: (v) => setState(() => _d.share = v),
          title: Text('در جدول دوستانه و هماهنگی با هم‌تمرینی‌ها باشم', style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
          subtitle: Text('خاموش است تا خودتان روشن کنید. در جدول فقط پایبندی، تعداد جلسه و رکوردها دیده می‌شود.',
              style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary)),
        ),
      ]);
}
