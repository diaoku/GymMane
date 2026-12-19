import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../models/progress_shot.dart';
import '../../services/photo_upload.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/photo_source_sheet.dart';
import '../../widgets/ui_kit.dart';
import 'coach_screen.dart';
import 'coach_week.dart';

class CoachToday extends StatelessWidget {
  const CoachToday({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final today = coach.today;
    final day = (today?['day'] as Map<String, dynamic>?) ?? coach.plannedToday;
    final red = '${today?['red_flag'] ?? ''}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
      children: [
        if (!coach.hasKey && coach.loaded)
          const CoachBanner(text: 'اول از «بیشتر ← تنظیمات مربی» کلید API را وارد کنید.'),
        CheckinCard(),
        if (coach.readiness['score'] is num) ReadinessCard(),
        if (red.isNotEmpty) CoachBanner(text: red, danger: true),
        if (today != null && '${today['message_fa'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SoftCard(
              padding: const EdgeInsets.all(16),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(PhosphorIconsFill.chatTeardropText, color: gc.ember, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('${today['message_fa']}',
                      style: AppTheme.f(14, weight: FontWeight.w600, color: gc.text, height: 1.6)),
                ),
              ]),
            ),
          ),
        if (coach.doubleToday)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(children: [
              for (final sl in const [('am', 'جلسه‌ی صبح'), ('pm', 'جلسه‌ی عصر')])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Pill(
                    label: sl.$2,
                    bg: coach.activeSlot == sl.$1 ? gc.ember : gc.bgRaised2,
                    fg: coach.activeSlot == sl.$1 ? gc.onEmber : gc.text,
                    onTap: () => coach.pickSlot(sl.$1),
                  ),
                ),
            ]),
          )
        else
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Pill(
                label: '+ جلسه‌ی دوم امروز',
                bg: gc.bgRaised2,
                fg: gc.text,
                fontSize: 12,
                onTap: () async {
                  final note = await askCoachNote(context,
                      title: 'جلسه‌ی دوم امروز', hint: 'مثلاً: عصر ۴۵ دقیقه هوازی و اصلاحی / عصر پا');
                  if (note == null) return;
                  coach.pickSlot('pm');
                  await coach.adjustToday(note: 'جلسه‌ی دوم امروز (عصر). $note', forceSlot: 'pm');
                },
              ),
            ),
          ),
        CoachSection(
          day == null ? 'برنامه‌ی امروز' : 'برنامه‌ی امروز · ${day['title'] ?? ''}',
          action: day == null ? null : 'افزودن به روتین‌ها',
          onAction: () => _apply(context),
        ),
        if (day == null)
          SoftCard(
            child: Text(
                coach.week == null
                    ? 'هنوز برنامه‌ای ساخته نشده. از تب «هفته» برنامه‌ی هفتگی بسازید یا همین‌جا برنامه‌ی امروز را بگیرید.'
                    : 'برای امروز چیزی در برنامه نیست.',
                style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
          )
        else
          DayView(day: day),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('وقت کم دارم:', style: AppTheme.f(13, weight: FontWeight.w700, color: gc.textSecondary)),
            for (final m in const [20, 30, 45])
              Pill(
                label: '${faNum(m)} دقیقه',
                icon: PhosphorIconsRegular.timer,
                bg: gc.bgRaised2,
                fg: gc.text,
                fontSize: 12,
                onTap: () => coach.adjustToday(
                    note: 'امروز فقط $m دقیقه وقت دارم. جلسه را فشرده کن: فقط حرکات کلیدی با بیشترین اثر، سوپرست یا سیرکوئیت در صورت نیاز، و گرم کردن کوتاه.'),
              ),
          ]),
        ),
        CoachButton(
          label: today == null ? 'برنامه‌ی امروز را با حالم تنظیم کن' : 'دوباره تنظیم کن',
          busyKey: 'today',
          onTap: () async {
            final note = await askCoachNote(context,
                title: 'چیزی درباره‌ی امروز؟', hint: 'مثلاً: وقتم کمه، ۴۵ دقیقه دارم / شونه‌م گرفته');
            if (note == null) return;
            await coach.adjustToday(note: note);
          },
        ),
        if (day != null) ...[
          const SizedBox(height: 10),
          CoachButton(
            label: 'شروع تمرین امروز',
            busyKey: 'start',
            secondary: true,
            onTap: () {
              final r = coach.applyToRoutines(onlyToday: true);
              if (r != null) fit.goRoutines();
            },
          ),
        ],
      ],
    );
  }

  void _apply(BuildContext context) {
    final r = coach.applyToRoutines(onlyToday: true);
    final msg = r == null
        ? 'چیزی برای افزودن نبود.'
        : '${r.added} حرکت به روتین‌ها اضافه شد${r.missed.isEmpty ? '' : ' (پیدا نشد: ${r.missed.join('، ')})'}';
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg, textDirection: TextDirection.rtl)));
  }
}

const painAreas = {
  'neck': 'گردن',
  'shoulder_l': 'شانه چپ',
  'shoulder_r': 'شانه راست',
  'elbow': 'آرنج',
  'wrist': 'مچ دست',
  'upper_back': 'بالای کمر',
  'lower_back': 'پایین کمر',
  'hip': 'لگن',
  'knee_l': 'زانو چپ',
  'knee_r': 'زانو راست',
  'ankle': 'مچ پا',
  'other': 'جای دیگر',
};

/// Daily check-in: weight, photos, sleep, energy, stress, soreness, pain, gym and notes.
class CheckinCard extends StatefulWidget {
  const CheckinCard({super.key});

  @override
  State<CheckinCard> createState() => _CheckinCardState();
}

class _CheckinCardState extends State<CheckinCard> {
  bool _open = false;
  final _weight = TextEditingController();
  final _note = TextEditingController();
  double _sleepH = 7;
  int _sleepQ = 3;
  int _energy = 6;
  int _stress = 4;
  int _soreness = 3;
  final Map<String, int> _pain = {};
  final _rhr = TextEditingController();
  final _hrv = TextEditingController();
  final _steps = TextEditingController();
  String? _gymId;
  final Map<String, String> _shots = {};
  bool _shooting = false;

  @override
  void initState() {
    super.initState();
    final c = coach.checkin;
    _open = c == null;
    if (c != null) {
      _weight.text = '${c['weight'] ?? ''}';
      _note.text = '${c['note'] ?? ''}';
      _sleepH = (c['sleepH'] as num?)?.toDouble() ?? _sleepH;
      _sleepQ = (c['sleepQ'] as num?)?.toInt() ?? _sleepQ;
      _energy = (c['energy'] as num?)?.toInt() ?? _energy;
      _stress = (c['stress'] as num?)?.toInt() ?? _stress;
      _soreness = (c['soreness'] as num?)?.toInt() ?? _soreness;
      _gymId = c['gymId'] as String?;
      if (c['rhr'] != null) _rhr.text = '${c['rhr']}';
      if (c['hrv'] != null) _hrv.text = '${c['hrv']}';
      if (c['steps'] != null) _steps.text = '${c['steps']}';
      for (final p in (c['pain'] as List?) ?? const []) {
        if (p is Map) _pain['${p['area']}'] = (p['level'] as num?)?.toInt() ?? 5;
      }
    } else {
      final w = fit.latestBodyweightKg;
      if (w != null) _weight.text = w.toStringAsFixed(1);
    }
    _gymId ??= coach.gyms.isEmpty ? null : coach.gyms.first['id'] as String?;
  }

  @override
  void dispose() {
    _weight.dispose();
    _note.dispose();
    _rhr.dispose();
    _hrv.dispose();
    _steps.dispose();
    super.dispose();
  }

  Future<void> _shoot(String pose) async {
    final source = await pickPhotoSource(context);
    if (source == null) return;
    setState(() => _shooting = true);
    try {
      final names = await pickOriginalPhotos('shot', source: source, many: false);
      if (names.isEmpty) return;
      fit.attachSavedShot(DateTime.now(), pose, names.first);
      _shots[pose] = names.first;
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  Future<void> _save() async {
    final weight = double.tryParse(_weight.text.replaceAll('٫', '.').replaceAll(',', '.'));
    await coach.saveCheckin({
      'weight': ?weight,
      'sleepH': _sleepH,
      'sleepQ': _sleepQ,
      'energy': _energy,
      'stress': _stress,
      'soreness': _soreness,
      'rhr': ?num.tryParse(_rhr.text.trim()),
      'hrv': ?num.tryParse(_hrv.text.trim()),
      'steps': ?num.tryParse(_steps.text.trim()),
      'gymId': ?_gymId,
      'pain': [for (final e in _pain.entries) {'area': painAreas[e.key] ?? e.key, 'level': e.value}],
      'note': _note.text.trim(),
      'shots': _shots.values.toList(),
    });
    if (coach.error == null) {
      setState(() => _open = false);
      await coach.adjustToday(note: _note.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final done = coach.checkin != null;
    if (!_open) {
      return Pressable(
        onTap: () => setState(() => _open = true),
        child: SoftCard(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(done ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.clipboardText,
                color: done ? gc.sage : gc.ember),
            const SizedBox(width: 10),
            Expanded(
              child: Text(done ? 'چک‌این امروز ثبت شد · ${_summary()}' : 'چک‌این امروز',
                  style: AppTheme.f(14, weight: FontWeight.w700, color: gc.text)),
            ),
            Icon(PhosphorIconsRegular.pencilSimple, size: 16, color: gc.textSecondary),
          ]),
        ),
      );
    }
    return SoftCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('چک‌این امروز', style: AppTheme.f(17, weight: FontWeight.w800, color: gc.text)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _field(gc, _weight, 'وزن صبح (کیلو)', number: true)),
          const SizedBox(width: 10),
          Expanded(child: _gymPicker(gc)),
        ]),
        const SizedBox(height: 12),
        Text('عکس فرم بدن (اختیاری)', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary)),
        const SizedBox(height: 6),
        Row(children: [
          for (final pose in kPoses)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Pill(
                label: _shots.containsKey(pose) ? '✓ ${_pose(pose)}' : _pose(pose),
                icon: PhosphorIconsRegular.camera,
                bg: _shots.containsKey(pose) ? gc.sageSoft : gc.bgRaised2,
                fg: gc.text,
                onTap: _shooting ? () {} : () => _shoot(pose),
              ),
            ),
        ]),
        _slider(gc, 'ساعت خواب', _sleepH, 3, 12, (v) => setState(() => _sleepH = v), step: 0.5),
        _slider(gc, 'کیفیت خواب', _sleepQ.toDouble(), 1, 5, (v) => setState(() => _sleepQ = v.round())),
        _slider(gc, 'انرژی', _energy.toDouble(), 1, 10, (v) => setState(() => _energy = v.round())),
        _slider(gc, 'استرس', _stress.toDouble(), 1, 10, (v) => setState(() => _stress = v.round())),
        _slider(gc, 'کوفتگی عضلات', _soreness.toDouble(), 1, 10, (v) => setState(() => _soreness = v.round())),
        const SizedBox(height: 10),
        Text('از ساعت یا گوشی (اختیاری)', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _field(gc, _rhr, 'ضربان استراحت', number: true)),
          const SizedBox(width: 8),
          Expanded(child: _field(gc, _hrv, 'HRV', number: true)),
          const SizedBox(width: 8),
          Expanded(child: _field(gc, _steps, 'قدم دیروز', number: true)),
        ]),
        const SizedBox(height: 8),
        Text('درد یا آسیب', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in painAreas.entries)
            Pill(
              label: _pain.containsKey(e.key) ? '${e.value} ${faNum(_pain[e.key]!)}' : e.value,
              bg: _pain.containsKey(e.key) ? gc.danger.withValues(alpha: 0.18) : gc.bgRaised2,
              fg: gc.text,
              fontSize: 12,
              onTap: () => setState(() {
                final v = _pain[e.key];
                if (v == null) {
                  _pain[e.key] = 3;
                } else if (v >= 9) {
                  _pain.remove(e.key);
                } else {
                  _pain[e.key] = v + 3;
                }
              }),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('هر بار لمس = شدت بیشتر (۳، ۶، ۹)، بار چهارم حذف',
              style: AppTheme.f(11, weight: FontWeight.w500, color: gc.textTertiary)),
        ),
        const SizedBox(height: 10),
        _field(gc, _note, 'توضیح برای مربی (هر چیزی که مهمه)', lines: 3),
        const SizedBox(height: 14),
        CoachButton(label: 'ثبت و تنظیم برنامه‌ی امروز', busyKey: 'checkin', onTap: _save),
      ]),
    );
  }

  String _summary() {
    final c = coach.checkin!;
    return [
      if (c['weight'] != null) '${faNum(c['weight'] as num)} کیلو',
      if (c['energy'] != null) 'انرژی ${faNum(c['energy'] as num)}',
      if (c['gymName'] != null) '${c['gymName']}',
    ].join(' · ');
  }

  String _pose(String p) => switch (p) { 'front' => 'جلو', 'side' => 'بغل', _ => 'پشت' };

  Widget _gymPicker(GymColors gc) {
    final gyms = coach.gyms;
    if (gyms.isEmpty) {
      return Text('باشگاه: از «بیشتر ← باشگاه‌ها» اضافه کنید',
          style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textTertiary));
    }
    return DropdownButtonFormField<String>(
      initialValue: gyms.any((g) => g['id'] == _gymId) ? _gymId : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'باشگاه امروز',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        isDense: true,
      ),
      items: [for (final g in gyms) DropdownMenuItem(value: g['id'] as String, child: Text('${g['name']}'))],
      onChanged: (v) => setState(() => _gymId = v),
    );
  }

  Widget _field(GymColors gc, TextEditingController c, String label, {bool number = false, int lines = 1}) => TextField(
        controller: c,
        minLines: lines,
        maxLines: lines,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.multiline,
        style: AppTheme.f(14, weight: FontWeight.w600, color: gc.text),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );

  Widget _slider(GymColors gc, String label, double value, double min, double max, ValueChanged<double> onChanged,
          {double step = 1}) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          SizedBox(width: 92, child: Text(label, style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary))),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: ((max - min) / step).round(),
              activeColor: gc.ember,
              onChanged: onChanged,
            ),
          ),
          SizedBox(width: 34, child: Text(faNum(value), style: AppTheme.f(13, weight: FontWeight.w800, color: gc.text))),
        ]),
      );
}

/// Readiness 0-100 from sleep, energy, stress, soreness, pain, resting heart rate, HRV and recent load.
class ReadinessCard extends StatelessWidget {
  const ReadinessCard({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final r = coach.readiness;
    final score = (r['score'] as num).round();
    final color = score >= 75 ? gc.sage : score >= 50 ? gc.brass : gc.danger;
    final why = [for (final w in (r['why'] as List?) ?? const []) '$w'];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(alignment: Alignment.center, children: [
              CircularProgressIndicator(value: score / 100, strokeWidth: 6, color: color, backgroundColor: gc.bgRaised2),
              Text(faNum(score), style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text)),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  score >= 75
                      ? 'آمادگی بالا؛ روز خوبی برای فشار آوردن'
                      : score >= 50
                          ? 'آمادگی معمولی؛ طبق برنامه'
                          : 'آمادگی پایین؛ امروز سبک‌تر',
                  style: AppTheme.f(14, weight: FontWeight.w800, color: gc.text)),
              if (why.isNotEmpty)
                Text(why.join('، '), style: AppTheme.f(12, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
            ]),
          ),
        ]),
      ),
    );
  }
}
