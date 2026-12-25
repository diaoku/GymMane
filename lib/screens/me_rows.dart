import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/page_bits.dart';
import '../state/coach_state.dart';
import '../state/fit_state.dart';
import '../theme/look.dart';
import 'training_screen.dart' show LinkRowData, LinkRows;

/// What the person has on «من» with a server: every page that has no place in the bar.
class MeRows extends StatelessWidget {
  const MeRows({super.key});

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: ListenableBuilder(
          listenable: coach,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SyncSign(padding: EdgeInsets.only(bottom: 14)),
            LinkRows([
              LinkRowData(PhosphorIconsBold.chartLineUp, 'پیشرفت و رکوردها', fit.goProgress),
              LinkRowData(PhosphorIconsBold.person, 'بدن من', () => fit.goCoachPage('body'), subject: LookSubject.body),
              LinkRowData(PhosphorIconsBold.fileText, 'گزارش‌ها', () => fit.goCoachPage('report')),
              LinkRowData(PhosphorIconsBold.firstAidKit, 'سلامت و آزمایش خون', () => fit.goCoachPage('health'),
                  subject: LookSubject.danger),
              LinkRowData(PhosphorIconsBold.leaf, 'عادت‌ها و ترک سیگار', () => fit.goCoachPage('habits'),
                  subject: LookSubject.done),
              LinkRowData(PhosphorIconsBold.usersThree, 'دوستان و چالش‌ها', () => fit.goCoachPage('board'),
                  subject: LookSubject.supplement),
              LinkRowData(PhosphorIconsBold.target, 'هدف‌ها و حافظه‌ی مربی', () => fit.goCoachPage('profile')),
              LinkRowData(PhosphorIconsBold.notebook, 'یادداشت‌ها', () => fit.goNotes(all: true),
                  subject: LookSubject.money),
              LinkRowData(PhosphorIconsBold.bell, 'یادآورها', () => fit.goCoachPage('notify'),
                  subject: LookSubject.sleep),
            ]),
            const SizedBox(height: 12),
            LinkRows([
              LinkRowData(PhosphorIconsBold.sparkle, 'تنظیمات مربی', () => fit.goCoachPage('settings')),
              if (coach.admin)
                LinkRowData(PhosphorIconsBold.userGear, 'مدیریت افراد', () => fit.goCoachPage('admin'),
                    subject: LookSubject.neutral),
              LinkRowData(PhosphorIconsBold.gearSix, 'تنظیمات اپ', fit.goPreferences, subject: LookSubject.neutral),
              LinkRowData(PhosphorIconsBold.info, 'درباره و مجوز', fit.goAbout, subject: LookSubject.neutral),
            ]),
          ]),
        ),
      );
}
