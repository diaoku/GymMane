import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'coach_screen.dart';

class CoachWeek extends StatelessWidget {
  const CoachWeek({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final week = coach.week;
    final days = [for (final d in (week?['days'] as List?) ?? const []) if (d is Map<String, dynamic>) d]
      ..sort((a, b) => _order(a['weekday']).compareTo(_order(b['weekday'])));
    final n = week?['nutrition'] as Map<String, dynamic>?;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        BlockCard(),
        if (coach.stalled.isNotEmpty) StallCard(),
        const SizedBox(height: 12),
        if (week == null)
          SoftCard(
            child: Text(
                'مربی با توجه به تمرین‌های ثبت‌شده، اهداف، آسیب‌ها، باشگاه‌ها و هر چیزی که در حافظه‌اش هست، برنامه‌ی ۷ روز آینده را می‌سازد.',
                style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.7)),
          )
        else ...[
          if ('${week['red_flag'] ?? ''}'.isNotEmpty) CoachBanner(text: '${week['red_flag']}', danger: true),
          SoftCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('خلاصه‌ی هفته', style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text))),
                if (week['deload'] == true)
                  Pill(label: 'هفته‌ی دیلود', bg: gc.sageSoft, fg: gc.text, onTap: () {}, fontSize: 11.5),
              ]),
              const SizedBox(height: 8),
              Text('${week['summary_fa'] ?? ''}', style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.text, height: 1.7)),
              if ('${week['focus_fa'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('تمرکز: ${week['focus_fa']}',
                    style: AppTheme.f(13, weight: FontWeight.w700, color: gc.ember, height: 1.6)),
              ],
            ]),
          ),
          if (week['review'] is Map) ReviewNote(review: week['review'] as Map),
          if (n != null) ...[
            const CoachSection('هدف تغذیه‌ی روزانه'),
            MacroRow(kcal: n['kcal'], protein: n['protein_g'], carbs: n['carbs_g'], fat: n['fat_g'], water: n['water_l']),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () {
                  int v(Object? x, int d) => x is num && x > 0 ? x.round() : d;
                  final g = fit.activeGoals;
                  fit.setNutritionGoals(g.copyWith(
                    kcal: v(n['kcal'], g.kcal),
                    protein: v(n['protein_g'], g.protein),
                    carbs: v(n['carbs_g'], g.carbs),
                    fat: v(n['fat_g'], g.fat),
                    waterMl: n['water_l'] is num && (n['water_l'] as num) > 0 ? ((n['water_l'] as num) * 1000).round() : g.waterMl,
                  ));
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
                      content: Text('هدف‌های کالری، ماکرو و آب اپ به‌روز شد.', textDirection: TextDirection.rtl)));
                },
                child: Text('اعمال این هدف‌ها به بخش تغذیه‌ی اپ', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.ember)),
              ),
            ),
            if ('${n['notes_fa'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${n['notes_fa']}', style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
              ),
          ],
          CoachSection('روزهای هفته', action: 'افزودن همه به روتین‌ها', onAction: () {
            final r = coach.applyToRoutines();
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                content: Text(
                    r == null ? 'چیزی برای افزودن نبود.' : '${r.routines} روتین با ${r.added} حرکت ساخته و زمان‌بندی شد.',
                    textDirection: TextDirection.rtl)));
          }),
          for (final d in days) _DayCard(day: d),
        ],
        const SizedBox(height: 14),
        CoachButton(
          label: week == null ? 'برنامه‌ی هفته را بساز' : 'برنامه‌ی هفته‌ی جدید',
          busyKey: 'week',
          onTap: () async {
            final note = await askCoachNote(context,
                title: 'برای این هفته چیزی بگم؟', hint: 'مثلاً: پنجشنبه نمیام / این هفته روی سینه بیشتر کار کنیم');
            if (note == null) return;
            await coach.newWeek(note: note);
          },
        ),
      ],
    );
  }

  /// Saturday first, the Iranian week.
  static int _order(Object? weekday) {
    final w = (weekday as num?)?.toInt() ?? 0;
    return (w + 1) % 7;
  }
}

class _DayCard extends StatefulWidget {
  const _DayCard({required this.day});

  final Map<String, dynamic> day;

  @override
  State<_DayCard> createState() => _DayCardState();
}

class _DayCardState extends State<_DayCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final d = widget.day;
    final isToday = d['weekday'] == DateTime.now().weekday;
    final type = switch (d['type']) {
      'strength' => 'قدرتی',
      'cardio' => 'هوازی',
      'corrective' => 'اصلاحی',
      'mixed' => 'ترکیبی',
      _ => 'استراحت',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        borderColor: isToday ? gc.ember : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Pressable(
            onTap: () => setState(() => _open = !_open),
            child: Row(children: [
              Text(weekdayFa[d['weekday']] ?? '', style: AppTheme.f(15, weight: FontWeight.w800, color: gc.text)),
              const SizedBox(width: 8),
              Pill(label: type, bg: gc.bgRaised2, fg: gc.textSecondary, onTap: () => setState(() => _open = !_open), fontSize: 11),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${d['title'] ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(13, weight: FontWeight.w600, color: gc.textSecondary)),
              ),
              if ((d['duration_min'] as num? ?? 0) > 0)
                Text('${faNum(d['duration_min'] as num)} دقیقه', style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textTertiary)),
              Icon(_open ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown, size: 16, color: gc.textSecondary),
            ]),
          ),
          if (_open) ...[const SizedBox(height: 10), DayView(day: d)],
        ]),
      ),
    );
  }
}

/// Full content of one training day: warm-up, exercises with every set, cardio, cool-down.
class DayView extends StatelessWidget {
  const DayView({super.key, required this.day});

  final Map<String, dynamic> day;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final exercises = [for (final e in (day['exercises'] as List?) ?? const []) if (e is Map<String, dynamic>) e];
    final cardio = [for (final c in (day['cardio'] as List?) ?? const []) if (c is Map<String, dynamic>) c];
    Text small(String s, {Color? color}) =>
        Text(s, style: AppTheme.f(12.5, weight: FontWeight.w500, color: color ?? gc.textSecondary, height: 1.6));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if ('${day['warmup_fa'] ?? ''}'.isNotEmpty) small('گرم کردن: ${day['warmup_fa']}'),
      for (final e in exercises) ExerciseTile(e: e),
      for (final c in cardio)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(14)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(PhosphorIconsRegular.heartbeat, color: gc.danger, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${c['name_fa'] ?? c['name']} · ${faNum(c['minutes'] as num? ?? 0)} دقیقه'
                    '${((c['km'] as num?) ?? 0) > 0 ? ' · ${faNum(c['km'] as num)} کیلومتر' : ''}',
                    style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
                if ('${c['intensity_fa'] ?? ''}'.isNotEmpty) small('${c['intensity_fa']}'),
                if (((c['hr_zone'] as num?) ?? 0) > 0) small('زون ضربان ${faNum(c['hr_zone'] as num)}'),
                if ('${c['intervals_fa'] ?? ''}'.isNotEmpty) small('${c['intervals_fa']}'),
              ]),
            ),
          ]),
        ),
      if ('${day['cooldown_fa'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: small('سرد کردن: ${day['cooldown_fa']}')),
      if ('${day['notes_fa'] ?? ''}'.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 6), child: small('${day['notes_fa']}', color: gc.ember)),
    ]);
  }
}

class ExerciseTile extends StatelessWidget {
  const ExerciseTile({super.key, required this.e});

  final Map<String, dynamic> e;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final sets = [for (final s in (e['sets'] as List?) ?? const []) if (s is Map) s];
    final cat = switch (e['category']) {
      'corrective' => ('اصلاحی', gc.sage),
      'mobility' => ('تحرک‌پذیری', gc.sage),
      'core' => ('میان‌تنه', gc.info),
      'cardio' => ('هوازی', gc.danger),
      _ => (null, gc.ember),
    };
    String setText(Map s) {
      final reps = (s['reps'] as num?) ?? 0;
      final max = (s['reps_max'] as num?) ?? 0;
      final w = (s['weight_kg'] as num?) ?? 0;
      final sec = (s['sec'] as num?) ?? 0;
      final rpe = (s['rpe'] as num?) ?? 0;
      final kind = switch (s['kind']) { 'warmup' => 'گرم · ', 'drop' => 'دراپ · ', 'failure' => 'تا ناتوانی · ', _ => '' };
      final r = sec > 0 ? '${faNum(sec)} ثانیه' : (max > reps ? '${faNum(reps)}-${faNum(max)}' : faNum(reps));
      return '$kind$r${w > 0 ? ' × ${faNum(w)}kg' : ''}${rpe > 0 ? ' @${faNum(rpe)}' : ''}';
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 4, height: 18, decoration: BoxDecoration(color: cat.$2, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${e['name_fa'] ?? ''}'.isEmpty ? '${e['name']}' : '${e['name_fa']}',
                style: AppTheme.f(14, weight: FontWeight.w800, color: gc.text)),
          ),
          if (cat.$1 != null) Text(cat.$1!, style: AppTheme.f(11, weight: FontWeight.w700, color: cat.$2)),
        ]),
        Ltr(child: Text('${e['name']}', style: AppTheme.f(11, weight: FontWeight.w500, color: gc.textTertiary))),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final s in sets)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: gc.bgRaised, borderRadius: BorderRadius.circular(100)),
              child: Text(setText(s), style: AppTheme.f(12, weight: FontWeight.w700, color: gc.text)),
            ),
        ]),
        if (((e['rest_sec'] as num?) ?? 0) > 0 || '${e['tempo'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              [
                if (((e['rest_sec'] as num?) ?? 0) > 0) 'استراحت ${faNum(e['rest_sec'] as num)} ثانیه',
                if ('${e['tempo'] ?? ''}'.isNotEmpty) 'تمپو ${e['tempo']}',
              ].join(' · '),
              style: AppTheme.f(12, weight: FontWeight.w600, color: gc.textSecondary),
            ),
          ),
        if ('${e['cue_fa'] ?? ''}'.isNotEmpty)
          Text('${e['cue_fa']}', style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
        if ('${e['how_fa'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('اجرا: ${e['how_fa']}', style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
          ),
        if ('${e['mistakes_fa'] ?? ''}'.isNotEmpty)
          Text('اشتباه رایج: ${e['mistakes_fa']}', style: AppTheme.f(12, weight: FontWeight.w500, color: gc.brass, height: 1.6)),
        if ('${e['alt'] ?? ''}'.isNotEmpty)
          Text('جایگزین: ${e['alt']}', style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary)),
      ]),
    );
  }
}

class MacroRow extends StatelessWidget {
  const MacroRow({super.key, this.kcal, this.protein, this.carbs, this.fat, this.water});

  final Object? kcal;
  final Object? protein;
  final Object? carbs;
  final Object? fat;
  final Object? water;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    Widget cell(String label, Object? v, String unit, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            margin: const EdgeInsetsDirectional.only(end: 6),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              Text(v is num ? faNum(v) : '-', style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text)),
              Text('$label $unit', style: AppTheme.f(10.5, weight: FontWeight.w600, color: gc.textSecondary)),
            ]),
          ),
        );
    return Row(children: [
      cell('کالری', kcal, '', gc.ember),
      cell('پروتئین', protein, 'g', gc.danger),
      cell('کربو', carbs, 'g', gc.brass),
      cell('چربی', fat, 'g', gc.info),
      if (water != null) cell('آب', water, 'L', gc.sage),
    ]);
  }
}

/// What the second model said about a plan.
class ReviewNote extends StatelessWidget {
  const ReviewNote({super.key, required this.review});

  final Map review;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final fixed = review['fixed'] == true;
    final issues = [for (final i in (review['issues_fa'] as List?) ?? const []) '$i'];
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SoftCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(fixed ? PhosphorIconsFill.wrench : PhosphorIconsFill.sealCheck, size: 18, color: fixed ? gc.brass : gc.sage),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  fixed ? 'بازبین ایراد گرفت و برنامه اصلاح شد' : 'تایید شده توسط مدل بازبین',
                  style: AppTheme.f(13.5, weight: FontWeight.w800, color: gc.text)),
            ),
            if (review['score'] is num)
              Text('${faNum(review['score'] as num)}/۱۰', style: AppTheme.f(13, weight: FontWeight.w800, color: gc.ember)),
          ]),
          for (final i in issues)
            Text('• $i', style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
        ]),
      ),
    );
  }
}

/// The multi-week block: where we are, this week's targets, and the whole block on tap.
class BlockCard extends StatefulWidget {
  const BlockCard({super.key});

  @override
  State<BlockCard> createState() => _BlockCardState();
}

class _BlockCardState extends State<BlockCard> {
  bool _open = false;

  Future<void> _create() async {
    final weeks = await showDialog<int>(
      context: context,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: SimpleDialog(
          title: const Text('طول بلوک تمرینی'),
          children: [
            for (final w in const [4, 6, 8, 10, 12])
              SimpleDialogOption(onPressed: () => Navigator.of(d).pop(w), child: Text('${faNum(w)} هفته')),
          ],
        ),
      ),
    );
    if (weeks == null || !mounted) return;
    final note = await askCoachNote(context, title: 'هدف این بلوک؟', hint: 'مثلاً: قدرت اسکات و پرس، و کاهش چربی شکم');
    if (note == null) return;
    await coach.newBlock(weeks: weeks, note: note);
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final b = coach.plans['block'] as Map<String, dynamic>?;
    final w = coach.blockWeek;
    if (b == null || w == null) {
      return Pressable(
        onTap: coach.busy.contains('block') ? () {} : _create,
        child: SoftCard(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(PhosphorIconsRegular.stairs, color: gc.ember),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  coach.busy.contains('block')
                      ? 'در حال طراحی بلوک…'
                      : b == null
                          ? 'ساخت برنامه‌ی چندهفته‌ای (۴ تا ۱۲ هفته، با دیلود و هفته‌ی تست)'
                          : 'بلوک قبلی تمام شد؛ بلوک جدید بسازید',
                  style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text)),
            ),
          ]),
        ),
      );
    }
    final weeks = [for (final x in (b['weeks'] as List?) ?? const []) if (x is Map) x];
    final now = weeks.where((x) => x['week'] == w).firstOrNull;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Pressable(
          onTap: () => setState(() => _open = !_open),
          child: Row(children: [
            Icon(PhosphorIconsFill.stairs, color: gc.ember, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${b['name_fa']} · هفته‌ی ${faNum(w)} از ${faNum(weeks.length)}',
                  style: AppTheme.f(14.5, weight: FontWeight.w800, color: gc.text)),
            ),
            if (now?['deload'] == true) Pill(label: 'دیلود', bg: gc.sageSoft, fg: gc.text, onTap: () {}, fontSize: 11),
            if (now?['test'] == true) Pill(label: 'هفته‌ی تست', bg: gc.ember, fg: gc.onEmber, onTap: () {}, fontSize: 11),
            Icon(_open ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown, size: 16, color: gc.textSecondary),
          ]),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: w / weeks.length, minHeight: 6, color: gc.ember, backgroundColor: gc.bgRaised2),
        ),
        if (now != null) ...[
          const SizedBox(height: 8),
          _line(gc, 'تمرکز', now['focus_fa']),
          _line(gc, 'حجم', now['volume_fa']),
          _line(gc, 'شدت', now['intensity_fa']),
          for (final k in (now['key_lifts'] as List?) ?? const [])
            if (k is Map) _line(gc, '${k['name_fa'] ?? k['name']}', k['target_fa']),
        ],
        if (_open) ...[
          const Divider(height: 20),
          _line(gc, 'هدف', b['goal_fa']),
          for (final x in weeks)
            _line(gc, 'هفته‌ی ${faNum((x['week'] as num?) ?? 0)}${x['deload'] == true ? ' (دیلود)' : ''}${x['test'] == true ? ' (تست)' : ''}',
                x['focus_fa']),
          for (final t in (b['tests_fa'] as List?) ?? const []) _line(gc, 'تست', t),
          _line(gc, 'تغذیه', b['nutrition_fa']),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _create,
            child: Text('بلوک جدید', style: AppTheme.f(13, weight: FontWeight.w700, color: gc.ember)),
          ),
        ],
      ]),
    );
  }

  Widget _line(GymColors gc, String label, Object? v) => '${v ?? ''}'.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$label: ', style: AppTheme.f(12.5, weight: FontWeight.w800, color: gc.text)),
            TextSpan(text: '$v', style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary)),
          ]), style: const TextStyle(height: 1.6)),
        );
}

/// Lifts whose best estimated 1RM has not improved for three weeks or more.
class StallCard extends StatelessWidget {
  const StallCard({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        borderColor: gc.brass,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(PhosphorIconsFill.trendDown, color: gc.brass, size: 20),
            const SizedBox(width: 8),
            Text('پیشرفت متوقف شده', style: AppTheme.f(14.5, weight: FontWeight.w800, color: gc.text)),
          ]),
          const SizedBox(height: 6),
          for (final x in coach.stalled)
            Text(
                '• ${x['name']}: بهترین ${faNum((x['best'] as num?) ?? 0)} کیلو (۱RM تخمینی)، ${faNum((x['weeks'] as num?) ?? 0)} هفته بدون رکورد جدید',
                style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
          const SizedBox(height: 6),
          Text('مربی در برنامه‌ی هفته‌ی بعد برای هر کدام واریاسیون، رنج تکرار یا دیلود جدید می‌گذارد.',
              style: AppTheme.f(12, weight: FontWeight.w600, color: gc.ember, height: 1.6)),
        ]),
      ),
    );
  }
}
