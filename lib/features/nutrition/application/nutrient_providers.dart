import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/repositories/body_profile_repository.dart';
import '../../../core/providers/repository_providers.dart';
import '../domain/daily_energy.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/nutrient_reference.dart';
import 'nutrition_providers.dart';

/// Day and per-meal nutrient totals for a yyyy-MM-dd date.
final dailyNutritionProvider = FutureProvider.autoDispose
    .family<DailyNutrition, String>((ref, date) async {
  ref.watch(nutritionRevisionProvider);
  final entriesFuture = ref.watch(foodEntriesProvider(date).future);
  final bodyFuture = ref.watch(bodyCompositionProvider(date).future);
  final profile = ref.watch(bodyProfileRepositoryProvider);
  final (entries, weight) =
      await (entriesFuture, _proteinWeight(bodyFuture, profile)).wait;
  final target = proteinTargetForWeight(weight);
  final weightText = weight.toString().replaceFirst(RegExp(r'\.0$'), '');

  return DailyNutrition(
    date: date,
    day: _sumNutrients(entries),
    byMeal: Map.unmodifiable({
      for (final meal in nutritionMealCodes)
        meal: _sumNutrients(entries.where((entry) => entry.meal == meal)),
    }),
    references: defaultNutrientReferences,
    sodiumAdequateReference: sodiumAdequateIntake,
    proteinTargetGrams: target,
    proteinTargetNote: target == null
        ? null
        : '체중 ${weightText}kg × ${proteinTargetGramsPerKg}g',
  );
});

Future<double?> _proteinWeight(
  Future<BodyCompositionMeasurement?> body,
  BodyProfileRepository profile,
) async {
  try {
    final measuredWeight = (await body)?.weightKg;
    if (proteinTargetForWeight(measuredWeight) != null) return measuredWeight;
  } catch (_) {
    // The profile can still supply weight if the measurement lookup fails.
  }
  try {
    final weight = (await profile.getProfile())?['weight'];
    return weight is num ? weight.toDouble() : null;
  } catch (_) {
    // Weight is optional, so diary totals are still available.
    return null;
  }
}

NutrientTotals _sumNutrients(Iterable<FoodEntry> entries) {
  final amounts = <NutrientId, double>{};
  final counts = <NutrientId, int>{};
  final estimatedAmounts = <NutrientId, double>{};
  final entriesEstimated = <NutrientId, int>{};
  final lowAmounts = <NutrientId, double>{};
  final highAmounts = <NutrientId, double>{};
  var entryCount = 0;
  var calories = 0.0;
  var caloriesLow = 0.0;
  var caloriesHigh = 0.0;

  void addBounds(NutrientId id, double low, double high) {
    lowAmounts.update(id, (sum) => sum + low, ifAbsent: () => low);
    highAmounts.update(id, (sum) => sum + high, ifAbsent: () => high);
  }

  for (final entry in entries) {
    entryCount++;
    final nutrients = entry.food.nutrients;
    final kcal = entry.calories.toDouble();
    final kcalBand = nutrients.kcalRange?.apply(kcal);
    calories += kcal;
    caloriesLow += kcalBand?.low ?? kcal;
    caloriesHigh += kcalBand?.high ?? kcal;
    for (final id in nutrients.perBasis.keys) {
      final amount = entry.nutrientAmount(id);
      if (amount == null) continue;
      amounts.update(id, (sum) => sum + amount, ifAbsent: () => amount);
      counts.update(id, (count) => count + 1, ifAbsent: () => 1);
      final band = nutrients.ranges[id]?.apply(amount);
      addBounds(id, band?.low ?? amount, band?.high ?? amount);
    }
    for (final id in nutrients.estimates.keys) {
      final estimate = entry.nutrientEstimate(id);
      if (estimate == null) continue;
      estimatedAmounts.update(id, (sum) => sum + estimate.value,
          ifAbsent: () => estimate.value);
      entriesEstimated.update(id, (count) => count + 1, ifAbsent: () => 1);
      addBounds(id, estimate.low, estimate.high);
    }
  }
  return NutrientTotals(
    calories: calories,
    entryCount: entryCount,
    amounts: Map.unmodifiable(amounts),
    entriesWithValue: Map.unmodifiable(counts),
    estimatedAmounts: Map.unmodifiable(estimatedAmounts),
    entriesEstimated: Map.unmodifiable(entriesEstimated),
    lowAmounts: Map.unmodifiable(lowAmounts),
    highAmounts: Map.unmodifiable(highAmounts),
    caloriesLow: caloriesLow,
    caloriesHigh: caloriesHigh,
  );
}
