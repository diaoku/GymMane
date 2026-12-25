import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../../app/page_bits.dart';
import '../../services/server/server_link.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../widgets/look.dart';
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
            final busy = coach.busy.contains('food');
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SyncSign(),
              GoalProposalCard(),
              const SizedBox(height: 16),
              if (busy)
                LookNotice('مربی دارد غذا را می‌خواند…', icon: PhosphorIconsRegular.forkKnife)
              else if (coachAiReady)
                Row(children: [
                  Expanded(
                    child: PrimaryButton.secondary(
                        label: 'عکس غذا',
                        glyph: PhosphorIconsBold.camera,
                        height: 46,
                        onTap: () => coachFoodPhoto(context)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PrimaryButton.secondary(
                        label: 'بنویس چه خوردی',
                        glyph: PhosphorIconsBold.pencilSimple,
                        height: 46,
                        onTap: () => coachFoodText(context)),
                  ),
                ]),
              if (busy || coachAiReady) const SizedBox(height: 12),
              LookGroup([
                LookLink('منوی هفته و لیست خرید', () => fit.goCoachPage('menu'),
                    icon: PhosphorIconsBold.listChecks, subject: LookSubject.food),
              ]),
            ]);
          },
        ),
      );
}
