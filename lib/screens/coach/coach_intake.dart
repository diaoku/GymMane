import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../models/profile.dart' show kDefaultName;
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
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
    _Q('رژیم', 'نوع تغذیه', _Kind.one, options: ['معمولی', 'گیاه‌خوار', 'وگان', 'بدون گلوتن', 'کم‌کربو', 'روزه‌داری متناوب']),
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
    _Q('سبک مربی', 'دوست دارید مربی چطور باشد؟', _Kind.one, options: ['دقیق و سخت‌گیر', 'دوستانه و تشویقی', 'کوتاه و فقط عدد', 'با توضیح علمی']),
    _Q('انگیزه', 'چه چیزی بیشتر انگیزه‌تان را بالا می‌برد؟', _Kind.text, optional: true),
    _Q('توضیح بیشتر', 'هر چیز دیگری که مربی باید بداند', _Kind.long, optional: true),
  ]),
];

/// The questionnaire every new person fills in once, before the coach starts.
class CoachIntake extends StatefulWidget {
  const CoachIntake({super.key});

  @override
  State<CoachIntake> createState() => _CoachIntakeState();
}

class _CoachIntakeState extends State<CoachIntake> {
  int _step = 0;
  final Map<String, Object> _a = {};
  final Map<String, TextEditingController> _c = {};
  final List<Map<String, Object?>> _places = [];
  bool _share = true;
  String? _error;
  bool _building = false;

  @override
  void initState() {
    super.initState();
    // Only real data: a new person's profile still holds the app's placeholder values.
    final p = fit.profile;
    if (fit.onboarded) {
      _a['جنسیت'] = p.sex == 'female' ? 'زن' : 'مرد';
      _controller('سن').text = '${p.age}';
      _controller('قد (سانتی‌متر)').text = p.heightCm.round().toString();
    }
    final w = fit.latestBodyweightKg ?? (fit.onboarded ? p.weightKg : null);
    if (w != null) _controller('وزن (کیلو)').text = w.toStringAsFixed(1);
    _places.add({'name': 'باشگاه', 'kind': 'gym', 'missing': <String>[], 'extra': <String>[], 'notes': ''});
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controller(String key) => _c[key] ??= TextEditingController();

  bool get _placesStep => _step == _steps.length;

  bool _valid() {
    if (_placesStep) return _places.isNotEmpty;
    for (final q in _steps[_step].questions) {
      if (q.optional) continue;
      final v = q.kind == _Kind.one || q.kind == _Kind.many ? _a[q.key] : _controller(q.key).text.trim();
      if (v == null || (v is String && v.isEmpty) || (v is List && v.isEmpty)) return false;
    }
    return true;
  }

  Map<String, Object> _answers() {
    final out = <String, Object>{..._a};
    for (final e in _c.entries) {
      final t = e.value.text.trim();
      if (t.isNotEmpty) out[e.key] = t;
    }
    return out;
  }

  Future<void> _finish() async {
    final a = _answers();
    await coach.saveIntake({
      'answers': a,
      'gyms': _places,
      'sharePartner': _share,
      'health': {
        'history': [a['آسیب‌ها'], a['بیماری‌ها'], a['محدودیت پزشکی']].whereType<String>().join(' · '),
        'medication': a['داروها'] ?? '',
        'allergies': a['حساسیت‌ها'] ?? '',
      },
    });
    if (coach.error != null) return setState(() => _error = coach.error);
    _copyToProfile(a);
    await coach.load();
    if (!mounted) return;
    if (!coach.hasKey) {
      coach.error = 'پرسشنامه ذخیره شد ✅ برای ساختن برنامه، کلید هوش مصنوعی را در «بیشتر ← تنظیمات مربی» وارد کنید.';
      openCoachTab(5);
      coach.clearErrorLater();
      return;
    }
    setState(() => _building = true);
    await coach.newWeek(note: 'اولین برنامه بعد از پرسشنامه');
    await coach.newMeals(note: 'اولین منو بعد از پرسشنامه');
    if (mounted) setState(() => _building = false);
    openCoachTab(1);
  }

  /// Sex, age, height and weight also go to the app's own profile, so every screen agrees.
  void _copyToProfile(Map<String, Object> a) {
    double? num(Object? v) => double.tryParse(_latin('${v ?? ''}'));
    final age = num(a['سن']), height = num(a['قد (سانتی‌متر)']), weight = num(a['وزن (کیلو)']);
    fit.updateProfile(
      name: fit.profile.name == kDefaultName && coach.person.isNotEmpty ? coach.person : null,
      sex: a['جنسیت'] == 'زن' ? 'female' : a['جنسیت'] == 'مرد' ? 'male' : null,
      ageDelta: age == null ? null : age.round() - fit.profile.age,
      heightDelta: height == null ? null : height - fit.profile.heightCm,
    );
    if (weight != null && weight > 25 && weight < 350) fit.addBodyweight(weight);
  }

  static String _latin(String s) {
    const fa = '۰۱۲۳۴۵۶۷۸۹', ar = '٠١٢٣٤٥٦٧٨٩';
    return s.split('').map((c) {
      final i = fa.indexOf(c), j = ar.indexOf(c);
      return i >= 0 ? '$i' : j >= 0 ? '$j' : c == '٫' ? '.' : c;
    }).join();
  }

  static String _optionLabel(_Q q, String o) {
    if (q.key != 'تغییر وزن هفتگی (کیلو)') return o;
    final v = double.parse(o);
    if (v == 0) return 'حفظ وزن';
    final kg = faNum(v.abs());
    return v < 0 ? 'کاهش $kg کیلو در هفته' : 'افزایش $kg کیلو در هفته';
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (_building || coach.busy.contains('intake')) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: gc.ember),
            const SizedBox(height: 18),
            Text(_building ? 'مربی در حال ساختن اولین برنامه‌ی تمرین و منوی غذایی شماست…' : 'در حال ذخیره…',
                textAlign: TextAlign.center, style: AppTheme.f(15, weight: FontWeight.w700, color: gc.text, height: 1.7)),
          ]),
        ),
      );
    }
    final total = _steps.length + 1;
    final title = _placesStep ? 'جاهای تمرین' : _steps[_step].title;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
      Text('بیا آشنا شویم 👋', style: AppTheme.f(20, weight: FontWeight.w800, color: gc.text)),
      Text('مربی هوش مصنوعی قبل از هر برنامه‌ای شما را کامل می‌شناسد. هر چیزی را هر وقت خواستید از «بیشتر ← پرسشنامه» عوض کنید.',
          style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.7)),
      const SizedBox(height: 12),
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: LinearProgressIndicator(value: (_step + 1) / total, minHeight: 6, color: gc.ember, backgroundColor: gc.bgRaised2),
      ),
      const SizedBox(height: 6),
      Text('مرحله‌ی ${faNum(_step + 1)} از ${faNum(total)} · $title', style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textSecondary)),
      const SizedBox(height: 12),
      if (_error != null) CoachBanner(text: _error!, danger: true),
      SoftCard(
        padding: const EdgeInsets.all(16),
        child: _placesStep ? _placesView(gc) : _stepView(gc, _steps[_step]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        if (_step > 0)
          Expanded(
            child: PrimaryButton(label: 'قبلی', bg: gc.bgRaised2, fg: gc.text, onTap: () => setState(() => _step--)),
          ),
        if (_step > 0) const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: PrimaryButton(
            label: _placesStep ? 'تمام؛ اولین برنامه را بساز' : 'بعدی',
            onTap: () {
              if (!_valid()) return setState(() => _error = 'لطفاً سؤال‌های ضروری این مرحله را جواب دهید.');
              setState(() => _error = null);
              if (_placesStep) {
                _finish();
              } else {
                setState(() => _step++);
              }
            },
          ),
        ),
      ]),
    ]);
  }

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
        final picked = many ? ((_a[q.key] as List<String>?) ?? const <String>[]) : [if (_a[q.key] != null) '${_a[q.key]}'];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          label,
          if (q.hint.isNotEmpty) Text(q.hint, style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textTertiary)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in q.options)
              ChoiceChip(
                label: Text(_optionLabel(q, o)),
                selected: picked.contains(o),
                onSelected: (on) => setState(() {
                  if (many) {
                    final list = List<String>.of(picked);
                    on ? list.add(o) : list.remove(o);
                    _a[q.key] = list;
                  } else {
                    _a[q.key] = o;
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
        for (final p in _places)
          Padding(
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
                  onPressed: _places.length > 1 ? () => setState(() => _places.remove(p)) : null,
                ),
              ]),
              TextFormField(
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
              onTap: () => setState(() => _places.add({
                    'name': k.$1 == 'home' ? 'خانه' : k.$1 == 'travel' ? 'سفر' : 'باشگاه ${faNum(_places.length + 1)}',
                    'kind': k.$1,
                    'missing': <String>[],
                    'extra': <String>[],
                    'notes': '',
                  })),
            ),
        ]),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _share,
          onChanged: (v) => setState(() => _share = v),
          title: Text('در جدول دوستانه و هماهنگی با هم‌تمرینی‌ها باشم', style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
          subtitle: Text('فقط آمار کلی و تقسیم‌بندی هفته دیده می‌شود، نه جزئیات سلامت.',
              style: AppTheme.f(11.5, weight: FontWeight.w500, color: gc.textSecondary)),
        ),
      ]);
}
