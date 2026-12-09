import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';

void main() {
  const calcium = NutrientId.calcium;
  const protein = NutrientId.protein;
  const sample = [30, 10, 55, 15, '대표식품:치즈', 'm'];

  test('legacy flat snapshots preserve real zero and omit missing nutrients',
      () {
    final nutrients = FoodNutrients.fromJsonText('{"p":5.5,"ca":0}');
    expect(nutrients.toJson(), {'p': 5.5, 'ca': 0});
    expect(nutrients.kindOf(calcium), NutrientValueKind.measured);
    expect(nutrients.kindOf(NutrientId.iron), isNull);
    expect(nutrients.hasEstimates, isFalse);
  });

  test('estimates, source and all ranges survive a JSON round trip', () {
    final data = {
      'p': 4,
      '_e': {'ca': sample},
      '_r': {
        'kcal': [0.8, 1.2],
        'p': [0.5, 1.5]
      },
      '_rs': '대표식품:치즈',
    };
    final nutrients = FoodNutrients.fromJsonText(jsonEncode(data));
    expect(nutrients.toJson(), data);
    expect(nutrients.kindOf(calcium), NutrientValueKind.categoryEstimate);
    expect(nutrients.amountFor(calcium, quantity: 200, basisQuantity: 100),
        isNull);
    final estimate =
        nutrients.estimateFor(calcium, quantity: 200, basisQuantity: 100)!;
    expect(estimate.toJson(), [60, 20, 110, 15, '대표식품:치즈', 'm']);
    expect(estimate.categoryName, '치즈');
    expect(nutrients.ranges[protein]!.apply(4), (low: 2, high: 6));
    expect(
        nutrients.estimateFor(calcium, quantity: 0, basisQuantity: 100)!.value,
        0);
    expect(nutrients.estimateFor(calcium, quantity: 100, basisQuantity: 0),
        isNull);
    expect(
        nutrients.estimateFor(calcium,
            quantity: double.maxFinite, basisQuantity: 1),
        isNull);
  });

  test('measured zero wins even when an overlapping estimate is supplied', () {
    final estimate = NutrientEstimate.fromJson(sample)!;
    final nutrients = FoodNutrients({calcium: 0}, {calcium: estimate});
    expect(nutrients.hasEstimates, isFalse);
    expect(nutrients.kindOf(calcium), NutrientValueKind.measured);
    expect(nutrients.toJson(), {'ca': 0});
    expect(nutrients.estimateFor(calcium, quantity: 100, basisQuantity: 100),
        isNull);
    expect(
        FoodNutrients.fromJson({
          'ca': 0,
          '_e': {'ca': sample}
        }).toJson(),
        {'ca': 0});
  });

  test('malformed metadata does not replace usable measurements', () {
    final nutrients = FoodNutrients.fromJson({
      'p': 3,
      '_e': {
        'ca': [30, 10, 20, 15, '대표식품:치즈', 'm'],
        'fe': [3, 2, 4, double.infinity, '대표식품:치즈', 'm'],
        'va': [2, 1, 3, 15, '', 'l'],
      },
      '_r': {
        'p': [1.2, 2]
      },
    });
    expect(nutrients.toJson(), {'p': 3});
    expect(FoodNutrients.fromJsonText('broken'), FoodNutrients.empty);
  });

  test('merge preserves server estimates for gaps and favors actual values',
      () {
    final live = FoodNutrients.fromJson({
      '_e': {
        'ca': sample,
        'fi': [3, 1, 5, 11, '소분류:빵류', 'l']
      },
      '_r': {
        'kcal': [0.8, 1.3]
      },
      '_rs': '소분류:빵류',
    });
    final catalog = FoodNutrients.fromJson({
      'fi': 0,
      '_e': {
        'ca': [20, 12, 45, 19, '대표식품:치즈', 'm']
      },
      '_r': {
        'kcal': [0.9, 1.1],
        'p': [0.7, 1.4]
      },
      '_rs': '대표식품:치즈',
    });
    expect(
        live
            .withFallback(catalog,
                basisQuantity: 100, fallbackBasisQuantity: 100)
            .toJson(),
        {
          'fi': 0,
          '_e': {'ca': sample},
          '_r': {
            'kcal': [0.8, 1.3]
          },
          '_rs': '소분류:빵류',
        });
  });
}
