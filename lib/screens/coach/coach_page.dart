import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../app/page_bits.dart' show PageChatButton, SyncSign;
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../theme/look.dart';
import '../../widgets/ui_kit.dart';
import 'coach_more.dart';
import 'coach_screen.dart';

/// Pages open inside the old coach screen (route 'coach'), the newest last. Everywhere else a page has a
/// route of its own: 'coach/' plus its id.
final List<String> coachPages = [];

void openCoachPage(String id) {
  if (fit.route != 'coach') return fit.goCoachPage(id);
  if (coachPages.lastOrNull != id) coachPages.add(id);
  coach.clearError();
}

void closeCoachPage() {
  if (fit.route != 'coach' || coachPages.isEmpty) {
    fit.handleBack();
    return;
  }
  coachPages.removeLast();
  coach.clearError();
}

/// One page of the coach: title, way back, messages and the page itself. Persian, right to left.
class CoachPage extends StatefulWidget {
  const CoachPage({super.key, required this.id});

  final String id;

  @override
  State<CoachPage> createState() => _CoachPageState();
}

class _CoachPageState extends State<CoachPage> {
  @override
  void initState() {
    super.initState();
    if (coach.available && !coach.loaded) coach.load();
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
          return SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Row(children: [
                  IconButton(
                    tooltip: 'برگشت',
                    onPressed: closeCoachPage,
                    style: IconButton.styleFrom(backgroundColor: gc.buttonSecond, fixedSize: const Size.square(44)),
                    icon: Icon(PhosphorIconsBold.caretRight,
                        size: 18, color: gc.pillText, textDirection: TextDirection.ltr),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(coachPageTitle(widget.id),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.f(26, weight: FontWeight.w600, color: gc.text, height: 1.35)),
                    ),
                  ),
                  if (coach.loaded && coach.busy.isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 12),
                      child: SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: gc.accent)),
                    ),
                  if (!const {'chat', 'intake'}.contains(widget.id)) ...[
                    const SizedBox(width: 12),
                    const PageChatButton(),
                  ],
                ]),
              ),
              const SyncSign(padding: EdgeInsets.fromLTRB(20, 0, 20, 4)),
              CoachNotices(),
              Expanded(
                child: coach.loaded
                    ? KeyedSubtree(key: ValueKey(widget.id), child: coachPageBody(widget.id))
                    : CoachWaiting(busy: coach.busy.contains('load'), onRetry: coach.load),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// Loads the health record. False when it did not arrive: a load that is already running answers at once and
/// leaves the old record, and saving on top of that would erase what is on the server.
Future<bool> loadHealthRecord() async {
  for (var i = 0; coach.busy.contains('health') && i < 300; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final before = coach.health;
  await coach.loadHealth();
  return !identical(before, coach.health);
}

/// A spinner, or a way to try again when loading stopped without an answer.
class CoachWaiting extends StatelessWidget {
  const CoachWaiting({super.key, required this.busy, required this.onRetry});

  final bool busy;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: busy
              ? CircularProgressIndicator(color: context.gc.accent)
              : PrimaryButton(label: 'تلاش دوباره', onTap: onRetry),
        ),
      );
}

/// Related pages, at the top of a page.
class CoachLinks extends StatelessWidget {
  const CoachLinks(this.links, {super.key});

  final List<(String label, VoidCallback go)> links;

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (label, go) in links) Pill(label: label, bg: gc.bgRaised2, fg: gc.text, onTap: go),
      ]),
    );
  }
}

/// Only the admin sets up the AI service. A server without separate people has no admin.
bool get canManageCoach => coach.admin || coach.person.isEmpty;

/// The coach has no AI key yet.
class NoKeyNote extends StatelessWidget {
  const NoKeyNote({super.key});

  @override
  Widget build(BuildContext context) => canManageCoach
      ? CoachBanner(
          text: 'برای ساخت برنامه، مربی به سرویس هوش مصنوعی وصل نیست.',
          action: 'وصل کردن هوش مصنوعی',
          onAction: () => openCoachPage('settings'),
        )
      : const CoachBanner(text: 'هوش مصنوعی هنوز برای تو روشن نشده؛ مدیر باید روشنش کند. بقیه‌ی اپ کار می‌کند.');
}

/// What stands between the person and the first week plan. Empty when nothing does.
class FirstPlanCard extends StatelessWidget {
  const FirstPlanCard({super.key});

  static bool get shown => coach.loaded && (!coach.onboarded || coach.buildingFirstPlan || coach.needsFirstPlan);

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    if (!shown) return const SizedBox.shrink();
    Widget card(String text, Widget below) => SoftCard(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(text, style: AppTheme.f(15, weight: FontWeight.w500, color: gc.text, height: 1.7)),
            const SizedBox(height: 12),
            below,
          ]),
        );
    if (!coach.onboarded) {
      return card('چند سؤال کوتاه تا مربی تو را بشناسد و اولین برنامه را بسازد.',
          PrimaryButton(label: 'شروع پرسشنامه', onTap: () => openCoachPage('intake')));
    }
    if (coach.buildingFirstPlan) {
      return card(
          'مربی دارد اولین برنامه‌ی تمرین و منوی غذا را می‌سازد. چند دقیقه طول می‌کشد؛ می‌توانی به کارهای دیگر برسی.',
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(minHeight: 6, color: gc.accent, backgroundColor: gc.bgRaised2),
          ));
    }
    if (coach.aiBlocked case final why?) return CoachBanner(text: why);
    if (coach.firstPlanNeedsKey) return NoKeyNote();
    return card('هنوز برنامه‌ی هفته نداری.',
        PrimaryButton(label: 'اولین برنامه را بساز', onTap: coach.buildFirstPlan));
  }
}
