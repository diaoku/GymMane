import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../app/page_bits.dart';
import '../../services/server/server_link.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../theme/app_colors.dart';
import '../../widgets/ui_kit.dart';
import '../coach/coach_meals.dart' show coachFoodPhoto, coachFoodText;
import '../coach/coach_week.dart' show GoalProposalCard;

/// What the coach adds to the food page: its questions, logging by photo or by words, and the week's menu.
class CoachFoodRow extends StatelessWidget {
  const CoachFoodRow({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: ListenableBuilder(
          listenable: Listenable.merge([coach, ServerLink.instance]),
          builder: (context, _) {
            final gc = context.gc;
            final busy = coach.busy.contains('food');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SyncSign(),
              GoalProposalCard(),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (busy)
                  Pill(label: 'مربی دارد غذا را می‌خواند…', bg: gc.bgRaised2, fg: gc.textSecondary, onTap: () {})
                else if (coachAiReady) ...[
                  Pill(
                      label: 'عکس غذا',
                      icon: PhosphorIconsRegular.camera,
                      bg: gc.bgRaised2,
                      fg: gc.text,
                      onTap: () => coachFoodPhoto(context)),
                  Pill(
                      label: 'بنویس چه خوردی',
                      icon: PhosphorIconsRegular.pencilSimple,
                      bg: gc.bgRaised2,
                      fg: gc.text,
                      onTap: () => coachFoodText(context)),
                ],
                Pill(
                    label: 'منوی هفته و لیست خرید',
                    icon: PhosphorIconsRegular.listChecks,
                    bg: gc.bgRaised2,
                    fg: gc.text,
                    onTap: () => fit.goCoachPage('menu')),
              ]),
            ]);
          },
        ),
      );
}
