import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../l10n/l10n.dart';
import '../../services/fa_number.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/look.dart';
import '../../widgets/ui_kit.dart';
import 'coach_page.dart';
import 'coach_screen.dart';
import 'coach_today.dart' show showCheckinSheet;

/// Water, smoking (with a full quit program and its own consultation), caffeine and other daily habits.
/// Everything here is visible to the AI coach.
class CoachHabits extends StatefulWidget {
  const CoachHabits({super.key});

  @override
  State<CoachHabits> createState() => _CoachHabitsState();
}

class _CoachHabitsState extends State<CoachHabits> {
  @override
  void initState() {
    super.initState();
    coach.loadHabits();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: fit,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
        children: [
          _WaterCard(),
          SizedBox(height: 12),
          _SmokingCard(),
          SizedBox(height: 12),
          _CountersCard(),
          SizedBox(height: 12),
          _DayCard(),
        ],
      ),
    );
  }
}

String _liters(num ml) => faNum(double.parse((ml / 1000).toStringAsFixed(ml % 1000 == 0 ? 0 : 2)));

// ---------------- water ----------------

class _WaterCard extends StatelessWidget {
  const _WaterCard();

  /// Always today's water, also when another day is open in the food pages.
  static void _drink(BuildContext context, int ml) {
    final sip = fit.addWaterOn(todayDate(), ml);
    if (sip != null) {
      coachSnack(context, '${faNum(ml)} میلی‌لیتر آب ثبت شد.', undo: () => fit.removeWaterSip(sip));
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final goals = fit.activeGoals;
    final glass = goals.glassMl <= 0 ? 250 : goals.glassMl;
    final goalMl = goals.waterMl;
    final drunk = fit.waterOn(todayDate());
    final glasses = drunk / glass;
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconTile(LookSubject.water),
          const SizedBox(width: 12),
          Expanded(child: Text('آب امروز', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text))),
          Text('هدف ${_liters(goalMl)} لیتر', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
        ]),
        const SizedBox(height: 10),
        Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 8, children: [
          Text('${faNum(double.parse(glasses.toStringAsFixed(1)))} لیوان',
              style: AppTheme.f(26, weight: FontWeight.w500, color: gc.text)),
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('(${_liters(drunk)} لیتر)', style: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary)),
          ),
        ]),
        const SizedBox(height: 8),
        LookBar(goalMl <= 0 ? 0 : (drunk / goalMl).clamp(0, 1).toDouble(), height: 8, subject: LookSubject.water),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Pill(label: '+ ۱ لیوان (${faNum(glass)} ml)', icon: PhosphorIconsRegular.beerStein, bg: gc.pillFill, fg: gc.pillText, onTap: () => _drink(context, glass)),
          Pill(label: '+ ۰٫۵ لیتر', bg: gc.pillFill, fg: gc.pillText, onTap: () => _drink(context, 500)),
          Pill(label: '+ ۱ لیتر', bg: gc.pillFill, fg: gc.pillText, onTap: () => _drink(context, 1000)),
          Pill(
            label: 'اندازه‌ی لیوان',
            icon: PhosphorIconsRegular.gear,
            bg: gc.bgRaised2,
            fg: gc.textSecondary,
            onTap: () async {
              final v = await showDialog<int>(
                context: context,
                builder: (d) => Directionality(
                  textDirection: TextDirection.rtl,
                  child: SimpleDialog(title: const Text('اندازه‌ی لیوان'), children: [
                    for (final ml in const [150, 200, 250, 300, 330, 400, 500])
                      SimpleDialogOption(onPressed: () => Navigator.of(d).pop(ml), child: Text('${faNum(ml)} میلی‌لیتر')),
                  ]),
                ),
              );
              if (v != null) fit.setNutritionGoals(fit.activeGoals.copyWith(glassMl: v));
            },
          ),
        ]),
      ]),
    );
  }
}

// ---------------- smoking ----------------

const _methods = <String, (String, String)>{
  'cold': ('قطع یکباره', 'چند روز آمادگی، بعد در تاریخ ترک کاملاً قطع. بیشترین شانس موفقیت برای خیلی‌ها.'),
  'taper': ('کاهش تدریجی', 'هر چند روز تعداد سیگار کمتر می‌شود تا در تاریخ ترک به صفر برسد.'),
  'schedule': ('سیگار زمان‌بندی‌شده', 'فقط در ساعت‌های مشخص؛ فاصله‌ی بین سیگارها مرحله‌به‌مرحله بیشتر می‌شود تا صفر.'),
  'situations': ('حذف موقعیت‌ها', 'هر بار یک موقعیت حذف می‌شود: بعد غذا، با چای، در ماشین، با دوستان، صبح… تا هیچ‌کدام نماند.'),
  'nrt': ('با جایگزین نیکوتین', 'چسب، آدامس یا قرص مکیدنی نیکوتین، با نظر پزشک یا داروساز، و بعد کم کردن نیکوتین.'),
  'reduce': ('فقط کم کردن', 'فعلاً رسیدن به تعداد کمتر در روز، با مسیر ترک کامل در آینده.'),
};

const _milestones = <(double, String)>[
  (0.33, '۲۰ دقیقه: ضربان قلب و فشار خون پایین‌تر می‌آید.'),
  (12, '۱۲ ساعت: مونوکسید کربن خون به حد عادی برمی‌گردد.'),
  (48, '۲ روز: حس بویایی و چشایی بهتر می‌شود.'),
  (72, '۳ روز: نیکوتین از بدن خارج شده؛ اوج علائم ترک، بعد کم می‌شود.'),
  (24 * 14, '۲ هفته تا ۳ ماه: گردش خون و عملکرد ریه بهتر می‌شود (کاردیو را حس می‌کنی).'),
  (24 * 30, '۱ تا ۹ ماه: سرفه و تنگی نفس کمتر می‌شود.'),
  (24 * 365, '۱ سال: خطر بیماری قلبی حدوداً نصف می‌شود.'),
  (24 * 365 * 5, '۵ سال: خطر سکته‌ی مغزی خیلی کمتر می‌شود.'),
  (24 * 365 * 10, '۱۰ سال: خطر سرطان ریه حدوداً نصف می‌شود.'),
];

/// Counts one cigarette. Asks first when the quit plan does not allow it yet.
Future<void> _smoked(BuildContext context) async {
  final today = (coach.habits['today'] as Map?) ?? const {};
  final max = today['max'] as num?;
  final next = DateTime.tryParse('${today['nextAllowed'] ?? ''}')?.toLocal();
  final early = next != null && DateTime.now().isBefore(next);
  if ((max != null && cigarettesToday >= max) || early) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('مطمئنی؟'),
          content: Text(early
              ? 'طبق برنامه سیگار بعدی از ساعت ${next.hour}:${'${next.minute}'.padLeft(2, '0')} مجاز است. اول «هوس دارم» را بزن تا ۵ دقیقه با هم ردش کنیم.'
              : 'سهم امروزت (${faNum(max!)}) تمام شده. اول «هوس دارم» را امتحان کن.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('نه، صبر می‌کنم')),
            TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('کشیدم، ثبت کن')),
          ],
        ),
      ),
    );
    if (ok != true) return;
  }
  await coach.logHabit({'cig': 1});
}

/// Helps through a craving: how strong, why, then what to do now.
Future<void> _craving(BuildContext context) async {
  var level = 6.0;
  final trigger = TextEditingController();
  final go = await showDialog<bool>(
    context: context,
    builder: (d) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('هوس سیگار'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('شدت: ${faNum(level.round())} از ۱۰'),
            Slider(value: level, min: 1, max: 10, divisions: 9, onChanged: (v) => set(() => level = v)),
            TextField(controller: trigger, decoration: const InputDecoration(labelText: 'چه چیزی باعثش شد؟', hintText: 'بعد از غذا، استرس، چای، دوستان…')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('لغو')),
            TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('کمکم کن')),
          ],
        ),
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  final tip = await coach.craving(level.round(), trigger.text.trim());
  if (tip == null || !context.mounted) return;
  await showDialog<void>(context: context, builder: (_) => _CravingHelp(tip: tip));
}

/// Cigarettes today, with one tap for another one and one for help with a craving.
class CigaretteRow extends StatelessWidget {
  const CigaretteRow({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final max = ((coach.habits['today'] as Map?)?['max'] as num?);
    final text = Text('سیگار: ${faNum(cigarettesToday)}${max == null ? '' : ' از ${faNum(max)}'}',
        style: AppTheme.f(17, weight: FontWeight.w400, color: gc.text, height: 1.4));
    final pills = Row(mainAxisSize: MainAxisSize.min, children: [
      ActionPill('هوس دارم', minWidth: 72, onTap: () => _craving(context)),
      const SizedBox(width: 6),
      ActionPill('کشیدم', minWidth: 72, onTap: () => _smoked(context)),
    ]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: LayoutBuilder(builder: (context, box) {
        final under = lookRoomy(context) || box.maxWidth < 300;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const IconTile(LookSubject.smoking, icon: PhosphorIconsBold.cigarette),
            const SizedBox(width: 12),
            Expanded(
              child: under ? text : FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: text),
            ),
            if (!under) ...[const SizedBox(width: 8), pills],
          ]),
          if (under)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FittedBox(fit: BoxFit.scaleDown, child: pills),
            ),
        ]);
      }),
    );
  }
}

/// What was counted on the app's current day: cig, caffeine, sugar...
Map get _countedToday => (((coach.habits['days'] as Map?) ?? const {})[coachDay] as Map?) ?? const {};

num get cigarettesToday => (_countedToday['cig'] as num?) ?? 0;

class _SmokingCard extends StatefulWidget {
  const _SmokingCard();

  @override
  State<_SmokingCard> createState() => _SmokingCardState();
}

class _SmokingCardState extends State<_SmokingCard> {
  bool _plan = false;

  Future<void> _consult() async {
    if (await coach.openSmokingConsult()) openCoachPage('chat');
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final quit = coach.habits['quit'] as Map?;
    final active = quit?['active'] == true;
    final stats = (coach.habits['stats'] as Map?) ?? const {};
    final today = (coach.habits['today'] as Map?) ?? const {};
    final todayCount = cigarettesToday;
    final plan = quit?['plan'] as Map?;
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const IconTile(LookSubject.smoking),
          const SizedBox(width: 12),
          Expanded(child: Text('سیگار و ترک سیگار', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text))),
          if (active) Text(_methods[quit!['method']]?.$1 ?? '', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
        ]),
        const SizedBox(height: 10),
        if (!active) ...[
          Text(
              'مربی هوش مصنوعی برای روشی که انتخاب می‌کنی برنامه‌ی روزبه‌روز می‌نویسد، هر روز سهم و فاصله‌ی مجاز را نشان می‌دهد، در لحظه‌ی هوس کمکت می‌کند و یک مشاوره‌ی جدا فقط برای ترک سیگار داری.',
              style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
          const SizedBox(height: 10),
          Text('سیگار امروز: ${faNum(todayCount)}', style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill(label: '+ کشیدم', bg: gc.bgRaised2, fg: gc.text, onTap: () => _smoked(context)),
            Pill(label: 'شروع برنامه‌ی ترک یا کاهش', bg: gc.ember, fg: gc.onEmber, onTap: () => _startSheet(context)),
            Pill(label: 'مشاوره‌ی ترک سیگار', icon: PhosphorIconsRegular.chatsCircle, bg: gc.bgRaised2, fg: gc.text, onTap: _consult),
          ]),
        ] else ...[
          Row(children: [
            _stat(gc, _freeLabel((stats['freeHours'] as num?) ?? 0), 'بدون سیگار'),
            _stat(gc, faNum((stats['avoided'] as num?) ?? 0), 'سیگار نکشیده'),
            _stat(gc, faNum((stats['saved'] as num?) ?? 0), 'تومان پس‌انداز'),
          ]),
          const SizedBox(height: 10),
          Text(
            'روز ${faNum((today['day'] as num?) ?? 1)} برنامه · امروز ${faNum(todayCount)}'
            '${today['max'] == null ? '' : ' از حداکثر ${faNum(today['max'] as num)}'}'
            '${((today['interval'] as num?) ?? 0) > 0 ? ' · فاصله حداقل ${faNum(today['interval'] as num)} دقیقه' : ''}',
            style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text),
          ),
          if ('${(today['step'] as Map?)?['rule_fa'] ?? ''}'.isNotEmpty)
            Text('${(today['step'] as Map)['rule_fa']}', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6)),
          if (DateTime.tryParse('${today['nextAllowed'] ?? ''}')?.toLocal().isAfter(DateTime.now()) ?? false)
            _NextAllowed(at: DateTime.parse('${today['nextAllowed']}').toLocal()),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill(label: 'هوس دارم', icon: PhosphorIconsRegular.lifebuoy, bg: gc.ember, fg: gc.onEmber, onTap: () => _craving(context)),
            Pill(label: '+ کشیدم', bg: gc.bgRaised2, fg: gc.text, onTap: () => _smoked(context)),
            Pill(label: 'مشاوره‌ی ترک سیگار', icon: PhosphorIconsRegular.chatsCircle, bg: gc.bgRaised2, fg: gc.text, onTap: _consult),
            Pill(label: _plan ? 'بستن برنامه' : 'برنامه‌ی کامل', bg: gc.bgRaised2, fg: gc.text, onTap: () => setState(() => _plan = !_plan)),
          ]),
          if (_plan && plan != null) ..._planView(gc, plan, (today['day'] as num?)?.toInt() ?? 1),
          if (_plan) ...[
            const SizedBox(height: 12),
            Text('نقاط عطف سلامتی', style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text)),
            for (final m in _milestones)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(((stats['freeHours'] as num?) ?? 0) >= m.$1 ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle,
                      size: 16, color: ((stats['freeHours'] as num?) ?? 0) >= m.$1 ? gc.sage : gc.textTertiary),
                  const SizedBox(width: 6),
                  Expanded(child: Text(m.$2, style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6))),
                ]),
              ),
            const SizedBox(height: 10),
            Row(children: [
              GestureDetector(
                onTap: () => _startSheet(context),
                child: Text('تغییر روش یا شروع دوباره', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.accent)),
              ),
              const SizedBox(width: 16),
              GestureDetector(
                onTap: coach.stopQuit,
                child: Text('توقف برنامه', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textTertiary)),
              ),
            ]),
          ],
        ],
      ]),
    );
  }

  static String _freeLabel(num hours) =>
      hours < 24 ? '${faNum(hours.floor())} ساعت' : '${faNum((hours / 24).floor())} روز';

  Widget _stat(GymColors gc, String value, String label) => Expanded(
        child: Column(children: [
          FittedBox(child: Text(value, style: AppTheme.f(22, weight: FontWeight.w500, color: gc.text))),
          Text(label, style: AppTheme.f(12.5, weight: FontWeight.w400, color: gc.textSecondary)),
        ]),
      );

  List<Widget> _planView(GymColors gc, Map plan, int day) {
    Widget section(String title, Object? body) => '${body ?? ''}'.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
              Text('$body', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
            ]),
          );
    return [
      const Divider(height: 24),
      section('خلاصه', plan['summary_fa']),
      section('وابستگی به نیکوتین', plan['dependence_fa']),
      const SizedBox(height: 8),
      Text('مراحل', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
      for (final s in (plan['steps'] as List?) ?? const [])
        if (s is Map)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: day >= ((s['from_day'] as num?) ?? 0) && day <= ((s['to_day'] as num?) ?? 0) ? gc.pillFill : gc.bgRaised2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'روز ${faNum((s['from_day'] as num?) ?? 0)} تا ${faNum((s['to_day'] as num?) ?? 0)}: حداکثر ${faNum((s['max_per_day'] as num?) ?? 0)} در روز'
              '${((s['interval_min'] as num?) ?? 0) > 0 ? '، فاصله ${faNum(s['interval_min'] as num)} دقیقه' : ''}'
              '${'${s['rule_fa'] ?? ''}'.isEmpty ? '' : '\n${s['rule_fa']}'}',
              style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.text, height: 1.6),
            ),
          ),
      if (((plan['triggers'] as List?) ?? const []).isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('محرک‌ها و جایگزین‌ها', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
        for (final t in plan['triggers'] as List)
          if (t is Map)
            Text('• ${t['trigger_fa']} ← ${t['replacement_fa']}', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
      ],
      section('ابزارهای لحظه‌ی هوس', ((plan['craving_tools_fa'] as List?) ?? const []).map((x) => '• $x').join('\n')),
      if (((plan['withdrawal'] as List?) ?? const []).isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('علائم ترک', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text)),
        for (final w in plan['withdrawal'] as List)
          if (w is Map)
            Text('• ${w['symptom_fa']} (${w['when_fa']}): ${w['tip_fa']}',
                style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
      ],
      section('تمرین و ورزش', plan['training_fa']),
      section('وزن و تغذیه', plan['weight_fa']),
      section('خواب و استرس', plan['sleep_stress_fa']),
      section('اگر لغزیدی', plan['slip_fa']),
      section('پزشک و دارو', plan['medical_fa']),
    ];
  }

  Future<void> _startSheet(BuildContext context) async {
    final perDay = TextEditingController(text: '10');
    final years = TextEditingController();
    final price = TextEditingController();
    final perPack = TextEditingController(text: '20');
    final target = TextEditingController();
    final why = TextEditingController();
    final triggers = TextEditingController();
    final tried = TextEditingController();
    var method = 'cold';
    var kind = 'cigarette';
    var first = 'within 30 minutes';
    var quitDate = DateTime.now().add(const Duration(days: 7));
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (c, set) {
            final gc = c.gc;
            InputDecoration dec(String l, [String? h]) => InputDecoration(labelText: l, hintText: h, isDense: true);
            return AlertDialog(
              backgroundColor: gc.bgRaised,
              title: const Text('برنامه‌ی ترک یا کاهش'),
              content: SizedBox(
                width: 520,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final k in const [('cigarette', 'سیگار'), ('hookah', 'قلیان'), ('vape', 'ویپ'), ('pipe', 'پیپ')])
                        ChoiceChip(label: Text(k.$2), selected: kind == k.$1, onSelected: (_) => set(() => kind = k.$1)),
                    ]),
                    TextField(controller: perDay, keyboardType: TextInputType.number, decoration: dec('چند تا در روز؟ (قلیان: چند وعده)')),
                    TextField(controller: years, keyboardType: TextInputType.number, decoration: dec('چند سال؟')),
                    const SizedBox(height: 8),
                    const Text('اولین سیگار بعد از بیدار شدن:'),
                    Wrap(spacing: 6, children: [
                      for (final f in const [('within 5 minutes', '۵ دقیقه'), ('within 30 minutes', '۶ تا ۳۰ دقیقه'), ('within 60 minutes', '۳۱ تا ۶۰ دقیقه'), ('after 60 minutes', 'بعد از یک ساعت')])
                        ChoiceChip(label: Text(f.$2), selected: first == f.$1, onSelected: (_) => set(() => first = f.$1)),
                    ]),
                    TextField(controller: price, keyboardType: TextInputType.number, decoration: dec('قیمت هر بسته (تومان)')),
                    TextField(controller: perPack, keyboardType: TextInputType.number, decoration: dec('تعداد در هر بسته')),
                    const SizedBox(height: 10),
                    const Text('روش:'),
                    RadioGroup<String>(
                      groupValue: method,
                      onChanged: (v) => set(() => method = v ?? method),
                      child: Column(children: [
                        for (final m in _methods.entries)
                          RadioListTile<String>(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: m.key,
                            title: Text(m.value.$1),
                            subtitle: Text(m.value.$2, style: const TextStyle(fontSize: 11.5)),
                          ),
                      ]),
                    ),
                    if (method == 'reduce')
                      TextField(controller: target, keyboardType: TextInputType.number, decoration: dec('هدف: چند تا در روز؟')),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(method == 'reduce' ? 'تاریخ رسیدن به هدف' : 'تاریخ ترک'),
                      trailing: Text(t.shortDateYear(quitDate)),
                      onTap: () async {
                        final p = await showDatePicker(
                            context: c, initialDate: quitDate, firstDate: DateTime.now().subtract(const Duration(days: 30)), lastDate: DateTime.now().add(const Duration(days: 120)));
                        if (p != null) set(() => quitDate = p);
                      },
                    ),
                    TextField(controller: why, maxLines: 2, decoration: dec('چرا می‌خواهی ترک کنی؟', 'مثلاً: نفس در کاردیو، سلامتی، خانواده، پول')),
                    TextField(controller: triggers, maxLines: 2, decoration: dec('کی بیشتر می‌کشی؟', 'بعد از غذا، با چای، استرس کاری، در ماشین، با دوستان')),
                    TextField(controller: tried, maxLines: 2, decoration: dec('قبلاً امتحان کردی؟ چه شد؟')),
                  ]),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('لغو')),
                TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('بساز')),
              ],
            );
          },
        ),
      ),
    );
    if (ok != true) return;
    num? n(TextEditingController c) => numberIn(c.text);
    await coach.startQuit({
      'kind': kind,
      'method': method,
      'perDay': n(perDay) ?? 10,
      'years': n(years),
      'firstAfterWaking': first,
      'packPrice': n(price) ?? 0,
      'perPack': (n(perPack) ?? 20).round(),
      if (method == 'reduce') 'target': n(target),
      'quitDate': quitDate.toIso8601String(),
      'why': why.text.trim(),
      'triggers': triggers.text.trim(),
      'tried': tried.text.trim(),
    });
  }
}

/// The first number in what was typed, so «۵۰٬۰۰۰ تومان» counts as well.
num? numberIn(String text) =>
    parseFaNum(RegExp(r'\d[\d.,٬]*').firstMatch(latinDigits(text))?.group(0)?.replaceAll(RegExp(r'[.,٬]+$'), '') ?? '');

class _NextAllowed extends StatefulWidget {
  const _NextAllowed({required this.at});

  final DateTime at;

  @override
  State<_NextAllowed> createState() => _NextAllowedState();
}

class _NextAllowedState extends State<_NextAllowed> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.at.difference(DateTime.now());
    if (left.isNegative) return const SizedBox.shrink();
    return Text('سیگار بعدی زودتر از ${faNum(left.inMinutes + 1)} دقیقه‌ی دیگر نه',
        style: AppTheme.f(13.5, weight: FontWeight.w500, color: context.gc.warn));
  }
}

class _CravingHelp extends StatefulWidget {
  const _CravingHelp({required this.tip});

  final Map<String, dynamic> tip;

  @override
  State<_CravingHelp> createState() => _CravingHelpState();
}

class _CravingHelpState extends State<_CravingHelp> {
  Timer? _t;
  int _left = 0;

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void _breathe() {
    final total = ((widget.tip['breath_sec'] as num?) ?? 60).toInt().clamp(20, 300);
    setState(() => _left = total);
    _t?.cancel();
    _t = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_left <= 1) {
        t.cancel();
        setState(() => _left = 0);
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final phase = _left == 0 ? '' : (_left % 10 < 4 ? 'دم ۴ ثانیه' : _left % 10 < 6 ? 'نگه دار' : 'بازدم آرام');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: gc.bgRaised,
        title: const Text('این هوس تا چند دقیقه‌ی دیگر رد می‌شود'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final s in (widget.tip['now_fa'] as List?) ?? const [])
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text('• $s', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text, height: 1.6)),
            ),
          if ('${widget.tip['why_fa'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${widget.tip['why_fa']}', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6)),
            ),
          const SizedBox(height: 12),
          if (_left > 0)
            Center(
              child: Column(children: [
                Text(faNum(_left), style: AppTheme.f(32, weight: FontWeight.w800, color: gc.info)),
                Text(phase, style: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary)),
              ]),
            )
          else
            PrimaryButton(label: 'تمرین تنفس', onTap: _breathe),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('ردش کردم 💪')),
        ],
      ),
    );
  }
}

// ---------------- other counters ----------------

class _CountersCard extends StatelessWidget {
  const _CountersCard();

  static const _items = [
    ('caffeine', 'قهوه / چای پررنگ / انرژی‌زا', PhosphorIconsRegular.coffee),
    ('sugar', 'شیرینی و نوشابه', PhosphorIconsRegular.cookie),
    ('fastfood', 'فست‌فود', PhosphorIconsRegular.hamburger),
    ('alcohol', 'نوشیدنی الکلی', PhosphorIconsRegular.wine),
  ];

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final day = _countedToday;
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('امروز', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text)),
        const SizedBox(height: 4),
        Text('هر چیزی که روی تمرین، خواب و رژیم اثر دارد؛ مربی همه را می‌بیند.',
            style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
        for (final it in _items)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Icon(it.$3, size: 20, color: gc.textSecondary),
              const SizedBox(width: 8),
              Expanded(child: Text(it.$2, style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text))),
              IconButton(
                onPressed: ((day[it.$1] as num?) ?? 0) > 0 ? () => coach.logHabit({it.$1: -1}) : null,
                icon: Icon(PhosphorIconsRegular.minusCircle, color: gc.textTertiary),
              ),
              SizedBox(
                width: 26,
                child: Text(faNum((day[it.$1] as num?) ?? 0), textAlign: TextAlign.center, style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text)),
              ),
              IconButton(onPressed: () => coach.logHabit({it.$1: 1}), icon: Icon(PhosphorIconsRegular.plusCircle, color: gc.accent)),
            ]),
          ),
      ]),
    );
  }
}

/// Sleep, stress and energy come from the daily check-in.
class _DayCard extends StatelessWidget {
  const _DayCard();

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final c = coach.checkin;
    // A short check-in holds only a part of these.
    final known = [
      for (final (key, label, unit) in const [
        ('sleepH', 'خواب', ' ساعت'),
        ('sleepQ', 'کیفیت', '/۵'),
        ('stress', 'استرس', '/۱۰'),
        ('energy', 'انرژی', '/۱۰'),
      ])
        if (c?[key] case final num v) '$label ${faNum(v)}$unit',
    ];
    return Pressable(
      onTap: () => showCheckinSheet(context),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const IconTile(LookSubject.sleep),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              c == null
                  ? 'خواب، استرس، انرژی و درد امروز هنوز ثبت نشده. برای چک‌این بزن.'
                  : known.isEmpty
                      ? 'چک‌این امروز ثبت شد.'
                      : known.join(' · '),
              style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text, height: 1.6),
            ),
          ),
          Icon(PhosphorIconsRegular.caretLeft, size: 16, color: gc.textTertiary, textDirection: TextDirection.ltr),
        ]),
      ),
    );
  }
}
