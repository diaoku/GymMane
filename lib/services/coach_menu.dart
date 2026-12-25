import '../models/nutrition.dart';
import '../state/fit_state.dart' show NutritionState;

const _weekdays = {1: 'دوشنبه', 2: 'سه‌شنبه', 3: 'چهارشنبه', 4: 'پنج‌شنبه', 5: 'جمعه', 6: 'شنبه', 7: 'یکشنبه'};

/// The coach's meal slots have the app's ids, except the snack.
Meal coachMeal(Object? slot) =>
    slot is! String || slot.isEmpty || slot == 'snack' ? Meal.snacks : Meal(slot);

/// The coach's week menu as the app's own meal plans, one per weekday, in the order of the day.
/// The same menu always gives the same plans, so writing it again changes nothing.
List<MealPlan> coachMealPlans(Map<String, dynamic> week) {
  double n(Object? v) => v is num && v.isFinite && v > 0 ? v.toDouble() : 0;
  final items = <int, List<FoodEntry>>{};
  for (final d in (week['days'] as List?) ?? const []) {
    if (d is! Map || d['weekday'] is! num) continue;
    final day = (d['weekday'] as num).toInt();
    if (!_weekdays.containsKey(day)) continue;
    final list = items[day] ??= [];
    for (final m in (d['meals'] as List?) ?? const []) {
      if (m is! Map) continue;
      for (final i in (m['items'] as List?) ?? const []) {
        if (i is! Map) continue;
        final name = '${i['name_fa'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        list.add(FoodEntry(
          id: '${NutritionState.coachPlanPrefix}$day-${list.length}',
          at: DateTime(2000),
          meal: coachMeal(m['slot']),
          name: name,
          grams: n(i['grams']),
          per: Macros(kcal: n(i['kcal']), protein: n(i['protein']), carbs: n(i['carbs']), fat: n(i['fat'])),
        ));
      }
    }
  }
  return [
    for (final MapEntry(key: day, value: list) in items.entries)
      if (list.isNotEmpty)
        MealPlan(id: '${NutritionState.coachPlanPrefix}$day', name: 'منوی مربی · ${_weekdays[day]}', items: list),
  ];
}
