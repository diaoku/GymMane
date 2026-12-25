import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../models/progress_shot.dart';
import '../../models/workout.dart' show Routine;
import '../../services/fa_number.dart';
import '../../services/photo_upload.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../state/today_plan.dart' show sessionSlot, sessionsLeft;
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/glass.dart';
import '../../widgets/photo_source_sheet.dart';
import '../../widgets/ui_kit.dart';
import 'coach_page.dart';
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
        if (FirstPlanCard.shown) ...[FirstPlanCard(), const SizedBox(height: 12)] else if (!coach.hasKey && coach.loaded) ...[
          NoKeyNote(),
          const SizedBox(height: 12),
        ],
        CheckinCard.now(),
        GoalProposalCard(),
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
          action: 'همه‌ی هفته',
          onAction: () => openCoachPage('week'),
        ),
        if (day == null)
          SoftCard(
            child: Text(
                coach.week == null
                    ? 'هنوز برنامه‌ی هفته نداری؛ می‌توانی همین‌جا فقط برنامه‌ی امروز را بگیری.'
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
        if (coachRoutineToday() case final routine? when day != null) ...[
          const SizedBox(height: 10),
          PrimaryButton(
            label: fit.sessionParked ? 'ادامه‌ی تمرین' : 'شروع تمرین امروز',
            bg: gc.bgRaised2,
            fg: gc.text,
            onTap: () => fit.sessionParked ? fit.stepBackIntoSession() : fit.startRoutine(routine),
          ),
        ],
      ],
    );
  }
}

/// The app's routine of the coach session that is shown for today, or null when there is nothing to start.
Routine? coachRoutineToday() {
  final list = [
    for (final r in fit.routinesOn(todayDate()))
      if (isCoachRoutineId(r.id) && r.exerciseIds.isNotEmpty) r,
  ];
  Routine? of(String slot) => list.where((r) => r.id.endsWith('-$slot')).firstOrNull;
  return switch (coach.activeSlot) {
    'pm' => of('pm'),
    // The first of two sessions keeps the name 'single' when the evening one was added later.
    'am' => of('am') ?? of('single'),
    _ => list.firstOrNull,
  };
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

/// Older check-ins hold the Persian name of a pain area instead of its key. Unknown ones stay as they are.
String painKey(Object? area) =>
    painAreas.entries.where((e) => e.value == area).firstOrNull?.key ?? '$area';

/// The check-in in a sheet, from any page.
Future<void> showCheckinSheet(BuildContext context, {bool short = false}) => showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) {
        void close() {
          if (sheet.mounted) Navigator.of(sheet).pop();
        }

        return Directionality(
          textDirection: TextDirection.rtl,
          child: ListenableBuilder(
            listenable: coach,
            builder: (_, _) => AppSheet(children: [
              if (coach.error != null) CoachBanner(text: coach.error!, danger: true, onClose: coach.clearError),
              const SizedBox(height: 8),
              CheckinCard.now(short: short, open: true, onLater: short ? close : null, onDone: close),
            ]),
          ),
        );
      },
    );

/// Daily check-in: weight, photos, sleep, energy, stress, soreness, pain, gym and notes.
/// The [short] one asks for sleep, energy and pain only, and saves only what was touched.
class CheckinCard extends StatefulWidget {
  const CheckinCard({super.key, this.short = false, this.open, this.onLater, this.onDone});

  final bool short;

  /// Whether the form starts open. By default it does while there is no check-in today.
  final bool? open;
  final VoidCallback? onLater;

  /// After saving, before the coach adjusts the session.
  final VoidCallback? onDone;

  /// The card for the app's current day. It is made again when the day changes or a check-in arrives, so
  /// an empty form never stands in front of a saved check-in.
  static Widget now({bool short = false, bool? open, VoidCallback? onLater, VoidCallback? onDone}) => coach.loaded
      ? CheckinCard(
          key: ValueKey((coachDay, coach.checkedInToday)), short: short, open: open, onLater: onLater, onDone: onDone)
      : CoachWaiting(busy: coach.busy.contains('load'), onRetry: coach.load);

  @override
  State<CheckinCard> createState() => _CheckinCardState();
}

class _CheckinCardState extends State<CheckinCard> {
  late bool _open = widget.open ?? coach.checkin == null;
  late bool _short = widget.short;
  final Set<String> _touched = {};
  final _weight = TextEditingController();
  final _note = TextEditingController();
  double _sleepH = 7;
  int _sleepQ = 3;
  int _energy = 6;
  int _stress = 4;
  int _soreness = 3;
  final Map<String, int> _pain = {};
  final Map<String, String> _painNotes = {};
  bool _hurts = false;
  final _rhr = TextEditingController();
  final _hrv = TextEditingController();
  final _steps = TextEditingController();
  String? _gymId;

  /// Today's photos by pose, and those of the saved check-in.
  final Map<String, String> _shots = {};
  final List<String> _savedShots = [];
  bool _shooting = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  /// Puts the saved check-in into the form.
  void _fill() {
    final c = coach.checkin ?? const {};
    String text(Object? v) => v is num ? (v == v.roundToDouble() ? '${v.round()}' : '$v') : '';
    final last = fit.latestBodyweightKg;
    _weight.text = c['weight'] is num ? text(c['weight']) : (last == null ? '' : last.toStringAsFixed(1));
    _note.text = '${c['note'] ?? ''}';
    _sleepH = (c['sleepH'] as num?)?.toDouble() ?? 7;
    _sleepQ = (c['sleepQ'] as num?)?.toInt() ?? 3;
    _energy = (c['energy'] as num?)?.toInt() ?? 6;
    _stress = (c['stress'] as num?)?.toInt() ?? 4;
    _soreness = (c['soreness'] as num?)?.toInt() ?? 3;
    _rhr.text = text(c['rhr']);
    _hrv.text = text(c['hrv']);
    _steps.text = text(c['steps']);
    _pain.clear();
    _painNotes.clear();
    for (final p in (c['pain'] as List?) ?? const []) {
      if (p is! Map) continue;
      final area = painKey(p['area']);
      _pain[area] = (p['level'] as num?)?.round() ?? 5;
      if ('${p['note'] ?? ''}'.isNotEmpty) _painNotes[area] = '${p['note']}';
    }
    _hurts = _pain.isNotEmpty;
    _gymId = c['gymId'] as String? ??
        (coach.gyms.where((g) => g['id'] == fit.activePlaceId).firstOrNull ?? coach.gyms.firstOrNull)?['id'] as String?;
    _shots
      ..clear()
      ..addAll({...?fit.entryOn(todayDate())?.shots});
    _savedShots
      ..clear()
      ..addAll([for (final s in (c['shots'] as List?) ?? const []) '$s']);
    _touched.clear();
    _problem = null;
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

  void _set(String key, VoidCallback change) => setState(() {
        _touched.add(key);
        change();
      });

  Future<void> _shoot(String pose) async {
    final source = await pickPhotoSource(context);
    if (source == null || !mounted) return;
    setState(() => _shooting = true);
    try {
      final names = await pickOriginalPhotos('shot', source: source, many: false);
      if (names.isEmpty) return;
      // The timeline deletes the photo that is replaced.
      _savedShots.remove(fit.entryOn(todayDate())?.shot(pose));
      fit.attachSavedShot(todayDate(), pose, names.first);
      _shots[pose] = names.first;
      _touched.add('shots');
    } finally {
      if (mounted) setState(() => _shooting = false);
    }
  }

  /// The number in a field; null and a message when it is not one between [lo] and [hi].
  num? _number(TextEditingController c, String label, num lo, num hi) {
    if (c.text.trim().isEmpty) return null;
    final v = parseFaNum(c.text);
    if (v != null && v >= lo && v <= hi) return v;
    _problem ??= 'عدد «$label» درست نیست.';
    return null;
  }

  Future<void> _save() async {
    _problem = null;
    final all = <String, Object?>{
      'weight': _number(_weight, 'وزن', 25, 350),
      'sleepH': _sleepH,
      'sleepQ': _sleepQ,
      'energy': _energy,
      'stress': _stress,
      'soreness': _soreness,
      'rhr': _number(_rhr, 'ضربان استراحت', 25, 140),
      'hrv': _number(_hrv, 'HRV', 5, 300),
      'steps': _number(_steps, 'قدم دیروز', 0, 100000),
      'gymId': _gymId,
      'pain': [
        for (final e in _pain.entries) {'area': e.key, 'level': e.value, 'note': ?_painNotes[e.key]},
      ],
      'note': _note.text.trim(),
      'shots': {..._savedShots, ..._shots.values}.toList(),
    };
    if (_hurts && _pain.isEmpty) _problem ??= 'جای درد را هم انتخاب کن.';
    if (_problem != null) return setState(() {});
    // The server keeps one whole check-in per day, so what was saved before goes along.
    final before = coach.checkin ?? const {};
    final body = <String, Object?>{for (final k in all.keys) k: ?before[k]};
    for (final MapEntry(:key, :value) in all.entries) {
      if (widget.short && !_touched.contains(key)) continue;
      value == null ? body.remove(key) : body[key] = value;
    }
    // Saving makes this card again, so everything needed later is taken now.
    final note = _touched.contains('note') || !widget.short ? '${all['note']}' : '';
    final gym = _touched.contains('gymId') ? _gymId : null;
    final done = widget.onDone;
    if (!await coach.saveCheckin(body, weighed: _touched.contains('weight'))) return;
    if (gym != null && gym != fit.activePlaceId && fit.places.any((p) => p.id == gym)) fit.setActivePlace(gym);
    if (mounted) setState(() => _open = false);
    done?.call();
    if (!coach.hasKey || coach.aiBlocked != null) return;
    // The session that is still to come, not one that is done or was moved to another day.
    final slot = [for (final r in sessionsLeft) ?sessionSlot(r)].firstOrNull;
    final over = fit.movedOn(todayDate()) || fit.routinesOn(todayDate()).any((r) => sessionSlot(r) != null);
    if (slot != null || !over) await coach.adjustToday(note: note, forceSlot: slot);
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final done = coach.checkin != null;
    if (!_open) {
      return Pressable(
        onTap: () => setState(() {
          _fill();
          _open = true;
        }),
        child: SoftCard(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(done ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.clipboardText,
                color: done ? gc.sage : gc.ember),
            const SizedBox(width: 10),
            Expanded(
              child: Text(done ? ['چک‌این امروز ثبت شد', ..._summary()].join(' · ') : 'چک‌این امروز',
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
        if (_short) ..._shortForm(gc) else ..._fullForm(gc),
        if (_problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(_problem!, style: AppTheme.f(13, weight: FontWeight.w700, color: gc.danger)),
          ),
        const SizedBox(height: 14),
        CoachButton(label: _short ? 'ثبت' : 'ثبت و تنظیم برنامه‌ی امروز', busyKey: 'checkin', onTap: _save),
        if (_short)
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            LinkButton('بعداً', color: gc.textSecondary, onTap: widget.onLater ?? () => setState(() => _open = false)),
            LinkButton('بیشتر', onTap: () => setState(() {
              _short = false;
              _hurts = _pain.isNotEmpty;
            })),
          ]),
      ]),
    );
  }

  Widget _sleepSlider(GymColors gc) =>
      _slider(gc, 'sleepH', 'ساعت خواب', _sleepH, 3, 12, (v) => _sleepH = v, step: 0.5);

  Widget _energySlider(GymColors gc) => _slider(gc, 'energy', 'انرژی', _energy.toDouble(), 1, 10, (v) => _energy = v.round());

  List<Widget> _shortForm(GymColors gc) => [
        _sleepSlider(gc),
        _energySlider(gc),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text('جایی درد داری؟', style: AppTheme.f(13.5, weight: FontWeight.w700, color: gc.text))),
          for (final (label, yes) in const [('نه', false), ('بله', true)])
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Pill(
                label: label,
                bg: _hurts == yes ? gc.ember : gc.bgRaised2,
                fg: _hurts == yes ? gc.onEmber : gc.text,
                onTap: () => _set('pain', () {
                  _hurts = yes;
                  if (!yes) _pain.clear();
                }),
              ),
            ),
        ]),
        if (_hurts) ...[const SizedBox(height: 10), ..._painForm(gc)],
      ];

  List<Widget> _fullForm(GymColors gc) => [
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _field(gc, 'weight', _weight, 'وزن صبح (کیلو)', number: true)),
          const SizedBox(width: 10),
          Expanded(child: _gymPicker(gc)),
        ]),
        const SizedBox(height: 12),
        Text('عکس فرم بدن (اختیاری)', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final pose in kPoses)
            Pill(
              label: _shots.containsKey(pose) ? '✓ ${_pose(pose)}' : _pose(pose),
              icon: PhosphorIconsRegular.camera,
              bg: _shots.containsKey(pose) ? gc.sageSoft : gc.bgRaised2,
              fg: gc.text,
              onTap: _shooting ? () {} : () => _shoot(pose),
            ),
        ]),
        _sleepSlider(gc),
        _slider(gc, 'sleepQ', 'کیفیت خواب', _sleepQ.toDouble(), 1, 5, (v) => _sleepQ = v.round()),
        _energySlider(gc),
        _slider(gc, 'stress', 'استرس', _stress.toDouble(), 1, 10, (v) => _stress = v.round()),
        _slider(gc, 'soreness', 'کوفتگی عضلات', _soreness.toDouble(), 1, 10, (v) => _soreness = v.round()),
        const SizedBox(height: 10),
        Text('از ساعت یا گوشی (اختیاری)', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: _field(gc, 'rhr', _rhr, 'ضربان استراحت', number: true)),
          const SizedBox(width: 8),
          Expanded(child: _field(gc, 'hrv', _hrv, 'HRV', number: true)),
          const SizedBox(width: 8),
          Expanded(child: _field(gc, 'steps', _steps, 'قدم دیروز', number: true)),
        ]),
        const SizedBox(height: 8),
        Text('درد یا آسیب', style: AppTheme.f(12.5, weight: FontWeight.w700, color: gc.textSecondary)),
        const SizedBox(height: 6),
        ..._painForm(gc),
        const SizedBox(height: 10),
        _field(gc, 'note', _note, 'توضیح برای مربی (هر چیزی که مهمه)', lines: 3),
      ];

  List<Widget> _painForm(GymColors gc) => [
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final area in {...painAreas.keys, ..._pain.keys})
            Pill(
              label: _pain.containsKey(area)
                  ? '${painAreas[area] ?? area} ${faNum(_pain[area]!)}'
                  : painAreas[area] ?? area,
              bg: _pain.containsKey(area) ? gc.danger.withValues(alpha: 0.18) : gc.bgRaised2,
              fg: gc.text,
              fontSize: 12,
              onTap: () => _set('pain', () {
                final v = _pain[area];
                if (v == null) {
                  _pain[area] = 3;
                } else if (v >= 9) {
                  _pain.remove(area);
                } else {
                  _pain[area] = (v + 3).clamp(0, 9);
                }
                if (!_short) _hurts = _pain.isNotEmpty;
              }),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('هر بار لمس = شدت بیشتر (۳، ۶، ۹)، بار چهارم حذف',
              style: AppTheme.f(11, weight: FontWeight.w500, color: gc.textTertiary)),
        ),
      ];

  List<String> _summary() {
    final c = coach.checkin!;
    return [
      if (c['weight'] != null) '${faNum(c['weight'] as num)} کیلو',
      if (c['energy'] != null) 'انرژی ${faNum(c['energy'] as num)}',
      if (c['gymName'] != null) '${c['gymName']}',
    ];
  }

  String _pose(String p) => switch (p) { 'front' => 'جلو', 'side' => 'بغل', _ => 'پشت' };

  void _addPlace() {
    // From the sheet the page would open behind it.
    widget.onDone?.call();
    openCoachPage('gyms');
  }

  Widget _gymPicker(GymColors gc) {
    final gyms = coach.gyms;
    if (gyms.isEmpty) {
      return Pill(label: '+ جای تمرین', bg: gc.bgRaised2, fg: gc.text, onTap: _addPlace);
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
      onChanged: (v) => _set('gymId', () => _gymId = v),
    );
  }

  Widget _field(GymColors gc, String key, TextEditingController c, String label, {bool number = false, int lines = 1}) =>
      TextField(
        controller: c,
        onChanged: (_) => _touched.add(key),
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

  /// Whether the value counts: the short form does not save its starting values.
  bool _given(String key) => !widget.short || _touched.contains(key) || coach.checkin?[key] != null;

  Widget _slider(GymColors gc, String key, String label, double value, double min, double max, ValueChanged<double> onChanged,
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
              onChanged: (v) => _set(key, () => onChanged(v)),
            ),
          ),
          SizedBox(width: 34, child: Text(_given(key) ? faNum(value) : '—', style: AppTheme.f(13, weight: FontWeight.w800, color: gc.text))),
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
