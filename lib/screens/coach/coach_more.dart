import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../services/coach_api.dart';
import '../../services/fa_number.dart';
import '../../services/photo_upload.dart';
import '../../services/push_stub.dart' if (dart.library.js_interop) '../../services/push_web.dart' as push;
import '../../state/fit_state.dart';
import '../../state/coach_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/photo_source_sheet.dart';
import '../../widgets/report_sheet.dart';
import '../../widgets/look.dart';
import '../../widgets/ui_kit.dart';
import '../pressure_screen.dart' show openPressureScreen;
import '../progress_screen.dart' show showBodyweightSheet;
import 'coach_chat.dart';
import 'coach_habits.dart';
import 'coach_intake.dart';
import 'coach_meals.dart';
import 'coach_page.dart';
import 'coach_screen.dart';
import 'coach_week.dart';

String coachPageTitle(String id) => switch (id) {
      'chat' => 'مربی',
      'week' => 'برنامه‌ی هفته',
      'menu' => 'منوی هفته و لیست خرید',
      'habits' => 'عادت‌ها و ترک سیگار',
      'report' => 'گزارش‌ها',
      'body' => 'بدن من',
      'health' => 'سلامت و آزمایش خون',
      'notify' => 'یادآورها',
      'board' => 'دوستان و چالش‌ها',
      'challenges' => 'چالش‌ها',
      'tests' => 'تست‌های دوره‌ای',
      'exports' => 'گزارش ماهانه و پرونده‌ی سلامت',
      'memory' => 'حافظه‌ی مربی',
      'profile' => 'هدف‌ها و پرسشنامه',
      'settings' => 'تنظیمات مربی',
      'admin' => 'مدیریت افراد',
      'intake' => 'پرسشنامه',
      'gyms' => 'جاهای تمرین',
      _ => 'مربی',
    };

/// The page behind the route 'coach/' plus [id], without its title. 'gyms' stays until the app's own places page can edit
/// what the coach needs to know about a place.
Widget coachPageBody(String id) => switch (id) {
      'chat' => CoachChat(),
      'week' => CoachWeek(),
      'menu' => CoachMeals(),
      'habits' => CoachHabits(),
      'report' => _ReportPage(),
      'body' => _BodyPage(),
      'health' => _HealthPage(),
      'notify' => _NotifyPage(),
      'board' => _BoardPage(),
      'challenges' => _ChallengesPage(),
      'tests' => _TestsPage(),
      'exports' => _ExportsPage(),
      'memory' => _MemoryPage(),
      'profile' => CoachIntake(edit: true),
      'settings' => _SettingsPage(),
      'admin' => _AdminPage(),
      'intake' => CoachIntake(),
      'gyms' => _GymsPage(),
      _ => CoachMore(),
    };

/// The list of pages in the old coach screen.
class CoachMore extends StatelessWidget {
  const CoachMore({super.key});

  static const _pages = [
    ('profile', PhosphorIconsRegular.target, 'هدف، سابقه، روزهای تمرین، لحن مربی'),
    ('report', PhosphorIconsRegular.chartBar, 'جمع‌بندی هفته و تمرکز هفته‌ی بعد'),
    ('body', PhosphorIconsRegular.personSimple, 'عکس از زاویه‌های مختلف ← چربی، تقارن، پوسچر، درصد پیشرفت'),
    ('health', PhosphorIconsRegular.firstAid, 'سابقه‌ی پزشکی، دارو، آزمایش خون'),
    ('notify', PhosphorIconsRegular.bell, 'چک‌این، تمرین صبح و عصر، وعده‌ها، آب، خواب'),
    ('gyms', PhosphorIconsRegular.buildings, 'باشگاه، خانه و سفر، و وسایل هر کدام'),
    ('board', PhosphorIconsRegular.trophy, 'پایبندی و رکوردهای هم‌تمرینی‌ها'),
    ('challenges', PhosphorIconsRegular.flagBanner, 'چالش گروهی: تمرین، آب، قدم، بدون سیگار…'),
    ('tests', PhosphorIconsRegular.ruler, 'قدرت، کوپر، انعطاف، ضربان؛ هر ۶ هفته'),
    ('exports', PhosphorIconsRegular.filePdf, 'نسخه‌ی قابل چاپ و PDF برای خودتان یا پزشک'),
    ('memory', PhosphorIconsRegular.brain, 'هر چیزی که مربی از شما می‌داند'),
    ('settings', PhosphorIconsRegular.gear, 'مصرف هوش مصنوعی و هم‌تمرینی'),
  ];

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        for (final (id, icon, about) in [
          if (coach.admin) ('admin', PhosphorIconsRegular.usersThree, 'تایید عضویت، غیرفعال کردن، پشتیبان'),
          ..._pages,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Pressable(
              onTap: () => openCoachPage(id),
              child: SoftCard(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Icon(icon, color: gc.accent, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(coachPageTitle(id), style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text)),
                      Text(about, style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
                    ]),
                  ),
                  Icon(PhosphorIconsRegular.caretLeft, size: 16, color: gc.textTertiary, textDirection: TextDirection.ltr),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}

InputDecoration _input(GymColors gc, String label, {String? hint}) => coachInput(gc, label: label, hint: hint);

/// One line of a list: a small sign and what it is about.
Widget _point(IconData icon, Color tone, String text, GymColors gc) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Icon(icon, size: 16, color: tone, textDirection: TextDirection.ltr),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: AppTheme.f(15, weight: FontWeight.w400, color: gc.text, height: 1.6))),
      ]),
    );

Text _p(GymColors gc, String s) => Text(s, style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7));

// ---------------- weekly report ----------------

class _ReportPage extends StatefulWidget {
  const _ReportPage();

  @override
  State<_ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends State<_ReportPage> {
  @override
  void initState() {
    super.initState();
    coach.loadReports();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final list = [for (final r in (coach.reports['weekly'] as List?) ?? const []) if (r is Map) r].reversed.toList();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      CoachLinks([
        ('گزارش ماهانه و پرونده‌ی سلامت', () => openCoachPage('exports')),
        ('گزارش تمرین اپ', () => showReportSheet(context)),
      ]),
      CoachButton(label: 'گزارش این هفته را بنویس', busyKey: 'report', onTap: coach.weeklyReport),
      for (final r in list)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SoftCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${r['title_fa'] ?? 'هفته‌ی ${r['week']}'}', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text))),
                Text('پایبندی ${faNum((r['adherence'] as num?) ?? 0)}٪', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
              ]),
              const SizedBox(height: 6),
              Text('${r['summary_fa'] ?? ''}', style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.text, height: 1.7)),
              for (final w in (r['wins_fa'] as List?) ?? const [])
                _point(PhosphorIconsBold.check, gc.sage, '$w', gc),
              for (final w in (r['issues_fa'] as List?) ?? const [])
                _point(PhosphorIconsBold.warning, gc.warn, '$w', gc),
              if ('${r['body_fa'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 6), _p(gc, '${r['body_fa']}')],
              if (((r['next_focus_fa'] as List?) ?? const []).isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('هفته‌ی بعد:', style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text)),
                for (final f in r['next_focus_fa'] as List)
                  Text('• $f', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.text, height: 1.7)),
              ],
            ]),
          ),
        ),
    ]);
  }
}

// ---------------- body analysis ----------------

class _BodyPage extends StatefulWidget {
  const _BodyPage();

  @override
  State<_BodyPage> createState() => _BodyPageState();
}

class _BodyPageState extends State<_BodyPage> {
  static const _poses = [
    ('front', 'جلو'),
    ('side', 'بغل'),
    ('back', 'پشت'),
    ('front_flex', 'جفت بازو از جلو'),
    ('back_flex', 'جفت بازو از پشت'),
    ('side_chest', 'سینه از بغل'),
    ('abs', 'شکم و ران'),
  ];

  final Map<String, String> _photos = {};
  final List<String> _extra = [];
  final _note = TextEditingController();
  Map<String, dynamic>? _result;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    // Photos of today's check-in are already in the timeline.
    _photos.addAll({...?fit.entryOn(todayDate())?.shots});
    coach.loadReports();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(String? pose) async {
    final source = await pickPhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => _picking = true);
    try {
      final names = await pickOriginalPhotos('body', source: source, many: pose == null);
      if (names.isEmpty) return;
      if (pose != null && const {'front', 'side', 'back'}.contains(pose)) {
        fit.attachSavedShot(todayDate(), pose, names.first);
      }
      if (!mounted) return;
      setState(() {
        if (pose == null) {
          _extra.addAll(names);
        } else {
          _photos[pose] = names.first;
        }
      });
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final history = ((coach.reports['body'] as List?) ?? const []).whereType<Map<String, dynamic>>().toList();
    final r = _result ?? history.lastOrNull;
    final count = _photos.length + _extra.length;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      CoachLinks([
        ('عکس‌ها', fit.goTimeline),
        ('اندازه‌ها', fit.goMeasures),
        ('وزن', () => showBodyweightSheet(context)),
        ('تست‌های دوره‌ای', () => openCoachPage('tests')),
      ]),
      _p(gc,
          'نور یکنواخت، پس‌زمینه‌ی ساده، دوربین هم‌ارتفاع ناف، هر بار در همان ساعت (ترجیحاً صبح ناشتا). عکس‌ها با کیفیت اصلی فرستاده می‌شوند. مربی با اولین و آخرین تحلیل مقایسه می‌کند و درصد پیشرفت را می‌دهد. این تحلیل تشخیص پزشکی نیست.'),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final pose in _poses)
          Pill(
            label: _photos.containsKey(pose.$1) ? '✓ ${pose.$2}' : pose.$2,
            icon: PhosphorIconsRegular.camera,
            bg: _photos.containsKey(pose.$1) ? gc.sageSoft : gc.bgRaised2,
            fg: gc.text,
            onTap: _picking ? () {} : () => _pick(pose.$1),
          ),
        Pill(
          label: _extra.isEmpty ? '+ زاویه‌های دیگر' : '+ ${faNum(_extra.length)} عکس دیگر',
          icon: PhosphorIconsRegular.images,
          bg: gc.bgRaised2,
          fg: gc.text,
          onTap: _picking ? () {} : () => _pick(null),
        ),
      ]),
      if (_picking) Padding(padding: const EdgeInsets.only(top: 8), child: _p(gc, 'در حال آماده‌سازی عکس با کیفیت اصلی…')),
      const SizedBox(height: 10),
      TextField(controller: _note, minLines: 2, maxLines: 4, decoration: _input(gc, 'توضیح (اختیاری)', hint: 'مثلاً: حس می‌کنم سرشانه‌ی چپم کوچیک‌تره، شکمم پایین نمیره')),
      const SizedBox(height: 12),
      CoachButton(
        label: count == 0 ? 'تحلیل بدن' : 'تحلیل بدن (${faNum(count)} عکس)',
        busyKey: 'body',
        onTap: () async {
          if (count == 0 || _picking) return;
          if (!await askPhotoConsent(context)) return;
          final photos = {..._photos, for (var i = 0; i < _extra.length; i++) 'extra_${i + 1}': _extra[i]};
          final res = await coach.bodyAnalysis(photos, note: _note.text.trim());
          if (res != null && mounted) {
            setState(() {
              _result = res;
              _photos.clear();
              _extra.clear();
            });
          }
        },
      ),
      if (history.length > 1) ...[
        const CoachSection('روند پیشرفت'),
        SoftCard(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            for (final h in history.reversed.take(12))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Text('${h['at']}'.substring(0, 10), style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (((h['progress_pct'] as num?) ?? 0) / 100).clamp(0, 1).toDouble(),
                        minHeight: 8,
                        color: gc.accent,
                        backgroundColor: gc.bgRaised2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 2,
                    child: Text('${faNum((h['progress_pct'] as num?) ?? 0)}٪ · چربی ${faNum((h['body_fat_pct'] as num?) ?? 0)}٪',
                      style: AppTheme.f(13, weight: FontWeight.w500, color: gc.text))),
                ]),
              ),
          ]),
        ),
      ],
      if (r != null) ..._report(gc, r),
    ]);
  }

  List<Widget> _report(GymColors gc, Map<String, dynamic> r) => [
        const CoachSection('نتیجه'),
        SoftCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _stat(gc, 'پیشرفت تا هدف', '${faNum((r['progress_pct'] as num?) ?? 0)}٪'),
              _stat(gc, 'چربی بدن', '${faNum((r['body_fat_pct'] as num?) ?? 0)}٪'),
            ]),
            if ('${r['body_fat_range_fa'] ?? ''}'.isNotEmpty) _p(gc, 'بازه‌ی چربی: ${r['body_fat_range_fa']}'),
            if ('${r['since_last_fa'] ?? ''}'.isNotEmpty) _p(gc, 'نسبت به دفعه‌ی قبل: ${r['since_last_fa']}'),
            for (final c in (r['changes_fa'] as List?) ?? const []) _p(gc, '• $c'),
            if ('${r['summary_fa'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 6), _p(gc, '${r['summary_fa']}')],
            if ('${r['photo_limits_fa'] ?? ''}'.isNotEmpty)
              Text('${r['photo_limits_fa']}', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textTertiary, height: 1.6)),
          ]),
        ),
        const CoachSection('عضلات و تقارن'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final m in (r['muscles'] as List?) ?? const [])
            if (m is Map)
              Tooltip(
                message: '${m['note_fa'] ?? ''}',
                child: Pill(
                  label: '${m['group_fa']} · ${switch (m['level']) { 'weak' => 'ضعیف', 'strong' => 'قوی', _ => 'متعادل' }}',
                  bg: switch (m['level']) {
                    'weak' => gc.danger.withValues(alpha: 0.15),
                    'strong' => gc.sageSoft,
                    _ => gc.bgRaised2,
                  },
                  fg: gc.text,
                  fontSize: 12,
                  onTap: () {},
                ),
              ),
        ]),
        if ('${r['symmetry_fa'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: _p(gc, '${r['symmetry_fa']}')),
        if (((r['posture'] as List?) ?? const []).isNotEmpty) ...[
          const CoachSection('پوسچر'),
          for (final f in r['posture'] as List)
            if (f is Map)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SoftCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${f['area_fa']}: ${f['issue_fa']}', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
                    _p(gc, '${switch (f['confidence']) { 'high' => 'اطمینان زیاد', 'medium' => 'اطمینان متوسط', _ => 'اطمینان کم' }} · ${f['evidence_fa'] ?? ''}'),
                  ]),
                ),
              ),
        ],
        if (r['see_professional'] == true) const CoachBanner(text: 'پیشنهاد مربی: یک جلسه با فیزیوتراپ یا پزشک ورزشی برای بررسی دقیق.', danger: true),
        if (((r['training_focus'] as List?) ?? const []).isNotEmpty) ...[
          const CoachSection('تمرکز تمرینی'),
          for (final t in r['training_focus'] as List)
            if (t is Map) _p(gc, '• ${t['muscle_fa']}: ${t['how_fa']}'),
        ],
        const CoachSection('حرکات اصلاحی'),
        for (final e in (r['corrective'] as List?) ?? const [])
          if (e is Map<String, dynamic>) ExerciseTile(e: e),
      ];

  Widget _stat(GymColors gc, String label, String value) => Expanded(
        child: Column(children: [
          Text(value, style: AppTheme.f(25, weight: FontWeight.w500, color: gc.text, height: 1.4)),
          Text(label, style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
        ]),
      );
}

// ---------------- health ----------------

/// What was typed on the health page but not saved when it was left, by field.
final Map<String, String> _healthTyped = {};

@visibleForTesting
void forgetTypedHealth() => _healthTyped.clear();

class _HealthPage extends StatefulWidget {
  const _HealthPage();

  @override
  State<_HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<_HealthPage> {
  final _history = TextEditingController();
  final _meds = TextEditingController();
  final _allergies = TextEditingController();
  final _blood = TextEditingController();
  late final _fields = {'history': _history, 'medication': _meds, 'allergies': _allergies, 'blood_text': _blood};
  final List<String> _photos = [];

  /// False until the saved record is in the fields, because saving empty fields would erase it.
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await loadHealthRecord();
    if (!mounted) return;
    if (loaded) {
      _history.text = '${coach.health['history'] ?? ''}';
      _meds.text = '${coach.health['medication'] ?? ''}';
      _allergies.text = '${coach.health['allergies'] ?? ''}';
      for (final MapEntry(:key, value: c) in _fields.entries) {
        if (_healthTyped.remove(key) case final typed?) c.text = typed;
      }
      _ready = true;
    }
    setState(() {});
  }

  @override
  void dispose() {
    if (_ready) {
      for (final MapEntry(:key, value: c) in _fields.entries) {
        if (c.text != '${coach.health[key] ?? ''}') _healthTyped[key] = c.text;
      }
    }
    _history.dispose();
    _meds.dispose();
    _allergies.dispose();
    _blood.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (!_ready) return CoachWaiting(busy: coach.busy.contains('health'), onRetry: _load);
    final tests = [for (final t in (coach.health['blood'] as List?) ?? const []) if (t is Map) t].reversed.toList();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      CoachLinks([
        ('پرونده برای پزشک', () => openCoachPage('exports')),
        ('فشار خون', () => openPressureScreen(context)),
        ('مکمل‌ها', fit.goFood),
        if (fit.healthShown.isNotEmpty) ('داده‌های گوشی و ساعت', () => fit.pushRoute('health')),
      ]),
      TextField(controller: _history, minLines: 2, maxLines: 6, decoration: _input(gc, 'سابقه‌ی آسیب و بیماری', hint: 'مثلاً: جراحی مینیسک زانوی چپ ۱۴۰۱، فتق دیسک L5')),
      const SizedBox(height: 10),
      TextField(controller: _meds, minLines: 1, maxLines: 4, decoration: _input(gc, 'داروها')),
      const SizedBox(height: 10),
      TextField(controller: _allergies, minLines: 1, maxLines: 3, decoration: _input(gc, 'حساسیت‌ها')),
      const SizedBox(height: 12),
      CoachButton(
        label: 'ذخیره',
        busyKey: 'health',
        onTap: () => coach.saveHealth({'history': _history.text, 'medication': _meds.text, 'allergies': _allergies.text}),
      ),
      const CoachSection('آزمایش خون'),
      TextField(controller: _blood, minLines: 3, maxLines: 8, decoration: _input(gc, 'مقادیر را بنویسید', hint: 'مثلاً: ویتامین D 18، فریتین 25، کلسترول 210، قند ناشتا 92')),
      const SizedBox(height: 8),
      Row(children: [
        Pill(
          label: _photos.isEmpty ? 'عکس برگه‌ی آزمایش' : '✓ ${faNum(_photos.length)} عکس',
          icon: PhosphorIconsRegular.camera,
          bg: gc.bgRaised2,
          fg: gc.text,
          onTap: () async {
            final source = await pickPhotoSource(context);
            if (source == null) return;
            final names = await pickOriginalPhotos('blood', source: source);
            if (names.isNotEmpty && mounted) setState(() => _photos.addAll(names));
          },
        ),
      ]),
      const SizedBox(height: 10),
      CoachButton(
        label: 'ثبت و تحلیل آزمایش',
        busyKey: 'blood',
        onTap: () async {
          if (_photos.isNotEmpty && !await askPhotoConsent(context)) return;
          final r = await coach.bloodTest(text: _blood.text, photos: List.of(_photos));
          if (r != null && mounted) {
            _blood.clear();
            setState(_photos.clear);
          }
        },
      ),
      if (tests.length > 1) ...[
        const CoachSection('روند آزمایش‌ها'),
        _BloodTrends(tests: tests.reversed.toList()),
      ],
      for (final t in tests)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SoftCard(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('آزمایش ${t['date'] ?? ''}', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text)),
              if ('${t['red_flag'] ?? ''}'.isNotEmpty) CoachBanner(text: '${t['red_flag']}', danger: true),
              for (final v in (t['values'] as List?) ?? const [])
                if (v is Map)
                  Row(children: [
                    Expanded(
                      child: Text('${v['name']}',
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.text)),
                    ),
                    const SizedBox(width: 12),
                    Ltr(
                      child: Text('${v['value']} ${v['unit'] ?? ''}',
                          style: AppTheme.f(14.5,
                              weight: FontWeight.w500,
                              color: v['flag'] == 'high' || v['flag'] == 'low' ? gc.danger : gc.text)),
                    ),
                  ]),
              if ('${t['notes_fa'] ?? ''}'.isNotEmpty) _p(gc, '${t['notes_fa']}'),
            ]),
          ),
        ),
    ]);
  }
}

// ---------------- gyms ----------------

class _GymsPage extends StatefulWidget {
  const _GymsPage();

  @override
  State<_GymsPage> createState() => _GymsPageState();
}

class _GymsPageState extends State<_GymsPage> {
  late List<Map<String, Object?>> _gyms;

  /// The gyms that were there when the list was read. One the coach adds later is not in it, and saving
  /// must not take that for a removed one.
  late Set<Object?> _known;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _save() async {
    final sent = jsonEncode(_gyms), names = {for (final g in _gyms) g['name']};
    if (!await coach.saveGyms(_gyms, known: _known) || !mounted) return;
    setState(() {
      if (jsonEncode(_gyms) == sent) return _read();
      // Edited meanwhile: that stays, and what was saved from here is known now.
      _known.addAll([for (final g in coach.gyms) if (names.contains(g['name'])) g['id']]);
    });
  }

  void _read() {
    _known = {for (final g in coach.gyms) g['id']};
    _gyms = [
      for (final g in coach.gyms)
        {
          ...g,
          'kind': g['kind'] ?? 'gym',
          'missing': List<String>.from((g['missing'] as List?) ?? const []),
          'extra': List<String>.from((g['extra'] as List?) ?? const []),
        },
    ];
  }

  Future<String?> _ask(String title, {String initial = ''}) async {
    final c = TextEditingController(text: initial);
    final gc = context.gc;
    return showDialog<String>(
      context: context,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: gc.bgRaised,
          title: Text(title, style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text)),
          content: TextField(controller: c, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('لغو')),
            TextButton(onPressed: () => Navigator.of(d).pop(c.text.trim()), child: const Text('تایید')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      _p(gc,
          'باشگاه کامل فرض می‌شود؛ فقط چیزهایی که ندارد یا خراب است را اضافه کنید. «خانه» و «سفر» فقط وزن بدن و وسایلی را دارند که لیست می‌کنید. در چک‌این هر روز جایی را که تمرین می‌کنید انتخاب کنید.'),
      for (final g in _gyms)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SoftCard(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${g['name']}', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text))),
                IconButton(
                  icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.danger),
                  onPressed: () => setState(() => _gyms.remove(g)),
                ),
              ]),
              Wrap(spacing: 6, children: [
                for (final k in const [('gym', 'باشگاه'), ('home', 'خانه'), ('travel', 'سفر')])
                  Pill(
                    label: k.$2,
                    bg: g['kind'] == k.$1 ? gc.ember : gc.bgRaised2,
                    fg: g['kind'] == k.$1 ? gc.onEmber : gc.text,
                    fontSize: 12,
                    onTap: () => setState(() => g['kind'] = k.$1),
                  ),
              ]),
              const SizedBox(height: 8),
              Text(g['kind'] == 'gym' ? 'ندارد / خراب:' : 'وسایل موجود (به‌جز وزن بدن):',
                  style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in (g['kind'] == 'gym' ? g['missing'] : g['extra']) as List<String>)
                  Pill(
                      label: '$m ✕',
                      bg: g['kind'] == 'gym' ? gc.danger.withValues(alpha: 0.14) : gc.sageSoft,
                      fg: gc.text,
                      fontSize: 12,
                      onTap: () => setState(() => ((g['kind'] == 'gym' ? g['missing'] : g['extra']) as List).remove(m))),
                Pill(
                  label: '+ افزودن',
                  bg: gc.bgRaised2,
                  fg: gc.text,
                  fontSize: 12,
                  onTap: () async {
                    final home = g['kind'] != 'gym';
                    final v = await _ask(home ? 'چه وسیله‌ای هست؟ (مثلاً دمبل تا ۲۰ کیلو، کش، بارفیکس)' : 'چه چیزی ندارد؟');
                    if (v != null && v.isNotEmpty) setState(() => ((home ? g['extra'] : g['missing']) as List<String>).add(v));
                  },
                ),
              ]),
              const SizedBox(height: 8),
              Text('یادداشت: ${g['notes'] ?? ''}', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
              GestureDetector(
                onTap: () async {
                  final v = await _ask('یادداشت باشگاه', initial: '${g['notes'] ?? ''}');
                  if (v != null) setState(() => g['notes'] = v);
                },
                child: Text('ویرایش یادداشت', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.accent)),
              ),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in const [('gym', '+ باشگاه'), ('home', '+ خانه'), ('travel', '+ سفر')])
          Pill(
            label: k.$2,
            bg: gc.bgRaised2,
            fg: gc.text,
            onTap: () async {
              final name = await _ask(k.$1 == 'gym' ? 'نام باشگاه' : k.$1 == 'home' ? 'نام (مثلاً خانه)' : 'نام (مثلاً سفر / هتل)',
                  initial: k.$1 == 'home' ? 'خانه' : k.$1 == 'travel' ? 'سفر' : '');
              if (name != null && name.isNotEmpty) {
                setState(() => _gyms.add({'name': name, 'kind': k.$1, 'missing': <String>[], 'extra': <String>[], 'notes': ''}));
              }
            },
          ),
      ]),
      const SizedBox(height: 16),
      CoachButton(label: 'ذخیره', busyKey: 'gyms', onTap: _save),
    ]);
  }
}

// ---------------- memory ----------------

class _MemoryPage extends StatefulWidget {
  const _MemoryPage();

  @override
  State<_MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<_MemoryPage> {
  static const _cats = {
    'goal': 'اهداف',
    'injury': 'درد و آسیب',
    'health': 'سلامت',
    'posture': 'پوسچر',
    'gym': 'باشگاه',
    'food': 'تغذیه',
    'supplement': 'مکمل',
    'schedule': 'زمان‌بندی',
    'preference': 'ترجیحات',
    'partner': 'هم‌تمرینی',
    'progress': 'پیشرفت',
    'other': 'سایر',
  };

  @override
  void initState() {
    super.initState();
    coach.loadMemory();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final facts = [for (final f in (coach.memory['facts'] as List?) ?? const []) if (f is Map) f];
    final weeks = [for (final w in (coach.memory['weeks'] as List?) ?? const []) if (w is Map) w];
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      _p(gc, 'این‌ها چیزهایی است که مربی همیشه به خاطر دارد. سنجاق = هیچ‌وقت خودکار پاک نشود.'),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Pill(
          label: '+ چیزی که مربی باید بداند',
          bg: gc.bgRaised2,
          fg: gc.text,
          onTap: () async {
            final v = await askCoachNote(context, title: 'به خاطر بسپار');
            if (v != null && v.isNotEmpty) {
              await coach.editMemory({
                'add': [
                  {'cat': 'other', 'text': v},
                ],
              });
            }
          },
        ),
      ),
      for (final cat in _cats.entries)
        if (facts.any((f) => f['cat'] == cat.key)) ...[
          CoachSection(cat.value),
          for (final f in facts.where((f) => f['cat'] == cat.key))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: SoftCard(
                padding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
                child: Row(children: [
                  Expanded(child: Text('${f['text']}', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text, height: 1.6))),
                  IconButton(
                    icon: Icon(f['pin'] == true ? PhosphorIconsFill.pushPin : PhosphorIconsRegular.pushPin, size: 18, color: gc.accent),
                    onPressed: () => coach.editMemory({
                      f['pin'] == true ? 'unpin' : 'pin': [f['id']],
                    }),
                  ),
                  IconButton(
                    icon: Icon(PhosphorIconsRegular.trash, size: 18, color: gc.textTertiary),
                    onPressed: () => coach.editMemory({
                      'forceRemove': [f['id']],
                    }),
                  ),
                ]),
              ),
            ),
        ],
      if (weeks.isNotEmpty) ...[
        const CoachSection('هفته‌های گذشته'),
        for (final w in weeks.reversed) _p(gc, '${w['week']}: ${w['text']}'),
      ],
    ]);
  }
}

// ---------------- settings ----------------

class _SettingsPage extends StatefulWidget {
  const _SettingsPage();

  @override
  State<_SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<_SettingsPage> {
  final _key = TextEditingController();
  final _budget = TextEditingController();
  late String _provider;
  late Map<String, String> _models;
  late bool _share;
  late bool _review;
  final _rate = TextEditingController();
  String? _msg;

  static const _names = {'jarvis': 'جارویس', 'anthropic': 'Claude (Anthropic)', 'openai': 'OpenAI', 'gemini': 'Google Gemini'};
  static const _tasks = {
    'plan': 'برنامه‌ی تمرین و گزارش',
    'meals': 'برنامه‌ی غذایی و ماکرو',
    'vision': 'تحلیل عکس بدن و آزمایش',
    'chat': 'چت و پیشنهاد ست',
    'review': 'بازبینی (نظر دوم)',
  };

  bool get _toman => _provider == 'jarvis';

  String _label(String m) => '${((coach.settings['labels'] as Map?) ?? const {})[m] ?? m}';

  @override
  void initState() {
    super.initState();
    final s = coach.settings;
    _provider = '${s['provider'] ?? 'anthropic'}';
    _models = {for (final e in ((s['models'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'};
    _share = s['sharePartner'] == true;
    _review = s['review'] != false;
    _fillBudget();
    final rate = (s['tomanPerMillion'] as num?) ?? 0;
    _rate.text = rate > 0 ? rate.toStringAsFixed(0) : '';
  }

  void _fillBudget() {
    final b = (coach.settings[_toman ? 'budgetToman' : 'budgetUsd'] as num?) ?? 0;
    _budget.text = b > 0 ? b.toStringAsFixed(_toman ? 0 : 2) : '';
  }

  @override
  void dispose() {
    _key.dispose();
    _budget.dispose();
    _rate.dispose();
    super.dispose();
  }

  List<String> _modelsOf(String p) =>
      [for (final m in ((((coach.settings['providers'] as Map?) ?? const {})[p] as Map?)?['models'] as List?) ?? const []) '$m'];

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final info = (((coach.settings['providers'] as Map?) ?? const {})[_provider] as Map?) ?? const {};
    final usage = coach.usage;
    final options = _modelsOf(_provider);
    final spent = usage['currency'] == 'IRT' || (usage['currency'] == null && _toman)
        ? '${faNum(((usage['toman'] as num?) ?? 0).round())} تومان'
        : '\$${((usage['usd'] as num?) ?? 0).toStringAsFixed(3)}';
    final cap = (usage[_toman ? 'budgetToman' : 'budgetUsd'] as num?) ?? 0;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      CoachLinks([
        if (coach.admin) ('مدیریت افراد', () => openCoachPage('admin')),
        ('لحن مربی و پرسشنامه', () => openCoachPage('profile')),
        ('یادآورها', () => openCoachPage('notify')),
      ]),
      const CoachSection('مصرف این ماه'),
      _p(gc,
          '$spent${cap > 0 ? ' از سقف ${_toman ? '${faNum(cap.round())} تومان' : '\$${cap.toStringAsFixed(0)}'}' : ''} · ${faNum(((usage['tokens'] as num?) ?? 0))} توکن در ${faNum((usage['calls'] as num?) ?? 0)} درخواست'),
      if (canManageCoach) ..._service(gc, info, options) else _p(gc, 'سرویس، کلید و سقف هزینه را مدیر تعیین می‌کند.'),
      const CoachSection('هم‌تمرینی'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _share,
        onChanged: (v) => setState(() => _share = v),
        title: Text('هماهنگی با هم‌تمرینی و جدول دوستان', style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
        subtitle: _p(gc, 'فقط وقتی هر دو نفر روشن کنند. مربی روزهای تمرین را هماهنگ می‌کند و در جدول پایبندی، تعداد جلسه و رکوردها دیده می‌شود.'),
      ),
      if (_msg != null) CoachBanner(text: _msg!, danger: true, onClose: () => setState(() => _msg = null)),
      const SizedBox(height: 12),
      CoachButton(label: 'ذخیره', busyKey: 'settings', onTap: _save),
    ]);
  }

  /// Members keep only their own switches: the service, the key and the limit belong to the admin.
  Future<void> _save() async {
    final body = <String, Object?>{'sharePartner': _share};
    if (canManageCoach) {
      final budget = parseFaNum(_budget.text), rate = parseFaNum(_rate.text);
      // A wrong number must not become 0, which means no limit.
      if (_budget.text.trim().isNotEmpty && (budget == null || budget < 0)) {
        return setState(() => _msg = 'سقف هزینه عدد درستی نیست.');
      }
      if (_toman && _rate.text.trim().isNotEmpty && (rate == null || rate <= 0)) {
        return setState(() => _msg = 'نرخ هر میلیون توکن عدد درستی نیست.');
      }
      body.addAll({
        'provider': _provider,
        'models': _models,
        _toman ? 'budgetToman' : 'budgetUsd': budget ?? 0,
        if (_toman) 'tomanPerMillion': ?rate,
        'review': _review,
        if (_key.text.trim().isNotEmpty) 'keys': {_provider: _key.text.trim()},
      });
    }
    setState(() => _msg = null);
    if (!await coach.saveSettings(body) || !mounted) return;
    _key.clear();
    coachSnack(context, 'ذخیره شد.');
  }

  List<Widget> _service(GymColors gc, Map info, List<String> options) => [
      const CoachSection('سرویس هوش مصنوعی'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final p in _names.entries)
          Pill(
            label: p.value,
            bg: _provider == p.key ? gc.ember : gc.bgRaised2,
            fg: _provider == p.key ? gc.onEmber : gc.text,
            onTap: () => setState(() {
              _provider = p.key;
              _models = {};
              _fillBudget();
            }),
          ),
      ]),
      const SizedBox(height: 10),
      if (info['fromServer'] == true)
        _p(gc, 'کلید این سرویس روی سرور تنظیم شده است.')
      else ...[
        TextField(
          controller: _key,
          obscureText: true,
          decoration: _input(gc, info['hasKey'] == true ? 'کلید API (ذخیره شده؛ برای تغییر وارد کنید)' : 'کلید API'),
        ),
        const SizedBox(height: 4),
        _p(gc, 'کلید فقط روی سرور خودتان ذخیره می‌شود و دوباره نمایش داده نمی‌شود.'),
      ],
      const CoachSection('مدل‌ها'),
      for (final task in _tasks.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: DropdownButtonFormField<String>(
            initialValue: options.contains(_models[task.key]) ? _models[task.key] : (options.isEmpty ? null : options.first),
            isExpanded: true,
            decoration: _input(gc, task.value),
            items: [for (final m in options) DropdownMenuItem(value: m, child: Ltr(child: Text(_label(m))))],
            onChanged: (v) => setState(() => _models[task.key] = v ?? ''),
          ),
        ),
      SwitchListTile(
        value: _review,
        onChanged: (v) => setState(() => _review = v),
        title: Text('بازبینی برنامه‌ها با مدل دوم', style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
        subtitle: _p(gc, 'برنامه‌ی هفته و منوی غذایی قبل از ذخیره، با مدل «بازبینی» بررسی می‌شود. اگر ایرادی پیدا کند، مدل اصلی آن را اصلاح می‌کند. دقیق‌تر است ولی هزینه حدوداً دو برابر می‌شود.'),
      ),
      const CoachSection('هزینه'),
      TextField(
        controller: _budget,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: _input(gc, _toman ? 'سقف هزینه‌ی ماهانه (تومان، خالی = بدون سقف)' : 'سقف هزینه‌ی ماهانه (دلار، خالی = بدون سقف)'),
      ),
      if (_toman) ...[
        const SizedBox(height: 10),
        TextField(
          controller: _rate,
          keyboardType: TextInputType.number,
          decoration: _input(gc, 'نرخ پلن جارویس (تومان برای هر ۱ میلیون توکن)'),
        ),
      ],
      ];
}

// ---------------- notifications ----------------

class _NotifyPage extends StatefulWidget {
  const _NotifyPage();

  @override
  State<_NotifyPage> createState() => _NotifyPageState();
}

class _NotifyPageState extends State<_NotifyPage> {
  Map<String, dynamic> _status = {};
  Map<String, dynamic> _r = {};
  String? _msg;
  bool _busy = false;

  static const _times = [
    ('checkin', 'یادآور چک‌این (اگر ثبت نشده باشد)'),
    ('am', 'تمرین صبح'),
    ('pm', 'تمرین عصر (یا تنها جلسه)'),
    ('missed', 'اگر تمرین امروز ثبت نشد'),
    ('bedtime', 'وقت خواب'),
    ('reportAt', 'گزارش هفتگی (جمعه)'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final st = await CoachApi.instance.pushStatus();
      if (!mounted) return;
      setState(() {
        _status = st;
        _r = Map.of((st['reminders'] as Map<String, dynamic>?) ?? {});
      });
    } on CoachFailure catch (e) {
      if (mounted) setState(() => _msg = e.message);
    }
  }

  /// Runs a call to the server and shows its error; tells whether it was done.
  Future<bool> _try(Future<void> Function() job) async {
    try {
      await job();
      if (mounted) setState(() {});
      return true;
    } on CoachFailure catch (e) {
      if (mounted) setState(() => _msg = e.message);
      return false;
    }
  }

  /// Supplements once written here as text. They belong in the app's own list, which has reminders too.
  String get _oldSupplements => '${_r['supplements'] ?? ''}'.trim();

  Future<void> _dropSupplements({required bool keep}) async {
    final list = supplementsIn(_oldSupplements);
    // The server forgets the text first, else both lists would remind.
    final ok = await _try(() async => _status = await CoachApi.instance.saveReminders({'supplements': ''}));
    if (!ok) return;
    if (keep) {
      final known = {for (final s in fit.supplements) (s.name.trim(), s.at)};
      for (final s in list) {
        if (known.add((s.name, s.at))) fit.addSupplement(s.name, dose: s.dose, at: s.at);
      }
    }
    if (mounted) {
      setState(() {
        _r['supplements'] = '';
        _msg = keep ? 'به مکمل‌های اپ اضافه شد و از همان‌جا یادآوری می‌شود.' : 'پاک شد.';
      });
    }
  }

  Future<void> _enable() async {
    final key = '${_status['key'] ?? ''}';
    if (key.isEmpty) return setState(() => _msg = 'کلید نوتیف سرور آماده نیست.');
    if (push.isIos && !push.installedApp) {
      return setState(() => _msg =
          'در آیفون نوتیف فقط وقتی کار می‌کند که اپ به صفحه‌ی اصلی اضافه شده باشد: در Safari دکمه‌ی Share ← Add to Home Screen، بعد اپ را از آیکون باز کنید و دوباره اینجا بزنید.');
    }
    setState(() => _busy = true);
    try {
      final r = await push.subscribePush(key);
      if (r is Map<String, dynamic>) {
        final st = await CoachApi.instance.subscribePush(r);
        if (!mounted) return;
        setState(() {
          _status = st;
          _msg = 'نوتیف روی این دستگاه فعال شد.';
        });
      } else if (mounted) {
        setState(() => _msg = r == 'denied'
            ? 'اجازه‌ی نوتیف داده نشد. از تنظیمات مرورگر یا گوشی اجازه را روشن کنید.'
            : 'این مرورگر نوتیف وب را پشتیبانی نمی‌کند.');
      }
    } catch (e) {
      if (mounted) setState(() => _msg = 'فعال‌سازی نشد: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<TimeOfDay?> _pickTime(String current) {
    final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(current);
    return showTimePicker(
      context: context,
      initialTime: m == null ? const TimeOfDay(hour: 8, minute: 0) : TimeOfDay(hour: int.parse(m.group(1)!), minute: int.parse(m.group(2)!)),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
  }

  static String _hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final devices = (_status['devices'] as num?) ?? 0;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      if (_msg != null) CoachBanner(text: _msg!, onClose: () => setState(() => _msg = null)),
      const SizedBox(height: 8),
      _p(gc, 'دستگاه‌های فعال: ${faNum(devices)}. روی هر گوشی یا کامپیوتری که می‌خواهید نوتیف بگیرد یک بار «فعال‌سازی» را بزنید.'),
      const SizedBox(height: 10),
      CoachButtonPlain(label: _busy ? 'در حال فعال‌سازی…' : 'فعال‌سازی نوتیف روی این دستگاه', onTap: _busy ? null : _enable),
      const SizedBox(height: 8),
      CoachButtonPlain(
        label: 'ارسال نوتیف آزمایشی',
        secondary: true,
        onTap: () => _try(() async {
          final r = await CoachApi.instance.testPush();
          _msg = (r['sent'] as num? ?? 0) > 0 ? 'ارسال شد.' : 'هیچ دستگاهی فعال نیست.';
        }),
      ),
      if (_r.isNotEmpty) ...[
        const SizedBox(height: 12),
        LookGroup([SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _r['on'] == true,
          onChanged: (v) => setState(() => _r['on'] = v),
          title: Text('یادآورها روشن باشند', style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
        )]),
        const CoachSection('زمان‌ها'),
        LookGroup([
        for (final t in _times)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(t.$2, style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Ltr(child: Text('${_r[t.$1] ?? ''}'.isEmpty ? 'خاموش' : '${_r[t.$1]}', style: AppTheme.f(15, weight: FontWeight.w400, color: gc.accent))),
              IconButton(
                icon: Icon(PhosphorIconsRegular.x, size: 16, color: gc.textTertiary),
                onPressed: () => setState(() => _r[t.$1] = ''),
              ),
            ]),
            onTap: () async {
              final picked = await _pickTime('${_r[t.$1] ?? ''}');
              if (picked != null) setState(() => _r[t.$1] = _hm(picked));
            },
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _r['meals'] == true,
          onChanged: (v) => setState(() => _r['meals'] = v),
          title: Text('وعده‌های غذایی (طبق ساعت‌های منو)', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
        ),
        Row(children: [
          Expanded(child: Text('یادآور آزمایش خون', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text))),
          DropdownButton<int>(
            value: ((_r['bloodMonths'] as num?) ?? 3).toInt().clamp(0, 12),
            items: [for (final m in const [0, 2, 3, 4, 6, 12]) DropdownMenuItem(value: m, child: Text(m == 0 ? 'خاموش' : 'هر ${faNum(m)} ماه'))],
            onChanged: (v) => setState(() => _r['bloodMonths'] = v ?? 3),
          ),
        ]),
        Row(children: [
          Expanded(child: Text('آب: هر چند ساعت', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text))),
          DropdownButton<int>(
            value: ((_r['waterEvery'] as num?) ?? 0).toInt().clamp(0, 4),
            items: [for (final h in const [0, 1, 2, 3, 4]) DropdownMenuItem(value: h, child: Text(h == 0 ? 'خاموش' : '${faNum(h)} ساعت'))],
            onChanged: (v) => setState(() => _r['waterEvery'] = v ?? 0),
          ),
        ]),
        ]),
        const SizedBox(height: 8),
        if (_oldSupplements.isNotEmpty)
          SoftCard(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('مکمل‌هایی که قبلاً اینجا نوشته‌ای', style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
              const SizedBox(height: 4),
              _p(gc, _oldSupplements),
              Wrap(children: [
                LinkButton('اضافه کن به مکمل‌های اپ', onTap: () => _dropSupplements(keep: true)),
                LinkButton('پاک کن', color: gc.textSecondary, onTap: () => _dropSupplements(keep: false)),
              ]),
            ]),
          )
        else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: LinkButton('یادآور مکمل‌ها در صفحه‌ی غذا', onTap: fit.goFood),
          ),
        const SizedBox(height: 16),
        CoachButtonPlain(
          label: 'ذخیره',
          onTap: () => _try(() async {
            _status = await CoachApi.instance.saveReminders(_r);
            _msg = 'ذخیره شد.';
          }),
        ),
      ],
    ]);
  }
}

/// The supplements in a line like «09:00 کراتین ۵ گرم، 22:00 منیزیم», with the time in minutes of the day.
@visibleForTesting
List<({String name, String dose, int? at})> supplementsIn(String text) => [
      for (final part in text.split(RegExp(r'[,،\n]')))
        if (RegExp(r'^\s*(?:([0-9۰-۹٠-٩]{1,2}):([0-9۰-۹٠-٩]{2}))?\s*([^0-9۰-۹٠-٩]*)(.*)$').firstMatch(part) case final m?)
          if ('${m[3]}${m[4]}'.trim().isNotEmpty)
            (
              // A name that starts with a number, such as «۵HTP», stays whole.
              name: (m[3]!.trim().isEmpty ? m[4]! : m[3]!).trim(),
              dose: m[3]!.trim().isEmpty ? '' : m[4]!.trim(),
              at: m[1] == null
                  ? null
                  : (int.parse(latinDigits(m[1]!)) * 60 + int.parse(latinDigits(m[2]!))).clamp(0, 24 * 60 - 1),
            ),
    ];

class CoachButtonPlain extends StatelessWidget {
  const CoachButtonPlain({super.key, required this.label, required this.onTap, this.secondary = false});

  final String label;
  final VoidCallback? onTap;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return PrimaryButton(label: label, onTap: onTap, bg: secondary ? gc.bgRaised2 : null, fg: secondary ? gc.text : null);
  }
}

// ---------------- leaderboard ----------------

class _BoardPage extends StatefulWidget {
  const _BoardPage();

  @override
  State<_BoardPage> createState() => _BoardPageState();
}

class _BoardPageState extends State<_BoardPage> {
  @override
  void initState() {
    super.initState();
    coach.loadBoard();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final rows = coach.board;
    String v(Object? x, {String unit = ''}) => x is num ? '${faNum(x)}$unit' : '-';
    final metrics = <(String, String Function(Map))>[
      ('پایبندی هفته', (m) => v(m['adherence'], unit: '٪')),
      ('جلسه در ۷ روز', (m) => v(m['sessions7'])),
      ('رکورد جدید (۳۰ روز)', (m) => v(m['prs30'])),
    ];
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      CoachLinks([('چالش‌ها', () => openCoachPage('challenges'))]),
      _p(gc, 'رقابت دوستانه و اختیاری، فقط درباره‌ی تمرین: پایبندی، تعداد جلسه و رکورد. وزن و چربی بدن اینجا نیست.'),
      const SizedBox(height: 12),
      if (rows.length < 2) ...[
        CoachBanner(
          text: 'هنوز کسی با تو در جدول نیست. اشتراک باید برای هر دو نفر روشن باشد.',
          action: 'روشن یا خاموش کردن اشتراک',
          onAction: () => openCoachPage('settings'),
        ),
        const SizedBox(height: 12),
      ],
      SoftCard(
        padding: const EdgeInsets.all(12),
        child: Table(
          columnWidths: const {0: FlexColumnWidth(1.6)},
          children: [
            TableRow(children: [
              const SizedBox(),
              for (final r in rows)
                Text('${r['name']}', textAlign: TextAlign.center, style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textSecondary)),
            ]),
            for (final m in metrics)
              TableRow(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(m.$1, style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
                ),
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(m.$2(r), textAlign: TextAlign.center, style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
                  ),
              ]),
          ],
        ),
      ),
    ]);
  }
}

/// Each blood marker measured more than once: oldest to newest with a small chart.
class _BloodTrends extends StatelessWidget {
  const _BloodTrends({required this.tests});

  /// Oldest first.
  final List<Map> tests;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final series = <String, List<(String, double, String)>>{};
    final units = <String, String>{};
    for (final t in tests) {
      final date = '${t['date'] ?? '${t['at']}'.substring(0, 10)}';
      for (final v in (t['values'] as List?) ?? const []) {
        if (v is! Map || v['value'] is! num) continue;
        final name = '${v['name']}'.trim();
        (series[name] ??= []).add((date, (v['value'] as num).toDouble(), '${v['flag'] ?? ''}'));
        units[name] = '${v['unit'] ?? ''}';
      }
    }
    final keep = series.entries.where((e) => e.value.length > 1).toList();
    if (keep.isEmpty) return _p(gc, 'هنوز هیچ شاخصی دو بار اندازه گرفته نشده.');
    return SoftCard(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        for (final e in keep)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: Ltr(child: Text(e.key, style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.text))),
              ),
              SizedBox(
                width: 90,
                height: 28,
                child: CustomPaint(painter: _Spark([for (final p in e.value) p.$2], gc.accent)),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: Ltr(
                  child: Text(
                    '${e.value.map((p) => p.$2 == p.$2.roundToDouble() ? p.$2.toInt() : p.$2).join(' → ')} ${units[e.key]}',
                    textAlign: TextAlign.end,
                    style: AppTheme.f(12, weight: FontWeight.w700, color: const {'high', 'low'}.contains(e.value.last.$3) ? gc.danger : gc.textSecondary),
                  ),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _Spark extends CustomPainter {
  _Spark(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final lo = values.reduce((a, b) => a < b ? a : b), hi = values.reduce((a, b) => a > b ? a : b);
    final span = hi - lo == 0 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - (values[i] - lo) / span * (size.height - 4) - 2;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(_Spark old) => old.values != values;
}

Future<void> _openPage(String path) => launchUrl(Uri.parse(CoachApi.instance.pageUrl(path)), webOnlyWindowName: '_blank');

// ---------------- challenges ----------------

class _ChallengesPage extends StatefulWidget {
  const _ChallengesPage();

  @override
  State<_ChallengesPage> createState() => _ChallengesPageState();
}

class _ChallengesPageState extends State<_ChallengesPage> {
  Map<String, dynamic> _data = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load([Future<Map<String, dynamic>> Function()? job]) async {
    setState(() => _busy = true);
    try {
      final d = await (job ?? CoachApi.instance.challenges)();
      if (mounted) setState(() => _data = d);
    } on CoachFailure catch (e) {
      if (mounted) coachSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    final kinds = ((_data['kinds'] as Map?) ?? const {}).cast<String, dynamic>();
    var kind = kinds.keys.firstOrNull ?? 'workouts';
    final target = TextEditingController();
    final days = TextEditingController(text: '30');
    final title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (c, set) => AlertDialog(
            title: const Text('چالش جدید'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in kinds.entries)
                    ChoiceChip(label: Text('${(k.value as Map)['label']}'), selected: kind == k.key, onSelected: (_) => set(() => kind = k.key)),
                ]),
                TextField(controller: target, keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: 'هدف (${(kinds[kind] as Map?)?['unit'] ?? ''})', hintText: 'خالی = پیش‌فرض')),
                TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'چند روز؟')),
                TextField(controller: title, decoration: const InputDecoration(labelText: 'نام چالش (اختیاری)')),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('لغو')),
              TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('بساز')),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final goal = parseFaNum(target.text), length = days.text.trim().isEmpty ? 30 : parseFaNum(days.text);
    if ((target.text.trim().isNotEmpty && (goal == null || goal <= 0)) || length == null || length < 1) {
      return coachSnack(context, 'هدف یا تعداد روز عدد درستی نیست.');
    }
    await _load(() => CoachApi.instance.newChallenge({
          'kind': kind,
          'target': ?goal,
          'days': length.round(),
          'title': title.text.trim(),
        }));
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final list = [for (final c in (_data['list'] as List?) ?? const []) if (c is Map) c];
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      _p(gc, 'چالش دوستانه بین اعضا؛ هر کس با داده‌ی خودش سنجیده می‌شود. فقط رقابت، بدون خرید یا هزینه‌ی گروهی.'),
      const SizedBox(height: 10),
      CoachButtonPlain(label: _busy ? '…' : '+ چالش جدید', onTap: _busy ? null : _create),
      for (final c in list)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SoftCard(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${c['title']}', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text))),
                Text('روز ${faNum((c['elapsed'] as num?) ?? 0)} از ${faNum((c['days'] as num?) ?? 0)}',
                    style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
              ]),
              const SizedBox(height: 6),
              for (final (i, s) in ((c['standings'] as List?) ?? const []).whereType<Map>().indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    SizedBox(width: 24, child: Text(i == 0 ? '🥇' : i == 1 ? '🥈' : i == 2 ? '🥉' : faNum(i + 1))),
                    Expanded(
                      child: Text('${s['label']}${s['me'] == true ? ' (شما)' : ''}',
                          style: AppTheme.f(13.5, weight: FontWeight.w400, color: s['me'] == true ? gc.accent : gc.text)),
                    ),
                    Text('${faNum((s['done'] as num?) ?? 0)} روز · رشته ${faNum((s['streak'] as num?) ?? 0)}',
                        style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
                  ]),
                ),
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () => _load(() => CoachApi.instance.joinChallenge('${c['id']}', leave: c['joined'] == true)),
                child: Text(c['joined'] == true ? 'خروج از چالش' : 'شرکت در چالش',
                    style: AppTheme.f(13, weight: FontWeight.w700, color: c['joined'] == true ? gc.textTertiary : gc.accent)),
              ),
            ]),
          ),
        ),
    ]);
  }
}

// ---------------- fitness tests ----------------

class _TestsPage extends StatefulWidget {
  const _TestsPage();

  @override
  State<_TestsPage> createState() => _TestsPageState();
}

class _TestsPageState extends State<_TestsPage> {
  Map<String, dynamic> _data = {};
  final Map<String, TextEditingController> _c = {};
  String? _msg;

  @override
  void initState() {
    super.initState();
    CoachApi.instance.tests().then((d) {
      if (mounted) setState(() => _data = d);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final kinds = [for (final k in (_data['kinds'] as List?) ?? const []) if (k is Map) k];
    final list = [for (final t in (_data['list'] as List?) ?? const []) if (t is Map) t].reversed.toList();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      _p(gc,
          'هر ۶ هفته (و در هفته‌ی تست بلوک) این‌ها را بسنجید؛ هر کدام را که انجام ندادید خالی بگذارید. ۱RM را می‌توانید از یک ست ۳ تا ۵ تکراری سنگین تخمین بزنید: وزن × (۱ + تکرار ÷ ۳۰). مربی نتیجه‌ها را می‌بیند و برنامه را با آن‌ها تنظیم می‌کند.'),
      if (_msg != null) CoachBanner(text: _msg!, onClose: () => setState(() => _msg = null)),
      const SizedBox(height: 8),
      for (final k in kinds)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            controller: _c['${k['key']}'] ??= TextEditingController(),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: _input(gc, '${k['name']} (${k['unit']})'),
          ),
        ),
      const SizedBox(height: 14),
      CoachButtonPlain(
        label: 'ثبت نتایج امروز',
        onTap: () async {
          final wrong = kinds.where((k) {
            final text = _c['${k['key']}']?.text.trim() ?? '';
            return text.isNotEmpty && parseFaNum(text) == null;
          }).firstOrNull;
          if (wrong != null) return setState(() => _msg = 'عدد «${wrong['name']}» درست نیست.');
          final items = [
            for (final k in kinds)
              if (parseFaNum(_c['${k['key']}']?.text ?? '') case final value?)
                {'key': k['key'], 'name': k['name'], 'unit': k['unit'], 'value': value},
          ];
          if (items.isEmpty) return setState(() => _msg = 'حداقل یک نتیجه وارد کنید.');
          try {
            final l = await CoachApi.instance.addTest({'items': items});
            if (!mounted) return;
            setState(() {
              _data = {..._data, 'list': l};
              for (final c in _c.values) {
                c.clear();
              }
              _msg = 'ثبت شد.';
            });
          } on CoachFailure catch (e) {
            if (mounted) setState(() => _msg = e.message);
          }
        },
      ),
      if (list.isNotEmpty) const CoachSection('سابقه'),
      for (final t in list)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SoftCard(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t['date']}', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
              for (final i in (t['items'] as List?) ?? const [])
                if (i is Map) _p(gc, '${i['name']}: ${faNum((i['value'] as num?) ?? 0)} ${i['unit']}'),
            ]),
          ),
        ),
    ]);
  }
}

// ---------------- printable reports ----------------

class _ExportsPage extends StatefulWidget {
  const _ExportsPage();

  @override
  State<_ExportsPage> createState() => _ExportsPageState();
}

class _ExportsPageState extends State<_ExportsPage> {
  bool _busy = false;
  String? _msg;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      _p(gc, 'صفحه‌ها در یک زبانه‌ی جدید باز می‌شوند؛ با دکمه‌ی «ذخیره‌ی PDF / چاپ» یا Share ← Print آن را PDF کنید.'),
      if (_msg != null) CoachBanner(text: _msg!, danger: true, onClose: () => setState(() => _msg = null)),
      const SizedBox(height: 12),
      CoachButtonPlain(
        label: _busy ? 'مربی در حال نوشتن گزارش ماهانه…' : 'نوشتن گزارش ماهانه‌ی جدید و باز کردن',
        onTap: _busy
            ? null
            : () async {
                setState(() => _busy = true);
                try {
                  await CoachApi.instance.monthlyReport();
                  await _openPage('api/coach/export/monthly');
                } on CoachFailure catch (e) {
                  if (mounted) setState(() => _msg = e.message);
                } finally {
                  if (mounted) setState(() => _busy = false);
                }
              },
      ),
      const SizedBox(height: 8),
      CoachButtonPlain(label: 'آخرین گزارش ماهانه', secondary: true, onTap: () => _openPage('api/coach/export/monthly')),
      const SizedBox(height: 8),
      CoachButtonPlain(label: 'پرونده‌ی سلامت برای پزشک', secondary: true, onTap: () => _openPage('api/coach/export/medical')),
    ]);
  }
}

// ---------------- admin ----------------

class _AdminPage extends StatefulWidget {
  const _AdminPage();

  @override
  State<_AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<_AdminPage> {
  List<Map> _people = [];
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await CoachApi.instance.people();
      if (mounted) setState(() => _people = [for (final p in (d['people'] as List?) ?? const []) if (p is Map) p]);
    } catch (_) {
      if (mounted) setState(() => _msg = 'فقط مدیر به این بخش دسترسی دارد.');
    }
  }

  Future<void> _do(String action, Map p) async {
    try {
      await CoachApi.instance.personAction(action, '${p['name']}');
      await _load();
    } on CoachFailure catch (e) {
      if (mounted) setState(() => _msg = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final pending = _people.where((p) => p['status'] == 'pending').toList();
    final active = _people.where((p) => p['status'] == 'active').toList();
    final off = _people.where((p) => p['status'] == 'disabled').toList();
    Widget row(Map p, List<(String, String, Color)> actions) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SoftCard(
            padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['label']}', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text)),
                  Ltr(child: Text('/${p['name']}/', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textTertiary))),
                ]),
              ),
              for (final a in actions)
                TextButton(onPressed: () => _do(a.$1, p), child: Text(a.$2, style: AppTheme.f(13, weight: FontWeight.w800, color: a.$3))),
            ]),
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 120), children: [
      _p(gc,
          'هر کسی می‌تواند از صفحه‌ی اول سایت «درخواست عضویت» بدهد؛ تا شما تایید نکنید وارد نمی‌شود. تعداد افراد محدودیتی ندارد. هر نفر داده، رمز و مربی جدا دارد.'),
      if (_msg != null) CoachBanner(text: _msg!, onClose: () => setState(() => _msg = null)),
      CoachSection('در انتظار تایید (${faNum(pending.length)})'),
      if (pending.isEmpty) _p(gc, 'درخواستی نیست.'),
      for (final p in pending) row(p, [('approve', 'تایید', gc.sage), ('reject', 'رد', gc.danger)]),
      CoachSection('فعال (${faNum(active.length)})'),
      for (final p in active) row(p, p['fixed'] == true ? const [] : [('disable', 'غیرفعال', gc.textTertiary)]),
      if (off.isNotEmpty) CoachSection('غیرفعال (${faNum(off.length)})'),
      for (final p in off) row(p, [('enable', 'فعال کردن', gc.accent)]),
      const CoachSection('پشتیبان'),
      _p(gc, 'سرور هر روز یک نسخه‌ی رمزدار از همه‌ی داده‌ها نگه می‌دارد (۱۴ روز اخیر). برای دانلود آخرین نسخه بزنید.'),
      const SizedBox(height: 8),
      CoachButtonPlain(label: 'دانلود آخرین پشتیبان رمزدار', secondary: true, onTap: () => _openPage('api/admin/backup')),
    ]);
  }
}
