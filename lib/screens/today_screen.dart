import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/page_bits.dart';
import '../l10n/l10n.dart';
import '../models/nutrition.dart';
import '../models/workout.dart';
import '../services/local_store.dart';
import '../services/server/server_link.dart';
import '../state/coach_state.dart';
import '../state/fit_state.dart';
import '../state/today_plan.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/day_off_sheet.dart';
import '../widgets/glass.dart';
import '../widgets/liquid_notch.dart';
import '../widgets/ui_kit.dart';
import 'coach/coach_habits.dart' show CigaretteRow;
import 'coach/coach_page.dart';
import 'coach/coach_screen.dart' show askCoachNote, faNum, weekdayFa;
import 'coach/coach_today.dart' show showCheckinSheet;
import 'progress_screen.dart' show showDaySheet;
import 'start_sheet.dart';

/// «امروز»: one big card with what to do now, at most three things to log with one tap, and one row for a
/// day that does not go as planned.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!ServerLink.instance.online) return;
    await coach.refresh();
    if (mounted && coach.loaded && coach.habits.isEmpty) await coach.loadHabits(quiet: true);
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: Listenable.merge([fit, coach, ServerLink.instance]),
            builder: (context, _) {
              final gc = context.gc;
              final next = _nextThings(context);
              final notice = _notice(context);
              return ListView(
                key: const PageStorageKey('today'),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
                children: [
                  PageTitle('امروز', subtitle: t.longDate(todayDate())),
                  const SyncSign(),
                  if (notice != null) ...[const SizedBox(height: 12), notice],
                  const SizedBox(height: 20),
                  _hero(context),
                  if (next.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 24, bottom: 10, right: 2),
                      child: Text('بعدی‌ها',
                          style: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary)),
                    ),
                    _Group(next),
                  ],
                  if (currentStep == NowStep.session) ...[
                    const SizedBox(height: 12),
                    PrimaryButton(
                      label: 'امروز نمی‌تونم یا سختمه',
                      bg: gc.bgRaised2,
                      fg: gc.accent,
                      onTap: () => showHardDaySheet(context),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      );

  // ---------- the big card ----------

  Widget _hero(BuildContext context) {
    final step = currentStep;
    switch (step) {
      case NowStep.resume:
        final r = fit.routineById(fit.session?.routineId ?? '');
        // The clock runs without telling the whole page.
        return ValueListenableBuilder<int>(
          valueListenable: fit.clock,
          builder: (_, _, _) => _Hero(
            above: 'تمرینت باز است',
            title: r == null ? 'تمرین' : sessionTitle(r),
            stats: openStats,
            button: 'ادامه‌ی تمرین',
            onButton: fit.stepBackIntoSession,
          ),
        );
      case NowStep.intake:
        return _Hero(
          above: 'چند سؤال کوتاه',
          title: 'مربی هنوز تو را نمی‌شناسد',
          below: 'بعد از جواب‌ها اولین برنامه‌ی تمرین و غذا را می‌سازد.',
          button: 'شروع پرسشنامه',
          onButton: () => fit.goCoachPage('intake'),
        );
      case NowStep.building:
        return _Hero(
          above: 'مربی مشغول است',
          title: 'اولین برنامه‌ات ساخته می‌شود',
          below: 'چند دقیقه طول می‌کشد. می‌توانی از اپ بیرون بروی.',
          working: true,
        );
      case NowStep.needsPlan:
        final ready = coachAiReady;
        return _Hero(
          above: 'هنوز برنامه‌ای نداری',
          title: ready ? 'وقت ساختن اولین برنامه' : 'امروز آزاد تمرین کن',
          below: ready ? null : coach.aiBlocked ?? 'مربی الان نمی‌تواند برنامه بسازد. بقیه‌ی اپ کار می‌کند.',
          button: ready ? 'اولین برنامه را بساز' : 'تمرین آزاد',
          onButton: ready ? coach.buildFirstPlan : () => showStartSheet(context),
        );
      case NowStep.session:
        final left = sessionsLeft;
        final r = left.first, part = sessionPart(r);
        final busy = coach.busy.contains('today');
        return _Hero(
          above: part.isEmpty ? 'تمرین امروز' : 'تمرین $part',
          title: sessionTitle(r),
          stats: sessionStats(r),
          below: busy
              ? 'مربی دارد تمرین امروز را عوض می‌کند…'
              : left.length > 1
                  ? 'تمرین دیگر امروز: ${left.skip(1).map(_named).join('، ')}'
                  : null,
          button: 'شروع تمرین',
          onButton: () => fit.startRoutine(r),
          onTap: fit.goTraining,
        );
      case NowStep.done:
        final logged = doneStats;
        return _Hero(
          above: 'آفرین',
          title: 'تمرین امروز انجام شد',
          stats: logged,
          below: _nextLine(),
          // Marked without a log: the same sheet takes a wrong tap back.
          button: logged.isEmpty ? 'تغییر' : 'دیدن تمرین',
          onButton: () =>
              logged.isEmpty ? showDayOffSheet(context, todayDate()) : showDaySheet(context, todayDate()),
        );
      case NowStep.off:
        return _Hero(
          above: 'امروز: ${dayOffLabel(fit.dayOffOn(todayDate()) ?? 'rest')}',
          title: 'امروز تمرین نداری',
          below: _nextLine(),
          button: 'نظرم عوض شد',
          onButton: () => fit.setDayOff(todayDate(), null),
        );
      case NowStep.rest:
        final advice = coach.restAdvice;
        return _Hero(
          above: advice == null ? 'طبق برنامه' : 'پیشنهاد مربی برای امروز',
          title: 'امروز استراحت است',
          below: [?advice, ?_nextLine()].where((x) => x.isNotEmpty).join('\n'),
          button: 'تمرین آزاد',
          onButton: () => showStartSheet(context),
        );
      case NowStep.free:
        return _Hero(
          above: 'برنامه‌ای برای امروز نیست',
          title: 'تمرین آزاد',
          button: 'انتخاب تمرین',
          onButton: () => showStartSheet(context),
        );
    }
  }

  static String _named(Routine r) {
    final part = sessionPart(r);
    return part.isEmpty ? sessionTitle(r) : '${sessionTitle(r)} ($part)';
  }

  String? _nextLine() {
    final next = fit.nextPlannedAfter(todayDate());
    if (next == null) return null;
    final day = daysBetween(todayDate(), next.day) == 1 ? 'فردا' : weekdayFa[next.day.weekday];
    return 'تمرین بعدی: $day، ${sessionTitle(next.routine)}';
  }

  // ---------- one message above it ----------

  /// The most important message only; the rest waits for its turn.
  Widget? _notice(BuildContext context) {
    final red = [
      for (final s in coach.todaySessions.values)
        if (s is Map && '${s['red_flag'] ?? ''}'.trim().isNotEmpty) '${s['red_flag']}'.trim(),
    ].firstOrNull;
    if (red != null) return _Notice(red, icon: PhosphorIconsFill.warningCircle, danger: true);
    // The sign above already says that the server is away.
    final online = ServerLink.instance.online;
    if (online && coach.error != null) {
      return _Notice(coach.error!, icon: PhosphorIconsRegular.warningCircle, onClose: coach.clearError);
    }
    // Before the cap: that line can stay for weeks, and the answer needs no AI.
    if (coach.goalProposal != null) {
      return _Notice('مربی برای هدف غذای روزانه‌ات عدد تازه‌ای دارد.',
          icon: PhosphorIconsRegular.scales, action: 'دیدن', onAction: fit.goFood);
    }
    if (coach.aiBlocked case final why? when currentStep != NowStep.needsPlan) {
      return _Notice(why, icon: PhosphorIconsRegular.info);
    }
    if (online && !coach.loaded && !coach.busy.contains('load')) {
      return _Notice('مربی جواب نداد. برنامه و ثبت‌هایت سر جایشان است.',
          icon: PhosphorIconsRegular.info, action: 'تلاش دوباره', onAction: coach.load);
    }
    if (coach.loaded && coach.onboarded && !coach.hasKey && canManageCoach) {
      return _Notice('مربی هنوز به هوش مصنوعی وصل نیست.',
          icon: PhosphorIconsRegular.info, action: 'وصل کردن', onAction: () => fit.goCoachPage('settings'));
    }
    if (coach.lastMemory.isNotEmpty) {
      return _Notice('به خاطر سپردم: ${coach.lastMemory.map((m) => m['text']).join('، ')}',
          icon: PhosphorIconsRegular.brain, onClose: () {
        coach.lastMemory = [];
        coach.clearError();
      });
    }
    final weekAt = DateTime.tryParse('${coach.plans['weekAt']}')?.toLocal();
    if (coach.week != null && weekAt != null && daysBetween(weekAt, todayDate()) >= 7) {
      return _Notice('برنامه‌ات برای هفته‌ی قبل است.',
          icon: PhosphorIconsRegular.calendarDots, action: 'هفته‌ی تازه', onAction: () => fit.goCoachPage('week'));
    }
    if (fit.photoDue) {
      return _Notice('وقت عکس بدن است.',
          icon: PhosphorIconsRegular.camera, action: 'رفتن', onAction: fit.goTimeline);
    }
    return null;
  }

  // ---------- next things ----------

  static String get _skipped => 'checkin_later:${ServerLink.person ?? ''}';

  /// Food and water first, then the check-in, a supplement or the cigarettes: three at most.
  List<Widget> _nextThings(BuildContext context) {
    final today = todayDate();
    final rows = <Widget>[];
    final meal = fit.trackerOn(Tracker.plans) || fit.planOn(today)?.id.startsWith('coach-') == true ? nextMeal() : null;
    if (meal != null) {
      final kcal = meal.items.fold<double>(0, (n, e) => n + e.total.kcal).round();
      rows.add(_NextRow(
        icon: PhosphorIconsRegular.forkKnife,
        title: meal.title,
        detail: [meal.items.map((e) => e.name).take(3).join('، '), if (kcal > 0) '${faNum(kcal)} کالری'].join('، '),
        action: meal.exact ? 'خوردم' : 'انتخاب',
        onTap: meal.exact ? () => _ate(context, meal) : fit.goFood,
      ));
    }
    final goal = fit.activeGoals, glass = goal.glassMl <= 0 ? 250 : goal.glassMl;
    final drunk = fit.waterOn(today);
    if (fit.trackerOn(Tracker.water) && drunk < goal.waterMl) {
      rows.add(_NextRow(
        icon: PhosphorIconsRegular.drop,
        title: 'آب',
        detail: '${faNum(drunk ~/ glass)} از ${faNum((goal.waterMl / glass).ceil())} لیوان',
        action: '+ لیوان',
        onTap: () {
          final sip = fit.addWaterOn(todayDate(), glass);
          if (sip != null) _logged(context, 'یک لیوان آب ثبت شد', () => fit.removeWaterSip(sip));
        },
      ));
    }
    if (coach.loaded &&
        coach.onboarded &&
        !coach.checkedInToday &&
        !fit.isDayDone(fit.todayIndex) &&
        Store.instance.note(_skipped) != '$today') {
      rows.add(_NextRow(
        icon: PhosphorIconsRegular.clipboardText,
        title: 'چک‌این کوتاه',
        detail: 'خواب، انرژی و درد',
        action: 'شروع',
        onTap: () => _checkIn(context),
      ));
    }
    final supp = fit.trackerOn(Tracker.supplements) ? nextSupplement() : null;
    if (supp != null) {
      final dose = fit.suppDoseLabel(supp);
      rows.add(_NextRow(
        icon: PhosphorIconsRegular.pill,
        title: supp.name,
        detail: dose.isEmpty ? 'مکمل' : dose,
        action: 'خوردم',
        onTap: () {
          // Not the day the page was drawn on: it can stay open over midnight.
          final day = todayDate();
          fit.takeSupplementsOn(day, [supp.id]);
          _logged(context, '${supp.name} ثبت شد', () => fit.untakeSupplementOn(day, supp.id));
        },
      ));
    }
    if ((coach.habits['quit'] as Map?)?['active'] == true) {
      // Not const: it reads the coach's count when it is built.
      rows.add(Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: CigaretteRow()));
    }
    return rows.take(3).toList();
  }

  void _ate(BuildContext context, NextMeal meal) {
    if (fit.slotOf(meal.meal) == null) fit.ensureMealSlot(meal.meal, meal.title);
    final added = fit.logEntriesOn(todayDate(), meal.items, meal.meal);
    _logged(context, '${meal.title} ثبت شد', () {
      for (final e in added) {
        fit.removeEntry(e.id);
      }
    });
  }

  void _logged(BuildContext context, String text, VoidCallback undo) {
    HapticFeedback.lightImpact();
    showNotchToast(context, text,
        icon: PhosphorIconsFill.checkCircle, accent: context.gc.sage, action: 'برگردان', onTap: undo, sound: false);
  }

  Future<void> _checkIn(BuildContext context) async {
    await showCheckinSheet(context, short: true);
    // Closed without saving means later: it is not offered again today, and the next thing gets its place.
    if (!coach.checkedInToday) Store.instance.setNote(_skipped, '${todayDate()}');
    if (mounted) setState(() {});
  }
}

/// The ways out of a day that does not go as planned. The first ones need the AI, the last ones never do.
Future<void> showHardDaySheet(BuildContext context) {
  final r = sessionsLeft.firstOrNull;
  final slot = sessionSlot(r);
  return showAppSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheet) {
      void then(VoidCallback act) {
        Navigator.of(sheet).pop();
        act();
      }

      void adjust(String note) => then(() => unawaited(coach.adjustToday(note: note, forceSlot: slot)));
      final ai = coachAiReady && slot != null;
      return Directionality(
        textDirection: TextDirection.rtl,
        child: AppSheet(children: [
          const SheetTitle('امروز چطور پیش برویم؟'),
          const SizedBox(height: 16),
          if (ai)
            OptionGroup([
              for (final m in const [20, 30, 45])
                OptionItem('فقط ${faNum(m)} دقیقه وقت دارم',
                    icon: PhosphorIconsRegular.timer,
                    onTap: () => adjust(
                        'امروز فقط $m دقیقه وقت دارم. جلسه را فشرده کن: فقط حرکات کلیدی با بیشترین اثر، سوپرست یا سیرکوئیت در صورت نیاز، و گرم کردن کوتاه.')),
              OptionItem('خسته‌ام، سبک‌ترش کن',
                  icon: PhosphorIconsRegular.batteryLow, onTap: () => adjust('امروز خسته‌ام. جلسه را سبک‌تر کن.')),
              OptionItem('چیز دیگری بگو', icon: PhosphorIconsRegular.chatTeardropText, onTap: () async {
                final note = await askCoachNote(sheet, title: 'چی شده؟', hint: 'مثلاً: دمبل‌ها شلوغ است / شونه‌م گرفته');
                if (note != null && note.isNotEmpty && sheet.mounted) adjust(note);
              }),
            ])
          else if (slot != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(coach.aiBlocked ?? 'مربی الان در دسترس نیست. این کارها بدون او هم می‌شود:',
                  style: AppTheme.f(13.5, weight: FontWeight.w400, color: sheet.gc.textSecondary, height: 1.7)),
            ),
          const SizedBox(height: 12),
          OptionGroup([
            if (coach.loaded)
              OptionItem('جایی درد دارم',
                  icon: PhosphorIconsRegular.firstAidKit,
                  onTap: () => then(() => showCheckinSheet(context, short: true))),
            // The coach cannot change this session by itself, but can be asked.
            if (r != null && slot == null && coachAiReady)
              OptionItem('به مربی بگو',
                  icon: PhosphorIconsRegular.chatTeardropText,
                  onTap: () => then(() => coach.ask('درباره‌ی تمرین امروز «${sessionTitle(r)}»: '))),
            if (r != null && canMoveOn(todayDate()))
              OptionItem('ببرش به یک روز دیگر',
                  icon: PhosphorIconsRegular.calendarDots, onTap: () => then(() => showMoveSheet(context, r, todayDate()))),
            OptionItem('امروز تمرین نمی‌کنم',
                icon: PhosphorIconsRegular.bed, onTap: () => then(() => showDayOffSheet(context, todayDate()))),
          ]),
        ]),
      );
    },
  );
}

/// Moves one session to another of the next seven days, with a way back.
Future<void> showMoveSheet(BuildContext context, Routine r, DateTime from) => showAppSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheet) => Directionality(
        textDirection: TextDirection.rtl,
        child: AppSheet(children: [
          SheetTitle('«${sessionTitle(r)}» برای چه روزی؟'),
          const SizedBox(height: 16),
          OptionGroup([
            for (var i = 0; i < 7; i++)
              if (shiftDays(todayDate(), i) case final day when day != dayOf(from))
                OptionItem(
                  '${i == 0 ? 'امروز' : i == 1 ? 'فردا' : weekdayFa[day.weekday]}، ${t.shortDate(day)}',
                  detail: fit.routinesOn(day).isEmpty ? 'خالی' : fit.routinesOn(day).map(sessionTitle).join('، '),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    final undo = fit.moveRoutineDay(r.id, from, day);
                    if (undo == null || !context.mounted) return;
                    // One line: the toast has no room for a second one beside its button.
                    showNotchToast(context, 'رفت برای ${weekdayFa[day.weekday]}',
                        icon: PhosphorIconsFill.checkCircle,
                        accent: context.gc.sage,
                        action: 'برگردان',
                        onTap: undo,
                        sound: false);
                  },
                ),
          ]),
        ]),
      ),
    );

// ---------- private widgets, until the shared look is merged ----------

/// Look: HeroCard with StatRow and HeroButton.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.title,
    this.above,
    this.below,
    this.stats = const [],
    this.button,
    this.onButton,
    this.onTap,
    this.working = false,
  });

  final String title;
  final String? above;
  final String? below;
  final List<Amount> stats;
  final String? button;
  final VoidCallback? onButton;
  final VoidCallback? onTap;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final small = AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: Color.alphaBlend(gc.accentSoft, gc.bgRaised),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: onTap,
          scale: 0.99,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (above != null) Text(above!, style: small),
            Row(children: [
              Expanded(
                child: Text(title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.f(28, weight: FontWeight.w600, color: gc.text, height: 1.4)),
              ),
              if (onTap != null) 
                Icon(PhosphorIconsRegular.caretLeft,
                    size: 18, color: gc.textSecondary, semanticLabel: 'حرکت‌ها', textDirection: TextDirection.ltr),
            ]),
            if (stats.isNotEmpty) ...[const SizedBox(height: 10), StatColumns(stats)],
            if (below != null && below!.isNotEmpty) ...[const SizedBox(height: 8), Text(below!, style: small)],
          ]),
        ),
        if (working) ...[
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(minHeight: 6, color: gc.accent, backgroundColor: gc.bgRaised2),
          ),
        ],
        if (button != null) ...[
          const SizedBox(height: 16),
          PrimaryButton(key: const ValueKey('today-main'), label: button!, onTap: onButton),
        ],
      ]),
    );
  }
}

/// Numbers side by side in equal columns, each over its word. Look: StatRow.
class StatColumns extends StatelessWidget {
  const StatColumns(this.stats, {super.key});

  final List<Amount> stats;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Row(children: [
      for (final (i, s) in stats.indexed)
        Expanded(
          child: MergeSemantics(
            child: Container(
              decoration:
                  i == 0 ? null : BoxDecoration(border: BorderDirectional(start: BorderSide(color: gc.border))),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(s.value, style: AppTheme.f(25, weight: FontWeight.w500, color: gc.text, height: 1.4)),
                ),
                Text(s.word, style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary, height: 1.5)),
              ]),
            ),
          ),
        ),
    ]);
  }
}

/// Look: LookGroup.
class _Group extends StatelessWidget {
  const _Group(this.rows);

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SoftCard(
      radius: 20,
      borderColor: Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: gc.border.withValues(alpha: 0.5)),
          row,
        ],
      ]),
    );
  }
}

/// Look: LookRow with IconTile and ActionPill.
class _NextRow extends StatelessWidget {
  const _NextRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.action,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: gc.bgRaised2, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, size: 21, color: gc.text, textDirection: TextDirection.ltr),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text, height: 1.5)),
            Text(detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.5)),
          ]),
        ),
        const SizedBox(width: 10),
        Semantics(
          button: true,
          label: '$title: $action',
          excludeSemantics: true,
          onTap: onTap,
          child: Pressable(
            onTap: onTap,
            scale: 0.95,
            child: Container(
              width: 84,
              height: 42,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: gc.accentSoft, borderRadius: BorderRadius.circular(21)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(action, style: AppTheme.f(15, weight: FontWeight.w400, color: gc.accent)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Look: LookRow in a LookGroup, danger colours for a red flag.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {required this.icon, this.danger = false, this.action, this.onAction, this.onClose});

  final String text;
  final IconData icon;
  final bool danger;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: danger ? gc.danger.withValues(alpha: 0.16) : gc.bgRaised,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        Icon(icon, size: 20, color: danger ? gc.danger : gc.textSecondary, textDirection: TextDirection.ltr),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.text, height: 1.7)),
        ),
        if (action != null) LinkButton(action!, onTap: onAction ?? () {}),
        if (onClose != null)
          IconButton(
            tooltip: 'بستن',
            onPressed: onClose,
            icon: Icon(PhosphorIconsRegular.x, size: 16, color: gc.textSecondary),
          ),
      ]),
    );
  }
}
