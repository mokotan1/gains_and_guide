import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrient_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/nutrient_reference.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('uses only matching catalog code and unit without writing meal data',
      () async {
    const date = '2026-12-09';
    const owner = 'a';
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final catalogDb =
        await openDatabase(inMemoryDatabasePath, singleInstance: false);
    final catalog = MfdsFoodCatalog(openDatabase: () async => catalogDb);
    addTearDown(catalog.close);
    await catalogDb.execute(
        'CREATE TABLE foods (code TEXT, basis REAL, unit TEXT, nutrients TEXT)');
    for (final (code, basis, nutrients) in [
      (
        'bagel',
        100,
        const FoodNutrients(
            {NutrientId.protein: 10, NutrientId.carbs: 55, NutrientId.fat: 2})
      ),
      (
        'egg',
        50,
        const FoodNutrients({
          NutrientId.protein: 7.45,
          NutrientId.carbs: .955,
          NutrientId.fat: 8.22
        })
      ),
    ]) {
      await catalogDb.insert('foods', {
        'code': code,
        'basis': basis,
        'unit': 'g',
        'nutrients': jsonEncode(nutrients.toJson()),
      });
    }
    final repo = NutritionRepository(helper);
    for (final (id, code, unit, basis, kcal, quantity) in [
      ('1', 'bagel', 'g', 100.0, 306.0, 120.0),
      ('2', 'egg', 'g', 200.0, 364.0, 100.0),
      ('3', 'bagel', 'ml', 100.0, 110.0, 100.0),
    ]) {
      await repo.saveEntry(
          owner,
          FoodEntry(
              id: id,
              date: date,
              meal: 'breakfast',
              quantity: quantity,
              food: FoodReference(
                  id: 'mfds:$code',
                  name: id,
                  unit: unit,
                  source: '기존 기록',
                  basisQuantity: basis,
                  basisCalories: kcal)));
    }
    final original = await db.query('food_entries');
    expect(original.map((row) => row['nutrients_json']), everyElement(isNull));
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity(owner)),
      nutritionRepositoryProvider.overrideWithValue(repo),
      mfdsFoodCatalogProvider.overrideWithValue(catalog),
      diaryWeightProvider.overrideWith((_, __) => null),
    ]);
    addTearDown(container.dispose);
    final result = await container.read(dailyNutritionProvider(date).future);
    for (final total in [result.day, result.byMeal['breakfast']!]) {
      expect(total.calories, closeTo(659.2, 1e-8));
      expect(total.caloriesLow, closeTo(659.2, 1e-8));
      expect(total.caloriesHigh, total.caloriesLow);
      expect(total.hasCalorieRange, isFalse);
      expect(total.includesCatalogValues, isTrue);
      expect(total.amount(NutrientId.protein), closeTo(26.9, 1e-8));
      expect(total.amount(NutrientId.carbs), closeTo(67.91, 1e-8));
      expect(total.amount(NutrientId.fat), closeTo(18.84, 1e-8));
      expect(total.isPartial(NutrientId.protein), isTrue);
    }
    expect(await db.query('food_entries'), original);
  });

  test('restores missing ranges and estimates with their catalog sources',
      () async {
    const date = '2026-12-09';
    const code = 'P123-305020100-0140';
    const category = '대표식품:기타 즉석식품';
    const catalogNutrients = FoodNutrients(
      {NutrientId.protein: 1, NutrientId.carbs: 6.02},
      {
        NutrientId.calcium: NutrientEstimate(
          value: 42,
          low: 13.2,
          high: 397,
          sampleCount: 23,
          source: category,
          confidence: EstimateConfidence.medium,
        ),
      },
      RelativeRange(.5, 1.68),
      {
        NutrientId.protein: RelativeRange(.5, 1.7),
        NutrientId.carbs: RelativeRange(.532, 1.82)
      },
      category,
    );
    final catalogDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final catalog = MfdsFoodCatalog(openDatabase: () async => catalogDb);
    addTearDown(catalog.close);
    await catalogDb.execute(
        'CREATE TABLE foods (code TEXT, basis REAL, unit TEXT, nutrients TEXT)');
    await catalogDb.insert('foods', {
      'code': code,
      'basis': 100,
      'unit': 'g',
      'nutrients': jsonEncode(catalogNutrients.toJson()),
    });
    const snapshot = FoodNutrients(
      {NutrientId.protein: 0},
      {
        NutrientId.carbs: NutrientEstimate(
          value: 3,
          low: 2,
          high: 4,
          sampleCount: 12,
          source: '소분류:저장 식품군',
          confidence: EstimateConfidence.low,
        ),
      },
      RelativeRange(.9, 1.1),
      {},
      '대표식품:저장 열량 범위',
    );
    final entries = [
      for (final (meal, unit, kcal, nutrients) in [
        ('breakfast', 'g', 25.0, FoodNutrients.empty),
        ('lunch', 'g', 25.0, catalogNutrients),
        ('dinner', 'g', 50.0, snapshot),
        ('snack', 'ml', 25.0, FoodNutrients.empty),
      ])
        FoodEntry(
          id: meal,
          date: date,
          meal: meal,
          quantity: 100,
          food: FoodReference(
            id: 'mfds:$code',
            name: '방울토마토',
            unit: unit,
            source: '기존 기록',
            basisQuantity: 100,
            basisCalories: kcal,
            nutrients: nutrients,
          ),
        ),
    ];
    final container = ProviderContainer(overrides: [
      foodEntriesProvider.overrideWith((_, __) => entries),
      mfdsFoodCatalogProvider.overrideWithValue(catalog),
      diaryWeightProvider.overrideWith((_, __) => null),
    ]);
    addTearDown(container.dispose);

    final totals = await container.read(dailyNutritionProvider(date).future);
    final legacy = totals.byMeal['breakfast']!;
    final current = totals.byMeal['lunch']!;
    expect(legacy.includesCatalogValues, isTrue);
    expect(current.includesCatalogValues, isFalse);
    for (final total in [legacy, current]) {
      expect(total.calories, 25);
      expect(total.caloriesLow, 12.5);
      expect(total.caloriesHigh, closeTo(42, 1e-8));
      expect(total.amount(NutrientId.protein), 1);
      expect(total.lowAmounts[NutrientId.protein], .5);
      expect(total.highAmounts[NutrientId.protein], 1.7);
      expect(total.estimatedAmounts[NutrientId.calcium], 42);
      expect(total.lowAmounts[NutrientId.calcium], 13.2);
      expect(total.highAmounts[NutrientId.calcium], 397);
      expect(total.estimateSources, {category});
    }
    final saved = totals.byMeal['dinner']!;
    expect(saved.calories, 50);
    expect(saved.caloriesLow, 45);
    expect(saved.caloriesHigh, closeTo(55, 1e-8));
    expect(saved.amount(NutrientId.protein), 0);
    expect(saved.amount(NutrientId.carbs), isNull);
    expect(saved.estimatedAmounts[NutrientId.carbs], 3);
    expect(saved.estimateSources, {
      category,
      '소분류:저장 식품군',
      '대표식품:저장 열량 범위',
    });
    final unmatched = totals.byMeal['snack']!;
    expect(unmatched.includesCatalogValues, isFalse);
    expect(unmatched.hasCalorieRange, isFalse);
    expect(unmatched.estimateSources, isEmpty);
    expect(unmatched.combinedAmount(NutrientId.calcium), isNull);
    expect(entries.first.food.nutrients.isEmpty, isTrue);
    expect(entries[2].food.nutrients, same(snapshot));
  });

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
    expect(day.calories, 262.5);
    expect(day.caloriesLow, closeTo(250, 1e-8));
    expect(day.caloriesHigh, closeTo(275, 1e-8));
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
    expect(lunch.caloriesHigh, closeTo(75, 1e-8));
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
    expect(totals.proteinTargetNote, '체중 85kg × 1.6g · 체성분 기록 $date');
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
