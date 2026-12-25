import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/page_bits.dart';
import '../l10n/jalali.dart' show faDigits, Jalali;
import '../l10n/l10n.dart';
import '../models/workout.dart';
import '../services/server/server_link.dart';
import '../state/coach_state.dart';
import '../state/fit_state.dart';
import '../state/today_plan.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/day_off_sheet.dart';
import '../widgets/glass.dart';
import '../widgets/set_kind.dart' show setKindLabel;
import '../widgets/ui_kit.dart';
import 'coach/coach_page.dart';
import 'coach/coach_screen.dart' show CoachBanner, askCoachNote, faNum, weekdayFa;
import 'coach/coach_today.dart' show ReadinessCard, showCheckinSheet;
import 'home_screen.dart' show showWeeklyGoalSheet;
import 'progress_screen.dart' show showDaySheet;
import 'today_screen.dart' show StatColumns, showMoveSheet;

/// «تمرین»: the next seven days, the chosen session with every exercise, and the way to everything else
/// about training. It reads the app's own plan, so it works without the coach and without internet.
class TrainingScreen extends StatefulWidget {
  const TrainingScreen({super.key});

  @override
  State<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends State<TrainingScreen> {
  /// Days from today.
  int get _ahead => switch (fit.trainingView) {
        final view? => daysBetween(todayDate(), view.day).clamp(0, 6),
        null => 0,
      };
  String? get _picked => fit.trainingView?.routine;
  Set<int> get _open => fit.trainingView?.open ?? const {};

  @override
  void initState() {
    super.initState();
    if (ServerLink.instance.online) unawaited(coach.refresh());
  }

  void _show({int? ahead, String? routine, Set<int> open = const {}}) => setState(() =>
      fit.trainingView = (day: shiftDays(todayDate(), ahead ?? _ahead), routine: routine, open: open));

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: Listenable.merge([fit, coach, ServerLink.instance]),
            builder: (context, _) {
              final day = shiftDays(todayDate(), _ahead);
              final sessions = [for (final r in fit.routinesOn(day)) if (r.exerciseIds.isNotEmpty) r];
              final next = _ahead == 0 ? sessionsLeft.firstOrNull : null;
              final r = sessions.where((r) => r.id == _picked).firstOrNull ??
                  sessions.where((r) => r.id == next?.id).firstOrNull ??
                  sessions.firstOrNull;
              final part = r == null ? '' : sessionPart(r);
              return ListView(
                key: const PageStorageKey('training'),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
                children: [
                  PageTitle(r == null ? 'تمرین' : sessionTitle(r),
                      subtitle: part.isEmpty ? t.longDate(day) : '${t.longDate(day)}، $part'),
                  const SyncSign(),
                  if (coach.busy.contains('today'))
                    const _Busy('مربی دارد تمرین امروز را آماده می‌کند…')
                  else if (coach.error != null && ServerLink.instance.online)
                    CoachBanner(text: coach.error!, danger: true, onClose: coach.clearError),
                  const SizedBox(height: 16),
                  _DayStrip(selected: _ahead, onPick: (i) => _show(ahead: i)),
                  if (sessions.length > 1) ...[
                    const SizedBox(height: 12),
                    _SessionPicker(sessions, r!.id, (id) => _show(routine: id)),
                  ],
                  const SizedBox(height: 12),
                  if (r == null) ..._empty(day) else ..._session(context, r, day),
                  ..._more(context),
                ],
              );
            },
          ),
        ),
      );

  // ---------- a day without a session ----------

  List<Widget> _empty(DateTime day) {
    final plan = _ahead == 0 && FirstPlanCard.shown;
    if (plan) return [FirstPlanCard()];
    final advice = _ahead == 0 ? coach.restAdvice : null;
    final planned = fit.nextPlannedAfter(shiftDays(todayDate(), -1)) != null || coach.week != null;
    return [
      SoftCard(
        borderColor: Colors.transparent,
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Icon(planned ? PhosphorIconsRegular.bed : PhosphorIconsRegular.barbell,
              size: 22, color: context.gc.textSecondary, textDirection: TextDirection.ltr),
          const SizedBox(width: 12),
          Expanded(
            child: Text(planned ? 'این روز استراحت است.' : 'هنوز برنامه‌ای نداری. از «روتین‌ها» یکی بساز یا از مربی بخواه.',
                style: AppTheme.f(15, weight: FontWeight.w400, color: context.gc.text, height: 1.7)),
          ),
        ]),
      ),
      if (advice != null && advice.isNotEmpty) ...[const SizedBox(height: 12), _Words('مربی', advice)],
    ];
  }

  // ---------- the chosen session ----------

  List<Widget> _session(BuildContext context, Routine r, DateTime day) {
    final gc = context.gc;
    final today = _ahead == 0;
    final own = !isCoachRoutineId(r.id);
    final live = fit.sessionOpen;
    final off = today ? fit.dayOffOn(day) : null;
    final left = today && !fit.isCheckedIn(day) && fit.pendingRoutinesOn(day).any((x) => x.id == r.id);
    final about = coach.sessionDay(r.id);
    final message = today ? '${(coach.todaySessions[sessionSlot(r)] as Map?)?['message_fa'] ?? ''}'.trim() : '';
    final lines = planLines(r);
    return [
      SoftCard(
        borderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: StatColumns(sessionStats(r)),
      ),
      if (live && (fit.session?.routineId == r.id || today)) ...[
        const SizedBox(height: 12),
        PrimaryButton(label: 'ادامه‌ی تمرین', onTap: fit.stepBackIntoSession),
      ] else if (left && off != null) ...[
        const SizedBox(height: 12),
        _Words('امروز: ${dayOffLabel(off)}', 'امروز تمرین نداری.'),
        const SizedBox(height: 8),
        PrimaryButton(
            label: 'نظرم عوض شد', bg: gc.bgRaised2, fg: gc.accent, onTap: () => fit.setDayOff(todayDate(), null)),
      ] else if (left) ...[
        const SizedBox(height: 12),
        PrimaryButton(label: 'شروع تمرین', onTap: () => fit.startRoutine(r)),
      ] else if (today) ...[
        const SizedBox(height: 12),
        PrimaryButton(
            // Marked without a log there is nothing to see, only the mark to take back.
            label: fit.sessionsOn(day).isEmpty ? 'انجام شد، تغییر' : 'انجام شد، دیدن تمرین',
            bg: gc.bgRaised2,
            fg: gc.accent,
            onTap: () => fit.sessionsOn(day).isEmpty ? showDayOffSheet(context, day) : showDaySheet(context, day)),
      ],
      if (left || !today) ...[
        const SizedBox(height: 8),
        Row(children: [
          if (canMoveOn(day)) ...[
            Expanded(
              child: PrimaryButton(
                  label: 'جابه‌جایی روز',
                  height: 46,
                  bg: gc.bgRaised2,
                  fg: gc.accent,
                  onTap: () => showMoveSheet(context, r, day)),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: own
                ? PrimaryButton(
                    label: 'ویرایش', height: 46, bg: gc.bgRaised2, fg: gc.accent, onTap: () => fit.openRoutine(r.id))
                : PrimaryButton(
                    label: 'از مربی بپرس',
                    height: 46,
                    bg: gc.bgRaised2,
                    fg: gc.accent,
                    onTap: () => coach.ask('درباره‌ی «${sessionTitle(r)}» روز ${weekdayFa[day.weekday]}: ')),
          ),
        ]),
      ],
      if (today && coach.readiness['score'] is num)
        Pressable(onTap: () => showCheckinSheet(context), scale: 0.99, child: ReadinessCard()),
      if (message.isNotEmpty) ...[const SizedBox(height: 12), _Words('مربی', message)],
      _heading(gc, 'حرکت‌ها'),
      SoftCard(
        borderColor: Colors.transparent,
        radius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: [
          for (final (i, line) in lines.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: gc.border.withValues(alpha: 0.5)),
            _PlanRow(
              number: i + 1,
              line: line,
              open: _open.contains(i),
              onTap: () {
                HapticFeedback.selectionClick();
                _show(routine: r.id, open: _open.contains(i) ? ({..._open}..remove(i)) : {..._open, i});
              },
            ),
          ],
        ]),
      ),
      if ('${about?['cooldown_fa'] ?? ''}'.trim() case final text when text.isNotEmpty) ...[
        const SizedBox(height: 12),
        _Words('سرد کردن', text),
      ],
      if ('${about?['notes_fa'] ?? ''}'.trim() case final text when text.isNotEmpty) ...[
        const SizedBox(height: 12),
        _Words('نکته‌ی مربی', text),
      ],
    ];
  }

  // ---------- everything else ----------

  List<Widget> _more(BuildContext context) {
    final gc = context.gc;
    final last = fit.sessions.fold<LoggedSession?>(null, (a, b) => a == null || b.date.isAfter(a.date) ? b : a);
    final single = _ahead == 0 && coach.loaded && coachAiReady && !coach.doubleToday && coach.week != null;
    // A rest day, or one the coach turned into rest.
    final first = fit.routinesOn(todayDate()).isEmpty;
    return [
      _heading(gc, 'بیشتر'),
      LinkRows([
        LinkRowData(PhosphorIconsRegular.calendarDots, 'برنامه‌ی کامل هفته و بلوک', () => fit.goCoachPage('week')),
        if (single)
          LinkRowData(PhosphorIconsRegular.plusCircle, first ? 'یک تمرین برای امروز' : 'جلسه‌ی دوم برای امروز',
              () => first ? _first(context) : _second(context)),
        LinkRowData(PhosphorIconsRegular.target, 'هدف هفته', () => showWeeklyGoalSheet(context),
            value: '${faNum(fit.daysDoneThisWeek)} از ${faNum(fit.weeklyTarget)}'),
        LinkRowData(PhosphorIconsRegular.calendarCheck, 'ثبت روزهای گذشته', () => _showPastDays(context)),
        if (last != null)
          LinkRowData(PhosphorIconsRegular.checkCircle, 'آخرین تمرین', () => showDaySheet(context, last.day),
              value: t.shortDate(last.day)),
        LinkRowData(PhosphorIconsRegular.clockCounterClockwise, 'تمرین‌های قبلی', fit.goHistory),
        LinkRowData(PhosphorIconsRegular.books, 'کتابخانه‌ی حرکات', fit.goExercises),
        LinkRowData(PhosphorIconsRegular.listChecks, 'روتین‌ها و برنامه‌ی خودم', fit.goRoutines),
        LinkRowData(PhosphorIconsRegular.buildings, 'جاهای تمرین', () => fit.goCoachPage('gyms')),
        if (fit.recoveryOn) LinkRowData(PhosphorIconsRegular.personSimpleTaiChi, 'ریکاوری', fit.goRecovery),
        if (fit.routesOn) LinkRowData(PhosphorIconsRegular.mapTrifold, 'مسیرها', fit.goRoutes),
        LinkRowData(PhosphorIconsRegular.calculator, 'ابزارها و ماشین‌حساب‌ها', fit.goTools),
      ]),
    ];
  }

  Future<void> _first(BuildContext context) async {
    final note = await askCoachNote(context, title: 'تمرین امروز', hint: 'مثلاً: نیم ساعت وقت دارم، سبک و بدون وزنه');
    if (note == null) return;
    // A session moved to another day keeps its slot, and would be written over.
    final slot = fit.movedOn(todayDate()) ? 'pm' : 'single';
    if (slot == 'pm') coach.pickSlot(slot);
    await coach.adjustToday(note: 'برای امروز یک جلسه می‌خواهم. $note'.trim(), forceSlot: slot);
  }

  Future<void> _second(BuildContext context) async {
    final note = await askCoachNote(context,
        title: 'جلسه‌ی دوم امروز', hint: 'مثلاً: عصر ۴۵ دقیقه هوازی و اصلاحی / عصر پا');
    if (note == null) return;
    coach.pickSlot('pm');
    await coach.adjustToday(note: 'جلسه‌ی دوم امروز (عصر). $note', forceSlot: 'pm');
  }

  Widget _heading(GymColors gc, String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10, right: 2),
        child: Text(text, style: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary)),
      );
}

/// Today and the six days before it: open what was logged, or mark a day as trained, ill, travelling or rest.
Future<void> _showPastDays(BuildContext context) => showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => Directionality(
        textDirection: TextDirection.rtl,
        child: AppSheet(children: [
          const SheetTitle('روزهای گذشته'),
          const SizedBox(height: 16),
          OptionGroup([
            for (var i = 0; i < 7; i++)
              if (shiftDays(todayDate(), -i) case final day)
                OptionItem(
                  t.longDate(day),
                  detail: fit.sessionsOn(day).isNotEmpty || fit.isCheckedIn(day)
                      ? 'تمرین کردی'
                      : switch (fit.dayOffOn(day)) {
                          final off? => dayOffLabel(off),
                          _ => 'چیزی ثبت نشده',
                        },
                  onTap: () {
                    Navigator.of(sheet).pop();
                    fit.sessionsOn(day).isNotEmpty ? showDaySheet(context, day) : showDayOffSheet(context, day);
                  },
                ),
          ]),
        ]),
      ),
    );

// ---------- private widgets, until the shared look is merged ----------

class LinkRowData {
  const LinkRowData(this.icon, this.label, this.go, {this.value = ''});

  final IconData icon;
  final String label;
  final VoidCallback go;
  final String value;
}

/// A list of pages to open. Also on «من». Look: LookRow with IconTile in a LookGroup.
class LinkRows extends StatelessWidget {
  const LinkRows(this.rows, {super.key});

  final List<LinkRowData> rows;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SoftCard(
      radius: 20,
      borderColor: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(children: [
        for (final (i, r) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: gc.border.withValues(alpha: 0.5)),
          Semantics(
            button: true,
            child: Pressable(
              onTap: r.go,
              scale: 0.985,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Row(children: [
                  Icon(r.icon, size: 21, color: gc.accent, textDirection: TextDirection.ltr),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(r.label,
                        style: AppTheme.f(16, weight: FontWeight.w400, color: gc.text, height: 1.5)),
                  ),
                  if (r.value.isNotEmpty)
                    Text(r.value, style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary)),
                  const SizedBox(width: 8),
                  Icon(PhosphorIconsRegular.caretLeft, size: 15, color: gc.textTertiary, textDirection: TextDirection.ltr),
                ]),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Seven equal days from today. Look: nothing like it yet; LookGroup colours.
class _DayStrip extends StatelessWidget {
  const _DayStrip({required this.selected, required this.onPick});

  final int selected;
  final ValueChanged<int> onPick;

  static const _short = {1: 'دو', 2: 'سه', 3: 'چهار', 4: 'پنج', 5: 'جمعه', 6: 'شنبه', 7: 'یک'};

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Row(children: [
      for (var i = 0; i < 7; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(child: _day(gc, i, shiftDays(todayDate(), i))),
      ],
    ]);
  }

  Widget _day(GymColors gc, int i, DateTime day) {
    final on = i == selected;
    final planned = fit.routinesOn(day).where((r) => r.exerciseIds.isNotEmpty).length;
    return Semantics(
      button: true,
      selected: on,
      label: '${t.longDate(day)}، ${planned == 0 ? 'استراحت' : '${faNum(planned)} تمرین'}',
      excludeSemantics: true,
      onTap: () => onPick(i),
      child: Pressable(
        onTap: () => onPick(i),
        scale: 0.95,
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: on ? gc.ember : gc.bgRaised,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(i == 0 ? 'امروز' : _short[day.weekday]!,
                  style: AppTheme.f(12, weight: FontWeight.w400, color: on ? gc.onEmber : gc.textSecondary)),
            ),
            Text(faDigits(Jalali.fromDate(day).day),
                style: AppTheme.f(18, weight: FontWeight.w500, color: on ? gc.onEmber : gc.text, height: 1.4)),
            // One dot for each session of the day.
            SizedBox(
              height: 6,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var n = 0; n < planned.clamp(0, 3); n++)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(color: on ? gc.onEmber : gc.accent, shape: BoxShape.circle),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Look: a segmented control is not there yet.
class _SessionPicker extends StatelessWidget {
  const _SessionPicker(this.sessions, this.selected, this.onPick);

  final List<Routine> sessions;
  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final r in sessions)
        Pill(
          label: sessionPart(r).isEmpty ? sessionTitle(r) : 'جلسه‌ی ${sessionPart(r)}',
          bg: r.id == selected ? gc.accentSoft : gc.bgRaised,
          fg: r.id == selected ? gc.accent : gc.text,
          onTap: () => onPick(r.id),
        ),
    ]);
  }
}

/// One exercise: number, name, then sets, reps and weight in columns that stand under each other.
/// Look: PlanRow, with SetTable when it is open.
class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.number, required this.line, required this.open, required this.onTap});

  final int number;
  final PlanLine line;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          expanded: open,
          child: Pressable(
            onTap: onTap,
            scale: 0.985,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: gc.accentSoft, borderRadius: BorderRadius.circular(9)),
                child: Text(faNum(number), style: AppTheme.f(16, weight: FontWeight.w500, color: gc.accent)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(line.name, style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.6)),
                  if (line.superset)
                    Text('سوپرست با حرکت بعدی',
                        style: AppTheme.f(12.5, weight: FontWeight.w400, color: gc.accent, height: 1.6)),
                  const SizedBox(height: 4),
                  _columns(gc, line.columns),
                ]),
              ),
              Icon(open ? PhosphorIconsRegular.caretUp : PhosphorIconsRegular.caretDown, size: 15, color: gc.textTertiary),
            ]),
          ),
        ),
        if (open) _details(gc),
      ]),
    );
  }

  /// Number and word are two texts: in one string a decimal weight can change places with its unit.
  Widget _columns(GymColors gc, List<Amount> list) => Row(children: [
        for (final a in list)
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (a.value.isNotEmpty) ...[
                    Text(a.value, style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.4)),
                    const SizedBox(width: 4),
                  ],
                  Text(a.word, style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.5)),
                ]),
              ),
            ),
          ),
      ]);

  Widget _details(GymColors gc) {
    var n = 0;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 42, top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final s in line.sets)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _columns(gc, [
              // Only main sets are counted, so the last number is the number of sets in the row above.
              if (s.kind == SetKind.normal)
                (value: '', word: 'ست ${faNum(++n)}')
              else
                (value: '', word: setKindLabel(s.kind)),
              ...s.columns,
            ]),
          ),
        if (line.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(line.note,
                style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: LinkButton('آموزش و سابقه‌ی حرکت', onTap: () => fit.openExercise(line.exercise.id)),
        ),
      ]),
    );
  }
}

/// The coach is at work; everything else goes on.
class _Busy extends StatelessWidget {
  const _Busy(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: gc.accent)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
        ),
      ]),
    );
  }
}

/// A few words of the coach under their own heading. Look: LookRow in a LookGroup.
class _Words extends StatelessWidget {
  const _Words(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SoftCard(
      borderColor: Colors.transparent,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
        const SizedBox(height: 4),
        Text(text, style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.text, height: 1.7)),
      ]),
    );
  }
}
