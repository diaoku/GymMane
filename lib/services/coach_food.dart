import 'dart:convert';

import '../l10n/l10n.dart' show appLanguage;
import '../models/nutrition.dart';
import '../state/fit_state.dart';
import 'food_library.dart';
import 'meal_ai.dart';

/// Logs the foods the coach recognised on a plate into the app's food diary, through the same matching the
/// app uses for its own AI meal import. Returns how many entries were added.
Future<int> logCoachFood(Map<String, dynamic> result, {Meal? meal}) async {
  final items = [for (final i in (result['items'] as List?) ?? const []) if (i is Map) i];
  if (items.isEmpty) return 0;
  if (!FoodLibrary.ready) await FoodLibrary.load();
  final at = meal ?? mealForHour(DateTime.now().hour, fit.mealSlots);
  final raw = jsonEncode({
    'tag': kMealAiTag,
    'version': kMealAiVersion,
    'items': [
      for (final i in items)
        {
          'name': '${i['name']}',
          'grams': i['grams'],
          'kcal': i['kcal'],
          'protein': i['protein'],
          'carbs': i['carbs'],
          'fat': i['fat'],
          if (((i['fiber'] as num?) ?? 0) > 0) 'fiber': i['fiber'],
        },
    ],
  });
  final reply = parseMealAi(raw);
  if (reply.isEmpty) return 0;
  final drafts = resolveMealAi(reply, lang: appLanguage, meal: at, slots: fit.mealSlots, own: fit.foods);
  if (drafts.isEmpty) return 0;
  final chosen = drafts.first.chosen;
  return fit.logEntries([for (final d in chosen) d.entry], at).length;
}
