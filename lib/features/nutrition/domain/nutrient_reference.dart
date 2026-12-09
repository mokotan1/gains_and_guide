import 'food_nutrients.dart';

const sodiumAdequateIntake = NutrientReference(1500, '충분');
const sodiumReductionThreshold = NutrientReference(
  2300,
  '줄이기 기준',
  isLimit: true,
);

/// 2025 한국인 영양소 섭취기준 중 남성 19–29세의 일일 기준.
const defaultNutrientReferences = {
  NutrientId.protein: NutrientReference(65, '권장'),
  NutrientId.fiber: NutrientReference(30, '충분'),
  NutrientId.sodium: sodiumReductionThreshold,
  NutrientId.calcium: NutrientReference(800, '권장'),
  NutrientId.iron: NutrientReference(8, '권장'),
  NutrientId.phosphorus: NutrientReference(650, '권장'),
  NutrientId.potassium: NutrientReference(3500, '충분'),
  NutrientId.vitaminA: NutrientReference(800, '권장'),
  NutrientId.thiamin: NutrientReference(1.2, '권장'),
  NutrientId.riboflavin: NutrientReference(1.5, '권장'),
  NutrientId.niacin: NutrientReference(
    14,
    '권장',
    unit: 'mg NE',
    note: '식약처 니아신 값(mg)을 mg NE 기준과 비교한 근사치예요.',
  ),
  NutrientId.vitaminC: NutrientReference(100, '권장'),
  NutrientId.vitaminD: NutrientReference(10, '충분'),
};

const proteinTargetGramsPerKg = 1.6;

double? proteinTargetForWeight(double? kg) {
  if (kg == null || !kg.isFinite || kg <= 0) return null;
  final target = kg * proteinTargetGramsPerKg;
  return target.isFinite ? target : null;
}
