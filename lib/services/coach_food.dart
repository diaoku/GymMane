import '../models/nutrition.dart';
import '../state/fit_state.dart';

/// Logs the foods the coach recognised into today's food diary, with exactly the numbers the person
/// confirmed. Returns how many entries were added.
Future<int> logCoachFood(Map<String, dynamic> result, {Meal? meal}) async {
  double n(Object? v) => v is num && v.isFinite && v > 0 ? v.toDouble() : 0;
  final at = meal ?? mealForHour(DateTime.now().hour, fit.mealSlots);
  return fit.logEntriesOn(todayDate(), [
    for (final i in (result['items'] as List?) ?? const [])
      if (i is Map && '${i['name'] ?? ''}'.trim().isNotEmpty)
        FoodEntry(
          id: '',
          at: DateTime.now(),
          meal: at,
          name: '${i['name']}'.trim(),
          grams: n(i['grams']),
          per: Macros(
              kcal: n(i['kcal']), protein: n(i['protein']), carbs: n(i['carbs']), fat: n(i['fat']), fiber: n(i['fiber'])),
        ),
  ], at).length;
}
