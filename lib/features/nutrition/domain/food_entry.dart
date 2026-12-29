import 'package:uuid/uuid.dart';

import 'food_nutrients.dart';
import 'food_search_filter.dart';

const nutritionMealCodes = {'breakfast', 'lunch', 'dinner', 'snack'};

/// 영양성분 기준량과 구분되는 1회량. 양의 단위는 식품의 unit과 같다.
class FoodServing {
  static const labelSource = 'SCANNED_LABEL';
  static const catalogSource = 'MFDS_CATALOG_REFERENCE';
  static const sources = {
    'DISH_ONE_SERVING',
    'NUTRI_AMOUNT_SERVING',
    catalogSource,
    labelSource,
    'user',
  };

  final double quantity;
  final String description;
  final String source;

  const FoodServing({
    required this.quantity,
    required this.description,
    required this.source,
  });

  bool get isUserDefined => source == 'user';
  String get label => switch (source) {
        'DISH_ONE_SERVING' => '1회분량 참고량',
        'NUTRI_AMOUNT_SERVING' => '1회 섭취참고량',
        catalogSource => '1인분 참고량',
        labelSource => '영양표 기준량',
        _ => '내가 정한 1회량',
      };
}

/// 기록 당시의 식품 영양 기준. 변경되는 외부 검색 결과와 독립된 스냅샷이다.
class FoodReference {
  static const labelSource = '제품 영양표시 확인';
  static const customSource = 'user_custom';

  final String id;
  final String name;
  final String unit;
  final String source;
  final double basisQuantity;
  final double basisCalories;
  final String? manufacturer;
  final String? sourceDate;
  final FoodServing? serving;
  final Set<FoodGroup> groups;
  final Set<ConvenienceStore> stores;

  /// 영양성분(기준량 basisQuantity당). 원문 수치와 분류 추정치를 구분한다.
  final FoodNutrients nutrients;

  const FoodReference({
    required this.id,
    required this.name,
    required this.unit,
    required this.source,
    required this.basisQuantity,
    required this.basisCalories,
    this.manufacturer,
    this.sourceDate,
    this.serving,
    this.groups = const {},
    this.stores = const {},
    this.nutrients = FoodNutrients.empty,
  });

  factory FoodReference.custom({
    String? id,
    required String name,
    required double calories,
    double? protein,
    double? carbs,
    double? fat,
    double? sodium,
  }) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError.value(name, 'name', '음식 이름을 입력해 주세요');
    }
    if (!calories.isFinite || calories < 0 || calories > 2147483647) {
      throw ArgumentError.value(calories, 'calories', '열량을 확인해 주세요');
    }
    final amounts = {
      if (protein != null) NutrientId.protein: protein,
      if (carbs != null) NutrientId.carbs: carbs,
      if (fat != null) NutrientId.fat: fat,
      if (sodium != null) NutrientId.sodium: sodium,
    };
    for (final amount in amounts.entries) {
      if (!amount.value.isFinite || amount.value < 0) {
        throw ArgumentError.value(amount.value, amount.key.name, '0 이상이어야 합니다');
      }
    }
    return FoodReference(
      id: id ?? 'custom:${const Uuid().v4()}',
      name: cleanName,
      source: customSource,
      unit: '회',
      basisQuantity: 1,
      basisCalories: calories,
      serving:
          const FoodServing(quantity: 1, description: '1회', source: 'user'),
      nutrients: FoodNutrients(Map.unmodifiable(amounts)),
    );
  }

  double? nutrientAmountFor(NutrientId id, double quantity) =>
      nutrients.amountFor(id, quantity: quantity, basisQuantity: basisQuantity);

  FoodReference withNutrients(FoodNutrients values) => FoodReference(
        id: id,
        name: name,
        unit: unit,
        source: source,
        basisQuantity: basisQuantity,
        basisCalories: basisCalories,
        manufacturer: manufacturer,
        sourceDate: sourceDate,
        serving: serving,
        groups: groups,
        stores: stores,
        nutrients: values,
      );

  double? get servingCalories {
    final portion = serving;
    return portion == null
        ? null
        : scaledCalories(basisCalories, portion.quantity, basisQuantity);
  }

  int caloriesFor(double quantity) => unroundedCaloriesFor(quantity).round();

  double unroundedCaloriesFor(double quantity) {
    if (!basisQuantity.isFinite || basisQuantity <= 0) {
      throw ArgumentError.value(basisQuantity, 'basisQuantity', '양수여야 합니다');
    }
    if (!basisCalories.isFinite || basisCalories < 0) {
      throw ArgumentError.value(basisCalories, 'basisCalories', '0 이상이어야 합니다');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError.value(quantity, 'quantity', '양수여야 합니다');
    }
    final result = scaledCalories(basisCalories, quantity, basisQuantity);
    if (!result.isFinite) {
      throw ArgumentError.value(quantity, 'quantity', '열량 계산 범위를 초과했습니다');
    }
    return result;
  }
}

class FoodEntry {
  final FoodNutrients? recoveredNutrients;
  final String id;
  final String date;
  final String meal;
  final FoodReference food;
  final double quantity;

  const FoodEntry({
    this.recoveredNutrients,
    required this.id,
    required this.date,
    required this.meal,
    required this.food,
    required this.quantity,
  });

  int get calories => unroundedCalories.round();

  double get unroundedCalories => food.unroundedCaloriesFor(quantity);

  double? nutrientAmount(NutrientId id) => food.nutrientAmountFor(id, quantity);

  NutrientEstimate? nutrientEstimate(NutrientId id) => food.nutrients
      .estimateFor(id, quantity: quantity, basisQuantity: food.basisQuantity);
}

// Decimal halves can land one binary rounding step below the boundary.
// Preserve fractional calories until the final display or daily total.
double stabilizeCalories(double value) {
  if (!value.isFinite || value >= 4503599627370496) return value;
  final half = value.floorToDouble() + .5;
  return value < half && half - value <= value.abs() * 4.440892098500626e-16
      ? half
      : value;
}

double scaledCalories(double kcal, double quantity, double basis) {
  final product = kcal * quantity;
  return stabilizeCalories(
      product.isFinite ? product / basis : kcal * (quantity / basis));
}

/// Kahan summation keeps small portions from moving the daily total below .5.
class CalorieSum {
  double _sum = 0;
  double _error = 0;

  void add(double value) {
    final adjusted = value - _error;
    final next = _sum + adjusted;
    _error = (next - _sum) - adjusted;
    _sum = next;
  }

  double get value => stabilizeCalories(_sum);
}

int totalIntakeCalories(Iterable<FoodEntry> entries) {
  final calories = CalorieSum();
  for (final entry in entries) {
    calories.add(entry.unroundedCalories);
  }
  return calories.value.round();
}

/// SQLite의 문자열 날짜 비교가 실제 날짜 순서와 같도록 정규 형식을 강제한다.
void validateNutritionDate(String date) {
  final parsed = DateTime.tryParse(date);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
      parsed == null ||
      parsed.year.toString().padLeft(4, '0') != date.substring(0, 4) ||
      parsed.month.toString().padLeft(2, '0') != date.substring(5, 7) ||
      parsed.day.toString().padLeft(2, '0') != date.substring(8, 10)) {
    throw ArgumentError.value(date, 'date', 'YYYY-MM-DD 실제 날짜여야 합니다');
  }
}
