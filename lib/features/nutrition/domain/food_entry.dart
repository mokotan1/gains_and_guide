import 'food_search_filter.dart';

const nutritionMealCodes = {'breakfast', 'lunch', 'dinner', 'snack'};

/// 영양성분 기준량과 구분되는 1회량. 양의 단위는 식품의 unit과 같다.
class FoodServing {
  static const catalogSource = 'MFDS_CATALOG_REFERENCE';
  static const sources = {
    'DISH_ONE_SERVING',
    'NUTRI_AMOUNT_SERVING',
    catalogSource,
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
        _ => '내가 정한 1회량',
      };
}

/// 기록 당시의 식품 영양 기준. 변경되는 외부 검색 결과와 독립된 스냅샷이다.
class FoodReference {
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
  });

  double? get servingCalories {
    final portion = serving;
    return portion == null
        ? null
        : basisCalories * portion.quantity / basisQuantity;
  }

  int caloriesFor(double quantity) {
    if (!basisQuantity.isFinite || basisQuantity <= 0) {
      throw ArgumentError.value(basisQuantity, 'basisQuantity', '양수여야 합니다');
    }
    if (!basisCalories.isFinite || basisCalories < 0) {
      throw ArgumentError.value(basisCalories, 'basisCalories', '0 이상이어야 합니다');
    }
    if (!quantity.isFinite || quantity <= 0) {
      throw ArgumentError.value(quantity, 'quantity', '양수여야 합니다');
    }
    final result = basisCalories * (quantity / basisQuantity);
    if (!result.isFinite) {
      throw ArgumentError.value(quantity, 'quantity', '열량 계산 범위를 초과했습니다');
    }
    return result.round();
  }
}

class FoodEntry {
  final String id;
  final String date;
  final String meal;
  final FoodReference food;
  final double quantity;

  const FoodEntry({
    required this.id,
    required this.date,
    required this.meal,
    required this.food,
    required this.quantity,
  });

  int get calories => food.caloriesFor(quantity);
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
