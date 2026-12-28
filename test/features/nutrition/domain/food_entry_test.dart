import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';

void main() {
  FoodReference food({double quantity = 100, double calories = 150}) =>
      FoodReference(
        id: 'rice',
        name: '밥',
        unit: 'g',
        source: '식품성분표',
        basisQuantity: quantity,
        basisCalories: calories,
      );

  test('먹은 양에 비례해 kcal을 반올림한다', () {
    expect(food().caloriesFor(33), 50);
    expect(food().caloriesFor(200), 300);
    final entry = FoodEntry(
        id: 'entry',
        date: '2026-12-03',
        meal: 'lunch',
        food: food(),
        quantity: 33);
    expect(entry.calories, 50);
    expect(food(calories: 0).caloriesFor(250), 0);
  });

  test('반 kcal 경계는 섭취량과 합산 순서에 관계없이 올림한다', () {
    expect(food().caloriesFor(57), 86);
    expect(food(calories: 110).caloriesFor(115), 127);
    expect(food(calories: 165).caloriesFor(70), 116);
    expect(food(calories: 110).caloriesFor(114.9999), 126);
    final entries = [
      for (final grams in [3.0, 29.0, 18.0])
        FoodEntry(
            id: '$grams',
            date: '2026-12-03',
            meal: 'lunch',
            food: food(calories: 1),
            quantity: grams),
    ];
    expect(totalIntakeCalories(entries), 1);
    expect(totalIntakeCalories(entries.reversed), 1);
    final portions = [
      for (var i = 0; i < 8; i++)
        FoodEntry(
            id: '$i',
            date: '2026-12-03',
            meal: 'lunch',
            food: food(calories: i == 0 ? 350.2 : 15),
            quantity: i == 0 ? 100 : 26),
    ];
    expect(totalIntakeCalories(portions), 378);
    expect(totalIntakeCalories(portions.reversed), 378);
  });

  test('양과 기준량은 유한한 양수여야 한다', () {
    for (final value in [0.0, -1.0, double.nan, double.infinity]) {
      expect(() => food().caloriesFor(value), throwsArgumentError);
      expect(() => food(quantity: value).caloriesFor(1), throwsArgumentError);
    }
    for (final value in [-1.0, double.nan, double.infinity]) {
      expect(() => food(calories: value).caloriesFor(1), throwsArgumentError);
    }
    expect(() => food(calories: double.maxFinite).caloriesFor(double.maxFinite),
        throwsArgumentError);
  });

  test('날짜 형식과 실제 달력 날짜를 검증한다', () {
    expect(() => validateNutritionDate('2024-02-29'), returnsNormally);
    for (final date in [
      '2026-02-29',
      '2026-02-30',
      '2026-13-01',
      '2026-1-01',
      '2026-01-01T00:00:00',
      'bad'
    ]) {
      expect(() => validateNutritionDate(date), throwsArgumentError);
    }
  });

  test(
      'custom food validates supplied amounts and distinguishes zero from blank',
      () {
    final custom = FoodReference.custom(name: '음료', calories: 0, carbs: 0);
    expect(custom.nutrientAmountFor(NutrientId.carbs, 2), 0);
    expect(custom.nutrientAmountFor(NutrientId.protein, 2), isNull);
    expect(() => FoodReference.custom(name: ' ', calories: 100),
        throwsArgumentError);
    for (final invalid in [-1.0, double.nan, double.infinity]) {
      expect(() => FoodReference.custom(name: '음료', calories: invalid),
          throwsArgumentError);
      expect(
          () => FoodReference.custom(name: '음료', calories: 100, fat: invalid),
          throwsArgumentError);
    }
  });
}
