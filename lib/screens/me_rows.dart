import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../app/page_bits.dart';
import '../state/coach_state.dart';
import '../state/fit_state.dart';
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
              LinkRowData(PhosphorIconsRegular.chartLineUp, 'پیشرفت و رکوردها', fit.goProgress),
              LinkRowData(PhosphorIconsRegular.person, 'بدن من', () => fit.goCoachPage('body')),
              LinkRowData(PhosphorIconsRegular.fileText, 'گزارش‌ها', () => fit.goCoachPage('report')),
              LinkRowData(PhosphorIconsRegular.firstAidKit, 'سلامت و آزمایش خون', () => fit.goCoachPage('health')),
              LinkRowData(PhosphorIconsRegular.leaf, 'عادت‌ها و ترک سیگار', () => fit.goCoachPage('habits')),
              LinkRowData(PhosphorIconsRegular.usersThree, 'دوستان و چالش‌ها', () => fit.goCoachPage('board')),
              LinkRowData(PhosphorIconsRegular.target, 'هدف‌ها و حافظه‌ی مربی', () => fit.goCoachPage('profile')),
              LinkRowData(PhosphorIconsRegular.notebook, 'یادداشت‌ها', () => fit.goNotes(all: true)),
              LinkRowData(PhosphorIconsRegular.bell, 'یادآورها', () => fit.goCoachPage('notify')),
            ]),
            const SizedBox(height: 12),
            LinkRows([
              LinkRowData(PhosphorIconsRegular.sparkle, 'تنظیمات مربی', () => fit.goCoachPage('settings')),
              if (coach.admin)
                LinkRowData(PhosphorIconsRegular.userGear, 'مدیریت افراد', () => fit.goCoachPage('admin')),
              LinkRowData(PhosphorIconsRegular.gearSix, 'تنظیمات اپ', fit.goPreferences),
              LinkRowData(PhosphorIconsRegular.info, 'درباره و مجوز', fit.goAbout),
            ]),
          ]),
        ),
      );
}
