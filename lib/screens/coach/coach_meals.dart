import 'package:flutter/material.dart';

import '../../models/nutrition.dart' show FoodEntry;
import '../../services/coach_food.dart';
import '../../services/coach_menu.dart';
import '../../services/photo_upload.dart';
import '../../state/coach_state.dart';
import '../../state/fit_state.dart';
import '../../widgets/photo_source_sheet.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/look.dart' show ActionPill;
import '../../widgets/ui_kit.dart';
import 'coach_page.dart';
import 'coach_screen.dart';
import 'coach_week.dart';

class CoachMeals extends StatefulWidget {
  const CoachMeals({super.key});

  @override
  State<CoachMeals> createState() => _CoachMealsState();
}

class _CoachMealsState extends State<CoachMeals> {
  int _day = todayDate().weekday;
  bool _shopping = false;

  static const _slots = {
    'breakfast': 'صبحانه',
    'snack': 'میان‌وعده',
    'lunch': 'ناهار',
    'pre_workout': 'قبل تمرین',
    'post_workout': 'بعد تمرین',
    'dinner': 'شام',
    'before_bed': 'قبل خواب',
  };

  @override
  Widget build(BuildContext context) {
    final gc = context.gc;
    final week = coach.meals['week'] as Map<String, dynamic>?;
    final days = [for (final d in (week?['days'] as List?) ?? const []) if (d is Map<String, dynamic>) d];
    final day = days.where((d) => d['weekday'] == _day).firstOrNull;
    final t = week?['targets'] as Map<String, dynamic>?;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
      children: [
        Row(children: [
          Expanded(child: CoachButton(label: 'ثبت با عکس', busyKey: 'food', secondary: true, onTap: () => coachFoodPhoto(context))),
          const SizedBox(width: 8),
          Expanded(child: CoachButton(label: 'ثبت با متن', busyKey: 'food', secondary: true, onTap: () => coachFoodText(context))),
        ]),
        const SizedBox(height: 12),
        GoalProposalCard(),
        if (week == null && FirstPlanCard.shown)
          FirstPlanCard()
        else if (week == null)
          SoftCard(
            child: Text(
                'منوی ۷ روزه با غذاهای ایرانی، گرم و ماکروی هر وعده، دستور پخت و لیست خرید. بر اساس برنامه‌ی تمرین هر روز، هدف‌ها، آزمایش خون و غذاهایی که دوست ندارید.',
                style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
          )
        else ...[
          if (week['review'] is Map) ReviewNote(review: week['review'] as Map),
          const SizedBox(height: 8),
          if (t != null) MacroRow(kcal: t['kcal'], protein: t['protein_g'], carbs: t['carbs_g'], fat: t['fat_g'], water: t['water_l']),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final w in const [6, 7, 1, 2, 3, 4, 5])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: Pill(
                    label: weekdayFa[w]!,
                    bg: _day == w && !_shopping ? gc.ember : gc.bgRaised2,
                    fg: _day == w && !_shopping ? gc.onEmber : gc.text,
                    fontSize: 12,
                    onTap: () => setState(() {
                      _day = w;
                      _shopping = false;
                    }),
                  ),
                ),
              Pill(
                label: 'لیست خرید',
                bg: _shopping ? gc.ember : gc.bgRaised2,
                fg: _shopping ? gc.onEmber : gc.text,
                fontSize: 12,
                onTap: () => setState(() => _shopping = true),
              ),
            ]),
          ),
          if (_shopping)
            ..._shoppingList(gc, week)
          else if (day == null)
            const Padding(padding: EdgeInsets.only(top: 16), child: Text('برای این روز منویی نیست.'))
          else ...[
            const SizedBox(height: 8),
            Text(
                'جمع روز: ${faNum((day['kcal'] as num?) ?? 0)} کالری · پروتئین ${faNum((day['protein'] as num?) ?? 0)}g · کربو ${faNum((day['carbs'] as num?) ?? 0)}g · چربی ${faNum((day['fat'] as num?) ?? 0)}g',
                style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary)),
            for (final m in (day['meals'] as List?) ?? const [])
              if (m is Map<String, dynamic>) _meal(gc, m),
          ],
          if ('${week['notes_fa'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('${week['notes_fa']}', style: AppTheme.f(13.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
            ),
        ],
        const SizedBox(height: 14),
        if (week != null || !FirstPlanCard.shown) CoachButton(
          label: week == null ? 'منوی هفته را بساز' : 'منوی جدید',
          busyKey: 'meals',
          onTap: () => askNewMenu(context),
        ),
      ],
    );
  }

  List<Widget> _shoppingList(GymColors gc, Map<String, dynamic> week) => [
        const SizedBox(height: 10),
        SoftCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final s in (week['shopping'] as List?) ?? const [])
              if (s is Map)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Text('${s['item_fa']}', style: AppTheme.f(14.5, weight: FontWeight.w500, color: gc.text))),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text('${s['amount_fa']}', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary)),
                    ),
                  ]),
                ),
          ]),
        ),
      ];

  Widget _meal(GymColors gc, Map<String, dynamic> m) {
    final items = [for (final i in (m['items'] as List?) ?? const []) if (i is Map) i];
    final kcal = items.fold<num>(0, (a, i) => a + ((i['kcal'] as num?) ?? 0));
    final protein = items.fold<num>(0, (a, i) => a + ((i['protein'] as num?) ?? 0));
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SoftCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(_slots[m['slot']] ?? '${m['slot']}', style: AppTheme.f(16, weight: FontWeight.w500, color: gc.text)),
            const SizedBox(width: 8),
            Text('${m['time'] ?? ''}', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textTertiary)),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${faNum(kcal)} کالری · ${faNum(protein)}g پروتئین',
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
            ),
          ]),
          if ('${m['title_fa'] ?? ''}'.isNotEmpty)
            Text('${m['title_fa']}', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.textSecondary)),
          const SizedBox(height: 6),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(child: Text('• ${i['name_fa']}', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.text))),
                Text('${faNum((i['grams'] as num?) ?? 0)} گرم', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
              ]),
            ),
          if ('${m['recipe_fa'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('${m['recipe_fa']}', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6)),
          ],
          if (_day == todayDate().weekday) _ateRow(gc, m),
        ]),
      ),
    );
  }
  /// Logs exactly this meal, because a day can have two snacks that are one meal in the app.
  Widget _ateRow(GymColors gc, Map<String, dynamic> m) {
    final plan = coachMealPlans({
      'days': [
        {'weekday': _day, 'meals': [m]},
      ],
    }).firstOrNull;
    if (plan == null) return const SizedBox.shrink();
    final meal = coachMeal(m['slot']);
    final today = fit.entriesOn(todayDate()).where((e) => e.meal == meal).map((e) => e.name).toSet();
    final eaten = plan.items.every((e) => today.contains(e.name));
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: eaten
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
              child: Text('✓ ثبت شد', style: AppTheme.f(14, weight: FontWeight.w400, color: gc.sage)),
            )
          : ActionPill(
              'خوردم',
              onTap: () {
                if (fit.slotOf(meal) == null) fit.ensureMealSlot(meal, _slots[m['slot']] ?? '${m['slot']}');
                final List<FoodEntry> added = fit.logEntriesOn(todayDate(), plan.items, meal);
                coachSnack(context, 'به غذای امروز اضافه شد.', undo: () {
                  for (final e in added) {
                    fit.removeEntry(e.id);
                  }
                });
              },
      ),
    );
  }
}

/// Orders a new menu. When some weekdays hold the person's own meal plan, it asks what happens to them.
Future<void> askNewMenu(BuildContext context) async {
  final note = await askCoachNote(context, title: 'نکته‌ای برای منو؟', hint: 'مثلاً: ماهی دوست ندارم / بودجه‌مون محدوده');
  if (note == null || !context.mounted) return;
  var replace = false;
  if (fit.hasOwnMealWeek) {
    final gc = context.gc;
    final answer = await showDialog<bool>(
      context: context,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: gc.bgRaised,
          title: Text('برنامه‌ی غذایی خودت چه شود؟', style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text)),
          content: Text(
              'برای بعضی روزها خودت برنامه‌ی غذایی گذاشته‌ای. برنامه‌ات پاک نمی‌شود؛ فقط بگو آن روزها کدام نشان داده شود.',
              style: AppTheme.f(14.5, weight: FontWeight.w400, color: gc.textSecondary, height: 1.7)),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('لغو')),
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('برنامه‌ی خودم')),
            TextButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('منوی مربی')),
          ],
        ),
      ),
    );
    if (answer == null) return;
    replace = answer;
  }
  await coach.newMeals(note: note, replaceOwn: replace);
}

/// Asks what was eaten and logs it on today, from any page.
Future<void> coachFoodText(BuildContext context) async {
  final text = await askCoachNote(context,
      title: 'چه خوردی یا نوشیدی؟', hint: 'مثلاً: ناهار یه بشقاب قرمه‌سبزی با برنج و ماست و یه لیوان دوغ');
  if (text == null || text.isEmpty || !context.mounted) return;
  final r = await coach.foodText(text);
  if (r == null || !context.mounted) return;
  await _confirmFood(context, r);
}

/// Reads a photo of the plate and logs it on today, from any page.
Future<void> coachFoodPhoto(BuildContext context) async {
  final source = await pickPhotoSource(context);
  if (source == null || !context.mounted) return;
  final photos = await pickOriginalPhotos('food', source: source);
  if (photos.isEmpty || !context.mounted) return;
  final note = await askCoachNote(context, title: 'توضیح غذا (اختیاری)', hint: 'مثلاً: برنج کته، نصف بشقاب رو خوردم');
  if (note == null || !context.mounted) return;
  if (!await askPhotoConsent(context)) return;
  final r = await coach.foodPhoto(photos, note: note);
  if (r == null || !context.mounted) return;
  await _confirmFood(context, r);
}

Future<void> _confirmFood(BuildContext context, Map<String, dynamic> r) async {
  final gc = context.gc;
  final items = [for (final i in (r['items'] as List?) ?? const []) if (i is Map) i];
  num sum(String k) => items.fold<num>(0, (a, i) => a + ((i[k] as num?) ?? 0));
  final add = await showDialog<bool>(
    context: context,
    builder: (d) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        backgroundColor: gc.bgRaised,
        title: Text('${r['title_fa'] ?? 'وعده'}', style: AppTheme.f(17, weight: FontWeight.w500, color: gc.text)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final i in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(child: Text('${i['name']} · ${faNum((i['grams'] as num?) ?? 0)} گرم', style: AppTheme.f(14, weight: FontWeight.w500, color: gc.text))),
                  Text('${faNum(((i['kcal'] as num?) ?? 0).round())} کالری', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary)),
                ]),
              ),
            const Divider(),
            Text('جمع: ${faNum(sum('kcal').round())} کالری · پروتئین ${faNum(sum('protein').round())}g · کربو ${faNum(sum('carbs').round())}g · چربی ${faNum(sum('fat').round())}g',
                style: AppTheme.f(13.5, weight: FontWeight.w500, color: gc.text)),
            if ('${r['note_fa'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${r['note_fa']}', style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textSecondary, height: 1.6)),
              ),
            Text('اطمینان: ${switch (r['confidence']) { 'high' => 'زیاد', 'medium' => 'متوسط', _ => 'کم' }}',
                style: AppTheme.f(13, weight: FontWeight.w400, color: gc.textTertiary)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('بستن')),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: Text('افزودن به ثبت غذای امروز', style: AppTheme.f(15, weight: FontWeight.w400, color: gc.accent)),
          ),
        ],
      ),
    ),
  );
  if (add != true) return;
  final n = await logCoachFood(r);
  if (context.mounted) coachSnack(context, '${faNum(n)} قلم به غذای امروز اضافه شد.');
}
