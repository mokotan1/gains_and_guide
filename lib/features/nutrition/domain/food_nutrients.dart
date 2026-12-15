import 'dart:convert';
import 'dart:math' as math;

// Shared interface for food nutrient analysis (2026-12-09).
// Supervisor-written. Run 1 (data) owns this file and may ADD members, but must
// not rename/remove anything declared here: Run 2 (UI) codes against it.

enum NutrientGroup { macro, fatDetail, vitamin, mineral, other }

/// Whole percentages of protein, carbohydrate and fat energy (4/4/9 kcal/g).
/// A missing macro or zero total energy has no complete composition.
Map<NutrientId, int>? macroEnergyPercentages(
    double? Function(NutrientId) amount) {
  const factors = {
    NutrientId.protein: 4,
    NutrientId.carbs: 4,
    NutrientId.fat: 9,
  };
  final grams = <NutrientId, double>{};
  for (final id in factors.keys) {
    final value = amount(id);
    if (value == null || !value.isFinite || value < 0) return null;
    grams[id] = value;
  }
  final largest = grams.values.reduce(math.max);
  if (largest == 0) return null;

  // Scale before multiplying to avoid overflow with large input values.
  final energy = {
    for (final id in factors.keys) id: (grams[id]! / largest) * factors[id]!,
  };
  final total = energy.values.reduce((a, b) => a + b);
  final shares = {for (final id in factors.keys) id: energy[id]! / total * 100};
  final whole = {for (final id in factors.keys) id: shares[id]!.floor()};
  final remaining = 100 - whole.values.reduce((a, b) => a + b);
  final byRemainder = factors.keys.toList()
    ..sort((a, b) {
      final order = (shares[b]! - whole[b]!).compareTo(shares[a]! - whole[a]!);
      return order == 0 ? a.index.compareTo(b.index) : order;
    });
  for (final id in byRemainder.take(remaining)) {
    whole[id] = whole[id]! + 1;
  }
  return whole;
}

/// MFDS 식품영양성분 columns we keep. [code] is the short JSON key used in the
/// bundled catalog's `nutrients` column and in food_entries snapshots.
/// A missing top-level key means "not provided by the source". Category
/// estimates are stored separately.
enum NutrientId {
  protein('p', '단백질', 'g', NutrientGroup.macro),
  fat('f', '지방', 'g', NutrientGroup.macro),
  carbs('c', '탄수화물', 'g', NutrientGroup.macro),
  sugar('su', '당류', 'g', NutrientGroup.macro),
  fiber('fi', '식이섬유', 'g', NutrientGroup.macro),
  saturatedFat('sf', '포화지방', 'g', NutrientGroup.fatDetail),
  transFat('tf', '트랜스지방', 'g', NutrientGroup.fatDetail),
  cholesterol('ch', '콜레스테롤', 'mg', NutrientGroup.fatDetail),
  sodium('na', '나트륨', 'mg', NutrientGroup.mineral),
  calcium('ca', '칼슘', 'mg', NutrientGroup.mineral),
  iron('fe', '철', 'mg', NutrientGroup.mineral),
  phosphorus('ph', '인', 'mg', NutrientGroup.mineral),
  potassium('k', '칼륨', 'mg', NutrientGroup.mineral),
  vitaminA('va', '비타민 A', 'μg RAE', NutrientGroup.vitamin),
  retinol('re', '레티놀', 'μg', NutrientGroup.vitamin),
  betaCarotene('bc', '베타카로틴', 'μg', NutrientGroup.vitamin),
  thiamin('b1', '비타민 B1(티아민)', 'mg', NutrientGroup.vitamin),
  riboflavin('b2', '비타민 B2(리보플라빈)', 'mg', NutrientGroup.vitamin),
  niacin('b3', '비타민 B3(니아신)', 'mg', NutrientGroup.vitamin),
  vitaminC('vc', '비타민 C', 'mg', NutrientGroup.vitamin),
  vitaminD('vd', '비타민 D', 'μg', NutrientGroup.vitamin),
  water('w', '수분', 'g', NutrientGroup.other),
  ash('as', '회분', 'g', NutrientGroup.other);

  const NutrientId(this.code, this.label, this.unit, this.group);
  final String code;
  final String label;
  final String unit;
  final NutrientGroup group;

  static NutrientId? fromCode(String code) {
    for (final id in values) {
      if (id.code == code) return id;
    }
    return null;
  }
}

/// Nutrient amounts per one FoodReference.basisQuantity (e.g. per 100 g).
/// Immutable value; absent key = not provided by the source.
/// [estimates] hold category estimates ONLY for nutrients absent from
/// [perBasis]; measured values are never overwritten.
class FoodNutrients {
  const FoodNutrients([
    this.perBasis = const {},
    this.estimates = const {},
    this.kcalRange,
    this.ranges = const {},
    this.rangeSource,
  ]);
  static const empty = FoodNutrients();

  final Map<NutrientId, double> perBasis;
  final Map<NutrientId, NutrientEstimate> estimates;
  final RelativeRange? kcalRange;
  final Map<NutrientId, RelativeRange> ranges;
  final String? rangeSource;

  bool get isEmpty =>
      perBasis.isEmpty &&
      estimates.isEmpty &&
      kcalRange == null &&
      ranges.isEmpty;
  bool has(NutrientId id) => perBasis.containsKey(id);
  bool get hasEstimates => estimates.keys.any((id) => !has(id));

  NutrientValueKind? kindOf(NutrientId id) {
    if (perBasis.containsKey(id)) return NutrientValueKind.measured;
    if (estimates.containsKey(id)) return NutrientValueKind.categoryEstimate;
    return null;
  }

  static double? _factor(double quantity, double basisQuantity) {
    if (!basisQuantity.isFinite ||
        basisQuantity <= 0 ||
        !quantity.isFinite ||
        quantity < 0) {
      return null;
    }
    final factor = quantity / basisQuantity;
    return factor.isFinite ? factor : null;
  }

  /// MEASURED amount for [quantity] (same unit as basisQuantity); null if the
  /// source did not provide it. Estimates are never returned here.
  double? amountFor(NutrientId id,
      {required double quantity, required double basisQuantity}) {
    final base = perBasis[id];
    final f = _factor(quantity, basisQuantity);
    if (base == null || f == null) return null;
    final amount = base * f;
    return amount.isFinite && amount >= 0 ? amount : null;
  }

  /// Category estimate scaled to [quantity]; null when measured or unknown.
  NutrientEstimate? estimateFor(NutrientId id,
      {required double quantity, required double basisQuantity}) {
    if (perBasis.containsKey(id)) return null;
    final e = estimates[id];
    final f = _factor(quantity, basisQuantity);
    if (e == null || f == null) return null;
    final estimate = e.scaled(f);
    return estimate.value.isFinite &&
            estimate.low.isFinite &&
            estimate.high.isFinite
        ? estimate
        : null;
  }

  /// Fill gaps using another reference to the same food and basis unit.
  FoodNutrients withFallback(FoodNutrients fallback,
      {required double basisQuantity, required double fallbackBasisQuantity}) {
    if (fallback.isEmpty ||
        _factor(basisQuantity, fallbackBasisQuantity) == null) {
      return this;
    }
    final measured = {...perBasis};
    for (final id in fallback.perBasis.keys) {
      if (measured.containsKey(id)) continue;
      final amount = fallback.amountFor(id,
          quantity: basisQuantity, basisQuantity: fallbackBasisQuantity);
      if (amount != null) measured[id] = amount;
    }
    final mergedEstimates = {...estimates}
      ..removeWhere((id, _) => measured.containsKey(id));
    for (final id in fallback.estimates.keys) {
      if (measured.containsKey(id) || mergedEstimates.containsKey(id)) continue;
      final estimate = fallback.estimateFor(id,
          quantity: basisQuantity, basisQuantity: fallbackBasisQuantity);
      if (estimate != null) mergedEstimates[id] = estimate;
    }
    // A single source describes the whole range map. Only combine bands
    // when their source is the same or the live response has no bands.
    final hasRanges = kcalRange != null || ranges.isNotEmpty;
    final useFallbackRanges = !hasRanges || rangeSource == fallback.rangeSource;
    return FoodNutrients(
      Map.unmodifiable(measured),
      Map.unmodifiable(mergedEstimates),
      kcalRange ?? (useFallbackRanges ? fallback.kcalRange : null),
      useFallbackRanges
          ? Map.unmodifiable({...fallback.ranges, ...ranges})
          : ranges,
      hasRanges ? rangeSource : fallback.rangeSource,
    );
  }

  Map<String, Object> toJson() {
    final out = <String, Object>{
      for (final e in perBasis.entries) e.key.code: e.value,
    };
    if (hasEstimates) {
      out['_e'] = {
        for (final e in estimates.entries)
          if (!has(e.key)) e.key.code: e.value.toJson(),
      };
    }
    if (kcalRange != null || ranges.isNotEmpty) {
      out['_r'] = {
        if (kcalRange != null) 'kcal': kcalRange!.toJson(),
        for (final e in ranges.entries) e.key.code: e.value.toJson(),
      };
    }
    if (rangeSource != null) out['_rs'] = rangeSource!;
    return out;
  }

  factory FoodNutrients.fromJson(Object? json) {
    if (json is! Map) return empty;
    final measured = <NutrientId, double>{};
    final est = <NutrientId, NutrientEstimate>{};
    final rng = <NutrientId, RelativeRange>{};
    RelativeRange? kcal;
    String? rs;
    json.forEach((key, value) {
      if (key is! String) return;
      if (key == '_e' && value is Map) {
        value.forEach((k, v) {
          final id = k is String ? NutrientId.fromCode(k) : null;
          final e = NutrientEstimate.fromJson(v);
          if (id != null && e != null) est[id] = e;
        });
        return;
      }
      if (key == '_r' && value is Map) {
        value.forEach((k, v) {
          final r = RelativeRange.fromJson(v);
          if (r == null) return;
          if (k == 'kcal') {
            kcal = r;
          } else {
            final id = k is String ? NutrientId.fromCode(k) : null;
            if (id != null) rng[id] = r;
          }
        });
        return;
      }
      if (key == '_rs' && value is String && value.isNotEmpty) {
        rs = value;
        return;
      }
      final id = NutrientId.fromCode(key);
      if (id != null && value is num && value.isFinite && value >= 0) {
        measured[id] = value.toDouble();
      }
    });
    est.removeWhere((id, _) => measured.containsKey(id));
    if (measured.isEmpty && est.isEmpty && kcal == null && rng.isEmpty) {
      return empty;
    }
    return FoodNutrients(Map.unmodifiable(measured), Map.unmodifiable(est),
        kcal, Map.unmodifiable(rng), rs);
  }

  factory FoodNutrients.fromJsonText(Object? value) {
    if (value is! String || value.isEmpty) return empty;
    try {
      return FoodNutrients.fromJson(jsonDecode(value));
    } on FormatException {
      return empty;
    }
  }
}

/// Sum over food entries. [amounts]/[entriesWithValue] are MEASURED only.
/// Category estimates are summed separately so the UI can badge "추정 포함".
class NutrientTotals {
  const NutrientTotals({
    this.calories = 0,
    this.entryCount = 0,
    this.includesCatalogValues = false,
    this.estimateSources = const {},
    this.amounts = const {},
    this.entriesWithValue = const {},
    this.estimatedAmounts = const {},
    this.lowAmounts = const {},
    this.highAmounts = const {},
    this.entriesEstimated = const {},
    double? caloriesLow,
    double? caloriesHigh,
  })  : caloriesLow = caloriesLow ?? calories,
        caloriesHigh = caloriesHigh ?? calories;

  final double calories;
  final int entryCount;
  final bool includesCatalogValues;
  final Set<String> estimateSources;
  final Map<NutrientId, double> amounts;
  final Map<NutrientId, int> entriesWithValue;

  /// Sum of estimate medians for entries lacking a measured value.
  final Map<NutrientId, double> estimatedAmounts;

  /// Range of the combined total: measured values (× their category range when
  /// one exists) plus estimate p10/p90.
  final Map<NutrientId, double> lowAmounts;
  final Map<NutrientId, double> highAmounts;
  final Map<NutrientId, int> entriesEstimated;
  final double caloriesLow;
  final double caloriesHigh;

  bool get hasCalorieRange => caloriesLow < caloriesHigh;

  /// MEASURED total only.
  double? amount(NutrientId id) => amounts[id];

  /// Measured + estimated median; null if neither exists.
  double? combinedAmount(NutrientId id) {
    final m = amounts[id];
    final e = estimatedAmounts[id];
    if (m == null && e == null) return null;
    return (m ?? 0) + (e ?? 0);
  }

  bool hasEstimate(NutrientId id) => (entriesEstimated[id] ?? 0) > 0;

  /// True when some entries have neither a measured value nor an estimate for
  /// [id] (the combined total is a lower bound).
  bool isPartial(NutrientId id) =>
      entryCount > 0 &&
      (entriesWithValue[id] ?? 0) + (entriesEstimated[id] ?? 0) < entryCount;

  /// True when no entry provides [id] at all (neither measured nor estimate).
  bool isUnknown(NutrientId id) =>
      (entriesWithValue[id] ?? 0) == 0 && (entriesEstimated[id] ?? 0) == 0;
}

/// Reference daily intake shown next to totals (% bars).
/// kind: '권장' (RNI), '충분' (AI), '상한' (limit to stay under), '목표'.
class NutrientReference {
  const NutrientReference(this.amount, this.kind,
      {this.isLimit = false, this.unit, this.note});
  final double amount;
  final String kind;
  final bool isLimit;
  final String? unit;
  final String? note;
}

class DailyNutrition {
  const DailyNutrition({
    required this.date,
    required this.day,
    this.byMeal = const {},
    this.references = const {},
    this.sodiumAdequateReference,
    this.proteinTargetGrams,
    this.proteinTargetNote,
  });

  final String date;
  final NutrientTotals day;

  /// Keys: breakfast / lunch / dinner / snack.
  final Map<String, NutrientTotals> byMeal;

  /// Reference intakes (2025 한국인 영양소 섭취기준, 남성 19–29세 기본값).
  final Map<NutrientId, NutrientReference> references;

  /// Sodium's adequate intake alongside its risk-reduction threshold.
  final NutrientReference? sodiumAdequateReference;

  static const estimateNote = '추정 · 식약처 DB 기준값 · 실제 조리/브랜드에 따라 다름';

  /// Training-oriented protein target (1.6 g/kg of latest body weight) when
  /// weight is known; note explains the basis, e.g. '체중 85kg × 1.6g'.
  final double? proteinTargetGrams;
  final String? proteinTargetNote;
}

// ---------------------------------------------------------------------------
// v1.2.12 additions (supervisor-written shared interface, 2026-12-09).
// Category estimates for missing nutrients + category ranges for kcal/macros.
// JSON (same object as the measured map, so old readers ignore it):
//   {"p": 9.5, ...measured...,
//    "_e": {"ca": [median, p10, p90, n, "대표식품:치즈" , "m"], ...},   // estimates per basis
//    "_r": {"kcal": [0.88, 1.14], "p": [0.8, 1.2], "f": [...], "c": [...]},  // relative IQR multipliers
//    "_rs": "대표식품:치즈"}                                              // range source
// conf codes: "m" = medium (대표식품 group, n>=10), "l" = low (소분류 or n<10).
// ---------------------------------------------------------------------------

enum NutrientValueKind { measured, categoryEstimate }

enum EstimateConfidence {
  medium('m', '중간'),
  low('l', '낮음');

  const EstimateConfidence(this.code, this.label);
  final String code;
  final String label;
  static EstimateConfidence fromCode(Object? c) =>
      c == 'm' ? EstimateConfidence.medium : EstimateConfidence.low;
}

/// Category estimate for a nutrient the source did not provide (per basis).
class NutrientEstimate {
  const NutrientEstimate({
    required this.value,
    required this.low,
    required this.high,
    required this.sampleCount,
    required this.source,
    required this.confidence,
  });

  /// Median of measured siblings in the category (per basisQuantity).
  final double value;

  /// 10th / 90th percentile of the same siblings (per basisQuantity).
  final double low;
  final double high;
  final int sampleCount;

  /// e.g. '대표식품:치즈' or '소분류:빵류'.
  final String source;
  final EstimateConfidence confidence;

  /// Human readable category name without the level prefix.
  String get categoryName {
    final i = source.indexOf(':');
    return i < 0 ? source : source.substring(i + 1);
  }

  NutrientEstimate scaled(double factor) => NutrientEstimate(
        value: value * factor,
        low: low * factor,
        high: high * factor,
        sampleCount: sampleCount,
        source: source,
        confidence: confidence,
      );

  List<Object> toJson() =>
      [value, low, high, sampleCount, source, confidence.code];

  static NutrientEstimate? fromJson(Object? json) {
    if (json is! List || json.length < 6) return null;
    final v = json[0], lo = json[1], hi = json[2], n = json[3], s = json[4];
    if (v is! num || lo is! num || hi is! num || n is! num || s is! String) {
      return null;
    }
    if (!v.isFinite ||
        !lo.isFinite ||
        !hi.isFinite ||
        lo < 0 ||
        lo > v ||
        v > hi ||
        !n.isFinite ||
        n < 1 ||
        n != n.truncateToDouble() ||
        s.trim().isEmpty) {
      return null;
    }
    return NutrientEstimate(
      value: v.toDouble(),
      low: lo.toDouble(),
      high: hi.toDouble(),
      sampleCount: n.toInt(),
      source: s,
      confidence: EstimateConfidence.fromCode(json[5]),
    );
  }
}

/// Relative range (multipliers of the food's own value) derived from the
/// category's 25–75% spread around its median, e.g. kcal × [0.88, 1.14].
class RelativeRange {
  const RelativeRange(this.lowFactor, this.highFactor);
  final double lowFactor;
  final double highFactor;

  ({double low, double high}) apply(double value) =>
      (low: value * lowFactor, high: value * highFactor);

  List<double> toJson() => [lowFactor, highFactor];

  static RelativeRange? fromJson(Object? json) {
    if (json is! List || json.length < 2) return null;
    final lo = json[0], hi = json[1];
    if (lo is! num || hi is! num || !lo.isFinite || !hi.isFinite) return null;
    if (lo <= 0 || lo > 1 || hi < 1) return null;
    return RelativeRange(lo.toDouble(), hi.toDouble());
  }
}
