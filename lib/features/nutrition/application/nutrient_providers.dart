import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mfds_food_catalog.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/nutrient_reference.dart';
import 'nutrition_providers.dart';

/// Day and per-meal nutrient totals for a yyyy-MM-dd date.
final dailyNutritionProvider = FutureProvider.autoDispose
    .family<DailyNutrition, String>((ref, date) async {
  ref.watch(nutritionRevisionProvider);
  final entriesFuture = ref.watch(foodEntriesProvider(date).future);
  final weightFuture = ref.watch(diaryWeightProvider(date).future);
  final catalog = ref.watch(mfdsFoodCatalogProvider);
  final (entries, weight) = await (entriesFuture, weightFuture).wait;
  final target = proteinTargetForWeight(weight?.kg);
  final weightText = weight?.kg.toString().replaceFirst(RegExp(r'\.0$'), '');
  final catalogValues =
      await catalog.nutrientsForFoods(entries.map((entry) => entry.food));

  return DailyNutrition(
    date: date,
    day: _sumNutrients(entries, catalogValues),
    byMeal: Map.unmodifiable({
      for (final meal in nutritionMealCodes)
        meal: _sumNutrients(
            entries.where((entry) => entry.meal == meal), catalogValues),
    }),
    references: defaultNutrientReferences,
    sodiumAdequateReference: sodiumAdequateIntake,
    proteinTargetGrams: target,
    proteinTargetNote: target == null
        ? null
        : '체중 ${weightText}kg × ${proteinTargetGramsPerKg}g · ${weight!.source}',
  );
});

final catalogNutrientsForFoodProvider = FutureProvider.autoDispose
    .family<CatalogNutrients?, FoodReference>((ref, food) async {
  final values =
      await ref.watch(mfdsFoodCatalogProvider).nutrientsForFoods([food]);
  return values[(food.id, food.unit)];
});

/// Resolves values at the quantity being displayed, without changing the
/// saved food snapshot. Catalog values use the catalog's own basis quantity.
class FoodNutrientDisplay {
  const FoodNutrientDisplay(this.food, this.quantity, this.catalog);

  final FoodReference food;
  final double quantity;
  final CatalogNutrients? catalog;

  double get calories => food.unroundedCaloriesFor(quantity);

  ({({double low, double high}) bounds, String? source, bool fromCatalog})?
      get calorieRange {
    final saved = food.nutrients.kcalRange;
    final range = saved ?? catalog?.nutrients.kcalRange;
    if (range == null) return null;
    return (
      bounds: range.apply(calories),
      source: saved == null
          ? catalog?.nutrients.rangeSource
          : food.nutrients.rangeSource,
      fromCatalog: saved == null,
    );
  }

  ({
    double? amount,
    NutrientEstimate? estimate,
    ({double low, double high})? range,
    String? source,
    bool fromCatalog,
  }) nutrient(NutrientId id) {
    final saved = food.nutrients;
    final fallback = catalog?.nutrients;
    // A saved zero and a saved category estimate both take precedence.
    final useCatalogValue = saved.kindOf(id) == null && fallback != null;
    final values = useCatalogValue ? fallback : saved;
    final basis = useCatalogValue ? catalog!.basisQuantity : food.basisQuantity;
    final amount =
        values.amountFor(id, quantity: quantity, basisQuantity: basis);
    final estimate =
        values.estimateFor(id, quantity: quantity, basisQuantity: basis);
    final savedRange = saved.ranges[id];
    final relativeRange = savedRange ?? fallback?.ranges[id];
    final range = amount == null ? null : relativeRange?.apply(amount);
    return (
      amount: amount,
      estimate: estimate,
      range: range,
      source: estimate?.source ??
          (range == null
              ? null
              : savedRange == null
                  ? fallback?.rangeSource
                  : saved.rangeSource),
      fromCatalog: (useCatalogValue && (amount != null || estimate != null)) ||
          (range != null && savedRange == null),
    );
  }
}

NutrientTotals _sumNutrients(Iterable<FoodEntry> entries,
    Map<(String, String), CatalogNutrients> catalogValues) {
  final amounts = <NutrientId, double>{};
  final counts = <NutrientId, int>{};
  final estimatedAmounts = <NutrientId, double>{};
  final entriesEstimated = <NutrientId, int>{};
  final lowAmounts = <NutrientId, double>{};
  final highAmounts = <NutrientId, double>{};
  final estimateSources = <String>{};
  var entryCount = 0;
  final calories = CalorieSum();
  final caloriesLow = CalorieSum();
  final caloriesHigh = CalorieSum();
  var includesCatalogValues = false;

  void addBounds(NutrientId id, double low, double high) {
    lowAmounts.update(id, (sum) => sum + low, ifAbsent: () => low);
    highAmounts.update(id, (sum) => sum + high, ifAbsent: () => high);
  }

  for (final entry in entries) {
    entryCount++;
    final recovered = entry.recoveredNutrients;
    final display = FoodNutrientDisplay(
        entry.food,
        entry.quantity,
        recovered == null
            ? catalogValues[(entry.food.id, entry.food.unit)]
            : (
                nutrients: recovered,
                basisQuantity: entry.food.basisQuantity,
                unit: entry.food.unit
              ));
    final kcal = display.calories;
    final kcalRange = display.calorieRange;
    if (kcalRange != null) {
      includesCatalogValues |= kcalRange.fromCatalog;
      if (kcalRange.source case final source?) estimateSources.add(source);
    }
    calories.add(kcal);
    caloriesLow.add(kcalRange?.bounds.low ?? kcal);
    caloriesHigh.add(kcalRange?.bounds.high ?? kcal);
    for (final id in NutrientId.values) {
      final reading = display.nutrient(id);
      includesCatalogValues |= reading.fromCatalog;
      if (reading.source case final source?) estimateSources.add(source);
      final amount = reading.amount;
      if (amount != null) {
        amounts.update(id, (sum) => sum + amount, ifAbsent: () => amount);
        counts.update(id, (count) => count + 1, ifAbsent: () => 1);
        addBounds(
            id, reading.range?.low ?? amount, reading.range?.high ?? amount);
        continue;
      }
      final estimate = reading.estimate;
      if (estimate == null) continue;
      estimatedAmounts.update(id, (sum) => sum + estimate.value,
          ifAbsent: () => estimate.value);
      entriesEstimated.update(id, (count) => count + 1, ifAbsent: () => 1);
      addBounds(id, estimate.low, estimate.high);
    }
  }
  return NutrientTotals(
    calories: calories.value,
    entryCount: entryCount,
    includesCatalogValues: includesCatalogValues,
    estimateSources: Set.unmodifiable(estimateSources),
    amounts: Map.unmodifiable(amounts),
    entriesWithValue: Map.unmodifiable(counts),
    estimatedAmounts: Map.unmodifiable(estimatedAmounts),
    entriesEstimated: Map.unmodifiable(entriesEstimated),
    lowAmounts: Map.unmodifiable(lowAmounts),
    highAmounts: Map.unmodifiable(highAmounts),
    caloriesLow: caloriesLow.value,
    caloriesHigh: caloriesHigh.value,
  );
}
