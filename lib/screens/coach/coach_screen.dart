import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui_kit.dart';
import 'coach_chat.dart';
import 'coach_habits.dart';
import 'coach_intake.dart';
import 'coach_meals.dart';
import 'coach_more.dart';
import 'coach_today.dart';
import 'coach_week.dart';

/// Which coach tab is open; other parts of the coach can switch it with [openCoachTab].
int coachTab = 0;

void openCoachTab(int i) {
  coachTab = i;
  coach.clearError();
}

const coachChatTab = 4;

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
        listenable: coach,
        builder: (context, _) {
          if (!coach.available) return _Offline();
          return SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('مربی هوشمند', style: AppTheme.f(24, weight: FontWeight.w800, color: gc.text)),
                        Text(_subtitle(), style: AppTheme.f(12.5, weight: FontWeight.w500, color: gc.textSecondary)),
                      ]),
                    ),
                    if (coach.busy.isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: SizedBox(
                            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: gc.ember)),
                      ),
                    IconButton(icon: Icon(PhosphorIconsRegular.caretRight, color: gc.text), onPressed: fit.goHome),
                  ]),
                ),
                if (coach.loaded && !coach.onboarded) ...[
                  if (coach.error != null) CoachBanner(text: coach.error!, danger: true, onClose: coach.clearError),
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
                if (coach.error != null) CoachBanner(text: coach.error!, danger: true, onClose: coach.clearError),
                if (coach.lastMemory.isNotEmpty) MemoryToast(),
                if (coach.calorieNote != null)
                  CoachBanner(
                    text: '${coach.calorieNote!['reason_fa']} هدف تغذیه‌ی اپ هم به‌روز شد.',
                    icon: PhosphorIconsFill.scales,
                    onClose: () {
                      coach.calorieNote = null;
                      coach.clearError();
                    },
                  ),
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

class _Offline extends StatelessWidget {
  const _Offline();

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(PhosphorIconsRegular.cloudSlash, size: 48, color: gc.textTertiary),
          const SizedBox(height: 16),
          Text('مربی هوشمند به سرور نیاز دارد', style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text)),
          const SizedBox(height: 8),
          Text('این بخش در نسخه‌ی وب که روی سرور خودتان اجرا می‌شود فعال است.',
              textAlign: TextAlign.center, style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.textSecondary)),
          const SizedBox(height: 24),
          PrimaryButton(label: 'بازگشت', onTap: fit.goHome),
        ]),
      ),
    );
  }
}

/// A coloured message row (errors, red flags, info).
class CoachBanner extends StatelessWidget {
  const CoachBanner({super.key, required this.text, this.danger = false, this.onClose, this.icon});

  final String text;
  final bool danger;
  final VoidCallback? onClose;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final color = danger ? gc.danger : gc.info;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon ?? (danger ? PhosphorIconsFill.warningCircle : PhosphorIconsFill.info), size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: AppTheme.f(13, weight: FontWeight.w600, color: gc.text, height: 1.5))),
          if (onClose != null)
            GestureDetector(onTap: onClose, child: Icon(PhosphorIconsRegular.x, size: 16, color: gc.textSecondary)),
        ]),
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
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(children: [
        Expanded(child: Text(title, style: AppTheme.f(16, weight: FontWeight.w800, color: gc.text))),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(action!, style: AppTheme.f(13, weight: FontWeight.w700, color: gc.ember)),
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
      fg: secondary ? gc.text : null,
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
        title: Text(title, style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text)),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text),
          decoration: InputDecoration(
            hintText: hint.isEmpty ? 'توضیح اختیاری برای مربی…' : hint,
            hintStyle: AppTheme.f(13, weight: FontWeight.w500, color: gc.textTertiary),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dctx).pop(), child: Text('لغو', style: TextStyle(color: gc.textSecondary))),
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(controller.text.trim()),
            child: Text('بفرست', style: AppTheme.f(14, weight: FontWeight.w800, color: gc.ember)),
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
        title: Text('ارسال عکس برای تحلیل؟', style: AppTheme.f(18, weight: FontWeight.w800, color: gc.text)),
        content: Text(
            'عکس‌ها روی سرور خودتان ذخیره هستند. با تایید، همین عکس‌ها برای تحلیل به سرویس $provider فرستاده می‌شوند.',
            style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.textSecondary, height: 1.6)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dctx).pop(false), child: Text('نه', style: TextStyle(color: gc.textSecondary))),
          TextButton(
            onPressed: () => Navigator.of(dctx).pop(true),
            child: Text('تایید و ارسال', style: AppTheme.f(14, weight: FontWeight.w800, color: gc.ember)),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

String faNum(num v) {
  const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
  final s = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  return s.split('').map((c) => int.tryParse(c) == null ? (c == '.' ? '٫' : c) : digits[int.parse(c)]).join();
}

const weekdayFa = {1: 'دوشنبه', 2: 'سه‌شنبه', 3: 'چهارشنبه', 4: 'پنج‌شنبه', 5: 'جمعه', 6: 'شنبه', 7: 'یکشنبه'};
