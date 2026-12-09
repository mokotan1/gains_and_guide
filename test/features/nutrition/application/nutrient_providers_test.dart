import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrient_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/nutrient_reference.dart';

class _BodyProfile extends Fake implements BodyProfileRepository {
  _BodyProfile(this.weight);

  double? weight;
  bool readFailed = false;

  @override
  Future<Map<String, dynamic>?> getProfile() async {
    if (readFailed) throw StateError('Profile unavailable');
    return {'weight': weight};
  }
}

void main() {
  test('daily and meal bands add measured values and scaled estimates',
      () async {
    const date = '2026-12-09';
    const food = FoodReference(
      id: 'food',
      name: '식품',
      unit: 'g',
      source: '식약처',
      basisQuantity: 100,
      basisCalories: 125,
      nutrients: FoodNutrients(
        {NutrientId.protein: 10, NutrientId.vitaminA: 0},
        {
          NutrientId.calcium: NutrientEstimate(
            value: 30,
            low: 12,
            high: 50,
            sampleCount: 20,
            source: '대표식품:쌀밥',
            confidence: EstimateConfidence.medium,
          ),
        },
        RelativeRange(0.8, 1.2),
        {NutrientId.protein: RelativeRange(0.5, 2)},
      ),
    );
    final custom =
        FoodReference.custom(name: '기존 음식', calories: 200, protein: 5);
    final container = ProviderContainer(overrides: [
      foodEntriesProvider.overrideWith((_, __) => [
            const FoodEntry(
                id: 'a', date: date, meal: 'lunch', food: food, quantity: 50),
            FoodEntry(
                id: 'b', date: date, meal: 'snack', food: custom, quantity: 1),
          ]),
      bodyCompositionProvider.overrideWith((_, __) => null),
      bodyProfileRepositoryProvider.overrideWithValue(_BodyProfile(null)),
    ]);
    addTearDown(container.dispose);

    final totals = await container.read(dailyNutritionProvider(date).future);
    final day = totals.day;
    expect(day.calories, 263);
    expect(day.caloriesLow, closeTo(250.4, 1e-8));
    expect(day.caloriesHigh, closeTo(275.6, 1e-8));
    expect(day.amount(NutrientId.protein), 10);
    expect(day.lowAmounts[NutrientId.protein], 7.5);
    expect(day.highAmounts[NutrientId.protein], 15);
    expect(day.lowAmounts[NutrientId.vitaminA], 0);
    expect(day.amount(NutrientId.calcium), isNull);
    expect(day.combinedAmount(NutrientId.calcium), 15);
    expect(day.estimatedAmounts[NutrientId.calcium], 15);
    expect(day.lowAmounts[NutrientId.calcium], 6);
    expect(day.highAmounts[NutrientId.calcium], 25);
    expect(day.entriesEstimated[NutrientId.calcium], 1);
    expect(day.hasEstimate(NutrientId.calcium), isTrue);
    expect(day.isPartial(NutrientId.calcium), isTrue);
    final lunch = totals.byMeal['lunch']!;
    expect(lunch.isPartial(NutrientId.calcium), isFalse);
    expect(lunch.isUnknown(NutrientId.calcium), isFalse);
    expect(lunch.caloriesHigh, closeTo(75.6, 1e-8));
  });

  test('scales meals, preserves source zero, and refreshes on diary revision',
      () async {
    const date = '2026-12-09';
    const porridge = FoodReference(
      id: 'porridge',
      name: '흰죽',
      unit: 'ml',
      source: '식약처',
      basisQuantity: 100,
      basisCalories: 64,
      nutrients: FoodNutrients({
        NutrientId.protein: 1.2,
        NutrientId.fat: 0.28,
        NutrientId.carbs: 13.49,
        NutrientId.sodium: 130,
        NutrientId.vitaminA: 0,
      }),
    );
    final egg =
        FoodReference.custom(name: '계란', calories: 90, protein: 6, fat: 5);
    var entries = [
      const FoodEntry(
          id: 'first',
          date: date,
          meal: 'breakfast',
          food: porridge,
          quantity: 200),
      FoodEntry(
          id: 'egg', date: date, meal: 'breakfast', food: egg, quantity: 2),
      const FoodEntry(
        id: 'legacy',
        date: date,
        meal: 'lunch',
        quantity: 50,
        food: FoodReference(
            id: 'legacy',
            name: '기존 기록',
            unit: 'g',
            source: '식약처',
            basisQuantity: 100,
            basisCalories: 200),
      ),
    ];
    var bodyReadFailed = false;
    final profile = _BodyProfile(70);
    final container = ProviderContainer(overrides: [
      foodEntriesProvider.overrideWith((ref, _) {
        ref.watch(nutritionRevisionProvider);
        return entries;
      }),
      bodyCompositionProvider.overrideWith((ref, _) {
        ref.watch(nutritionRevisionProvider);
        if (bodyReadFailed) throw StateError('Measurements unavailable');
        return const BodyCompositionMeasurement(date: date, weightKg: 85);
      }),
      bodyProfileRepositoryProvider.overrideWithValue(profile),
    ]);
    addTearDown(container.dispose);
    final provider = dailyNutritionProvider(date);
    container.listen(provider, (_, __) {});

    final totals = await container.read(provider.future);
    expect(totals.date, date);
    expect(totals.day.entryCount, 3);
    expect(totals.day.calories, 408);
    expect(totals.day.amount(NutrientId.protein), closeTo(14.4, 0.001));
    expect(totals.day.entriesWithValue[NutrientId.protein], 2);
    expect(totals.day.isPartial(NutrientId.protein), isTrue);
    expect(totals.day.amount(NutrientId.sodium), 260);
    expect(totals.day.amount(NutrientId.vitaminA), 0);
    expect(totals.day.isUnknown(NutrientId.vitaminA), isFalse);
    expect(totals.day.isUnknown(NutrientId.vitaminC), isTrue);
    expect(totals.day.amount(NutrientId.vitaminC), isNull);
    final breakfast = totals.byMeal['breakfast']!;
    expect(breakfast.calories, 308);
    expect(breakfast.isPartial(NutrientId.protein), isFalse);
    expect(breakfast.isPartial(NutrientId.sodium), isTrue);
    expect(breakfast.amount(NutrientId.carbs), 26.98);
    expect(breakfast.amount(NutrientId.fat), closeTo(10.56, 0.001));
    expect(totals.byMeal['lunch']!.isUnknown(NutrientId.protein), isTrue);
    expect(totals.byMeal['dinner']!.entryCount, 0);
    expect(totals.proteinTargetGrams, 136);
    expect(totals.proteinTargetNote, '체중 85kg × 1.6g');
    expect(totals.references[NutrientId.sodium]!.amount, 2300);
    expect(totals.references[NutrientId.sodium]!.isLimit, isTrue);
    expect(totals.sodiumAdequateReference!.amount, 1500);
    expect(totals.sodiumAdequateReference!.isLimit, isFalse);
    expect(totals.references[NutrientId.niacin]!.unit, 'mg NE');
    expect(totals.references[NutrientId.niacin]!.note, contains('근사치'));
    expect(totals.references[NutrientId.sugar], isNull);
    expect(totals.references[NutrientId.saturatedFat], isNull);

    entries = [entries.first];
    bodyReadFailed = true;
    container.read(nutritionRevisionProvider.notifier).state++;
    final refreshed = await container.read(provider.future);
    expect(refreshed.day.entryCount, 1);
    expect(refreshed.day.calories, 128);
    expect(refreshed.day.isPartial(NutrientId.protein), isFalse);
    expect(refreshed.proteinTargetGrams, 112);

    profile.readFailed = true;
    container.read(nutritionRevisionProvider.notifier).state++;
    final unknownWeight = await container.read(provider.future);
    expect(unknownWeight.proteinTargetGrams, isNull);
    expect(unknownWeight.day.calories, 128);
    expect(unknownWeight.day.amount(NutrientId.protein), 2.4);
    expect(unknownWeight.proteinTargetNote, isNull);
    expect(unknownWeight.references[NutrientId.protein]!.amount, 65);
  });

  test('training target accepts only usable body weights', () {
    for (final weight in [null, 0.0, -1.0, double.nan, double.infinity]) {
      expect(proteinTargetForWeight(weight), isNull);
    }
    expect(proteinTargetForWeight(85), 136);
  });
}
