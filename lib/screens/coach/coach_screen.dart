import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../app/desktop.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/look.dart';
import '../../widgets/ui_kit.dart';
import 'coach_chat.dart';
import 'coach_habits.dart';
import 'coach_intake.dart';
import 'coach_meals.dart';
import 'coach_more.dart';
import 'coach_page.dart';
import 'coach_today.dart';
import 'coach_week.dart';

/// Which tab of the old coach screen is open.
int coachTab = 0;

/// The AI coach: today, week, meals, habits, chat and the rest. Persian, right to left.
class CoachScreen extends StatefulWidget {
  const CoachScreen({super.key});

  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  static int get _tab => coachTab;
  static set _tab(int v) => coachTab = v;

  static const _tabs = [
    (PhosphorIconsRegular.sun, 'امروز'),
    (PhosphorIconsRegular.calendarDots, 'هفته'),
    (PhosphorIconsRegular.forkKnife, 'تغذیه'),
    (PhosphorIconsRegular.drop, 'عادت‌ها'),
    (PhosphorIconsRegular.chatCircleDots, 'مربی'),
    (PhosphorIconsRegular.squaresFour, 'بیشتر'),
  ];

  @override
  void initState() {
    super.initState();
    if (!coach.loaded) coach.load();
  }

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListenableBuilder(
        listenable: Listenable.merge([coach, fit]),
        builder: (context, _) {
          if (!coach.available) return CoachOffline();
          if (coachPages.lastOrNull case final id?) {
            return CoachPage(key: ValueKey((coachPages.length, id)), id: id);
          }
          return SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('مربی هوشمند', style: AppTheme.f(24, weight: FontWeight.w500, color: gc.text)),
                        Text(_subtitle(), style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
                      ]),
                    ),
                    if (coach.busy.isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: SizedBox(
                            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: gc.accent)),
                      ),
                    IconButton(icon: Icon(PhosphorIconsRegular.caretRight, color: gc.text, textDirection: TextDirection.ltr), onPressed: fit.goHome),
                  ]),
                ),
                if (coach.loaded && !coach.onboarded) ...[
                  CoachNotices(),
                  Expanded(child: CoachIntake()),
                ] else ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    for (var i = 0; i < _tabs.length; i++)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Pill(
                          label: _tabs[i].$2,
                          icon: _tabs[i].$1,
                          bg: _tab == i ? gc.ember : gc.bgRaised2,
                          fg: _tab == i ? gc.onEmber : gc.text,
                          onTap: () => setState(() => _tab = i),
                        ),
                      ),
                  ]),
                ),
                CoachNotices(),
                Expanded(
                  child: switch (_tab) {
                    0 => CoachToday(),
                    1 => CoachWeek(),
                    2 => CoachMeals(),
                    3 => CoachHabits(),
                    4 => CoachChat(),
                    _ => CoachMore(),
                  },
                ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  String _subtitle() {
    final u = coach.usage;
    final provider = '${coach.settings['provider'] ?? ''}';
    String cost;
    if (u['currency'] == 'IRT') {
      final spent = (u['toman'] as num?) ?? 0;
      final budget = (u['budgetToman'] as num?) ?? 0;
      cost = budget > 0
          ? '${faNum(spent.round())} از ${faNum(budget.round())} تومان'
          : '${faNum(spent.round())} تومان این ماه';
    } else {
      final usd = (u['usd'] as num?)?.toDouble() ?? 0;
      final budget = (u['budgetUsd'] as num?)?.toDouble() ?? 0;
      cost = budget > 0 ? '\$${usd.toStringAsFixed(2)} از \$${budget.toStringAsFixed(0)}' : '\$${usd.toStringAsFixed(2)} این ماه';
    }
    final name = provider == 'jarvis' ? 'جارویس' : provider;
    return name.isEmpty ? cost : '$name · $cost';
  }
}

class CoachOffline extends StatelessWidget {
  const CoachOffline({super.key});

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(PhosphorIconsRegular.cloudSlash, size: 48, color: gc.textTertiary),
          const SizedBox(height: 16),
          Text('مربی هوشمند به سرور نیاز دارد', style: AppTheme.f(18, weight: FontWeight.w500, color: gc.text)),
          const SizedBox(height: 8),
          Text('این بخش در نسخه‌ی وب که روی سرور خودتان اجرا می‌شود فعال است.',
              textAlign: TextAlign.center, style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textSecondary)),
          const SizedBox(height: 24),
          PrimaryButton(label: 'بازگشت', onTap: fit.goHome),
        ]),
      ),
    );
  }
}

/// Errors, what the coach just remembered, and the calorie change the person agreed to.
class CoachNotices extends StatelessWidget {
  const CoachNotices({super.key});

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (coach.error != null) CoachBanner(text: coach.error!, danger: true, onClose: coach.clearError),
        if (coach.lastMemory.isNotEmpty) MemoryToast(),
        if (coach.calorieNote != null)
          CoachBanner(
            text: '${coach.calorieNote!['reason_fa'] ?? ''} هدف تغذیه‌ی اپ هم به‌روز شد.'.trim(),
            icon: PhosphorIconsFill.scales,
            onClose: () {
              coach.calorieNote = null;
              coach.clearError();
            },
          ),
      ]));
}

/// A coloured message row (errors, red flags, info), with a button when there is something to do.
class CoachBanner extends StatelessWidget {
  const CoachBanner({super.key, required this.text, this.danger = false, this.onClose, this.icon, this.action, this.onAction});

  final String text;
  final bool danger;
  final VoidCallback? onClose;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LookNotice(
        text,
        icon: icon ?? (danger ? PhosphorIconsFill.warningCircle : PhosphorIconsFill.info),
        danger: danger,
        action: action,
        onAction: onAction,
        onClose: onClose,
        closeLabel: 'بستن',
      ),
    );
  }
}

class MemoryToast extends StatelessWidget {
  const MemoryToast({super.key});

  @override
  Widget build(BuildContext context) {
    final items = coach.lastMemory;
    final text = items.map((m) {
      final kind = switch (m['kind']) {
        'added' => 'به خاطر سپردم',
        'updated' => 'به‌روز کردم',
        'removed' => 'فراموش کردم',
        _ => 'باشگاه',
      };
      return '$kind: ${m['text']}';
    }).join('\n');
    return CoachBanner(
      text: text,
      icon: PhosphorIconsFill.brain,
      onClose: () {
        coach.lastMemory = [];
        coach.clearError();
      },
    );
  }
}

/// The frame of every text field of the coach: filled and quiet, blue while typing.
InputDecoration coachInput(GymColors gc, {String? label, String? hint}) {
  OutlineInputBorder line(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c));
  return InputDecoration(
    labelText: label,
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: gc.bgRaised,
    labelStyle: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary),
    hintStyle: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textTertiary, height: 1.5),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: line(gc.border),
    enabledBorder: line(gc.border),
    focusedBorder: line(gc.accent),
  );
}

/// Section title with an optional action on the left.
class CoachSection extends StatelessWidget {
  const CoachSection(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(2, 18, 2, 8),
      child: Row(children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title,
                style: AppTheme.f(15, weight: FontWeight.w400, color: gc.textSecondary, height: 1.4)),
          ),
        ),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(action!, style: AppTheme.f(14, weight: FontWeight.w400, color: gc.accent)),
          ),
      ]),
    );
  }
}

/// A primary button that shows a spinner while [busyKey] runs.
class CoachButton extends StatelessWidget {
  const CoachButton({super.key, required this.label, required this.busyKey, required this.onTap, this.secondary = false});

  final String label;
  final String busyKey;
  final VoidCallback onTap;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final busy = coach.busy.contains(busyKey);
    return PrimaryButton(
      label: busy ? 'در حال فکر کردن…' : label,
      onTap: busy ? null : onTap,
      bg: secondary ? gc.bgRaised2 : null,
      fg: secondary ? gc.pillText : null,
    );
  }
}

/// Free text the athlete can add to a request ("I'm travelling next week").
Future<String?> askCoachNote(BuildContext context, {required String title, String hint = ''}) async {
  final controller = TextEditingController();
  final gc = context.gc;
  return showDialog<String>(
    context: context,
    builder: (dctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        title: Text(title, style: AppTheme.f(18, weight: FontWeight.w500, color: gc.text)),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          style: AppTheme.f(15, weight: FontWeight.w400, color: gc.text),
          decoration: coachInput(gc, hint: hint.isEmpty ? 'توضیح اختیاری برای مربی…' : hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dctx).pop(), child: Text('لغو', style: TextStyle(color: gc.textSecondary))),
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(controller.text.trim()),
            child: Text('بفرست', style: AppTheme.f(15, weight: FontWeight.w400, color: gc.accent)),
          ),
        ],
      ),
    ),
  );
}

/// Asks once per photo upload whether it may be sent to the AI service.
Future<bool> askPhotoConsent(BuildContext context) async {
  final gc = context.gc;
  final provider = '${coach.settings['provider'] ?? 'AI'}';
  final ok = await showDialog<bool>(
    context: context,
    builder: (dctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: gc.bgRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        title: Text('ارسال عکس برای تحلیل؟', style: AppTheme.f(18, weight: FontWeight.w500, color: gc.text)),
        content: Text(
            'عکس‌ها روی سرور خودتان ذخیره هستند. با تایید، همین عکس‌ها برای تحلیل به سرویس $provider فرستاده می‌شوند.',
            style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dctx).pop(false), child: Text('نه', style: TextStyle(color: gc.textSecondary))),
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: Text('تایید و ارسال', style: AppTheme.f(15, weight: FontWeight.w400, color: gc.accent)),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// Room the bottom bar (and the open workout above it) takes from a page.
double coachBarSpace(BuildContext context) =>
    !fit.showNav || DesktopScope.wideFor(MediaQuery.sizeOf(context).width) ? 0 : 96 + (fit.sessionParked ? 68 : 0);

/// A short message at the bottom, with a way back when [undo] is given.
void coachSnack(BuildContext context, String text, {VoidCallback? undo}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text, textDirection: TextDirection.rtl),
      persist: false,
      behavior: SnackBarBehavior.floating,
      // The bottom bar is drawn over the page, and would hide the way back.
      margin: EdgeInsets.fromLTRB(16, 0, 16, 12 + coachBarSpace(context)),
      action: undo == null ? null : SnackBarAction(label: 'برگردان', onPressed: undo),
    ));
}

/// The app's own day as the coach's documents name it.
String get coachDay => todayDate().toIso8601String().substring(0, 10);

String faNum(num v) {
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  return s.split('').map((c) => int.tryParse(c) == null ? (c == '.' ? '٫' : c) : digits[int.parse(c)]).join();
}

const weekdayFa = {1: 'دوشنبه', 2: 'سه‌شنبه', 3: 'چهارشنبه', 4: 'پنج‌شنبه', 5: 'جمعه', 6: 'شنبه', 7: 'یکشنبه'};
