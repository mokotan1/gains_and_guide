import 'food_entry.dart';
import 'food_nutrients.dart';

class CameraFoodCatalog {
  CameraFoodCatalog(List<dynamic> rows)
      : _labels = [for (final row in rows) row[0] as String],
        queries = {
          for (final row in rows) row[0] as String: row[1] as String,
        };

  final List<String> _labels;
  final Map<String, String> queries;

  List<String> candidates(List<Map> detections) {
    final names = <String>{};
    for (final result in detections) {
      final index = result['dish'];
      final name = index is int
          ? (index >= 0 && index < _labels.length ? _labels[index] : null)
          : null;
      if (name != null) names.add(name);
    }
    return names.toList();
  }
}

const labelMacros = [
  NutrientId.carbs,
  NutrientId.protein,
  NutrientId.fat,
];

const labelNutrients = [
  ...labelMacros,
  NutrientId.sugar,
  NutrientId.sodium,
  NutrientId.saturatedFat,
  NutrientId.transFat,
  NutrientId.cholesterol,
  NutrientId.fiber,
  NutrientId.calcium,
  NutrientId.iron,
  NutrientId.potassium,
];

class ScannedLabel {
  const ScannedLabel(this.name, this.quantity, this.unit, this.kcal,
      this.values, this.ambiguous);
  final String name, unit;
  final double? quantity, kcal;
  final Map<NutrientId, double> values;
  final bool ambiguous;

  // A cross-check only. Fibre, sugar alcohols and rounding can make the
  // printed energy differ from a simple 4/4/9 sum. Never rewrite the label.
  bool get checkEnergy {
    final carbs = values[NutrientId.carbs];
    final protein = values[NutrientId.protein];
    final fat = values[NutrientId.fat];
    final energy = kcal;
    if (carbs == null || protein == null || fat == null || energy == null) {
      return false;
    }
    final delta = ((carbs + protein) * 4 + fat * 9 - energy).abs();
    return delta > 30 && delta > energy * .35;
  }

  static final _field =
      RegExp('(${labelNutrients.map((n) => n.label).join('|')}'
          r')[:：|=]?(?:\((?:mg|g)\))?(\d+(?:\.\d+)?)(mg|g)(?![a-z])');
  static final _calories = RegExp(r'(\d+(?:\.\d+)?)kcal');
  static final _referenceTail =
      RegExp(r'^(?:를|을)?기준(?:이므로|으로개인|이며개인|이기에)|^개인의?필요열량');
  static final _dailyNotice =
      RegExp(r'(?:1일영양성분|영양성분기준치|기준치에?대한비율)[^|]{0,32}$');

  // OCR can split the reference amount across lines ("2,0" / "00 kcal").
  // Match the nearby footnote, never discard zero or a real second serving.
  static bool _isReference(String text, RegExpMatch match, double kcal) {
    final before =
        text.substring((match.start - 52).clamp(0, match.start), match.start);
    final after = text
        .substring(match.end, (match.end + 32).clamp(match.end, text.length))
        .replaceAll(RegExp(r'[|,.:()·]'), '');
    if (_referenceTail.hasMatch(after)) return true;
    final notice = _dailyNotice.hasMatch(before.replaceAll('|', ''));
    final basis = RegExp(r'^(?:를|을)?기준').hasMatch(after);
    return (notice && (basis || kcal == 2000)) || (kcal == 2000 && basis);
  }

  static final _per = RegExp(r'(\d+(?:\.\d+)?)(ml|g)\)?당(?!류)');
  static final _total =
      RegExp(r'(?:총내용량|총중량|내용량|1회제공량|1회분량)[:：]?\(?(\d+(?:\.\d+)?)(ml|g)');
  static final _product = RegExp(r'(?:제품명|식품명|상품명)\s*[:：]?\s*([^\n|]{1,70})');
  factory ScannedLabel.parse(String text, {bool macrosOnly = false}) {
    final name = _product.firstMatch(text)?.group(1)?.trim() ?? '';
    final lines = text
        .toLowerCase()
        .replaceAll(RegExp(r'\(?\d+(?:\.\d+)?[ \t]*[%％]\)?'), '|')
        .replaceAll(RegExp(r'[^\S\n]|[·]'), '')
        .replaceAllMapped(
            RegExp(r'(\d),(\d{3})(?=\D|$)'), (m) => '${m[1]}${m[2]}')
        .replaceAllMapped(
            RegExp(r'(\d),(\d{1,2})(?=m?g|kcal)'), (m) => '${m[1]}.${m[2]}')
        .replaceAll('㎉', 'kcal')
        .replaceAll('㎖', 'ml')
        .replaceAll('㎎', 'mg')
        .replaceAll('ｍｇ', 'mg')
        .replaceAll('ｇ', 'g')
        .replaceAll('나트름', '나트륨')
        .replaceAll('탄수화믈', '탄수화물')
        .replaceAll('콜레스테를', '콜레스테롤')
        .replaceAll('단백백질', '단백질')
        .replaceAllMapped(RegExp(r'\((mg|g)\)[:：]?(\d+(?:\.\d+)?)(?![\d.a-z])'),
            (m) => '${m[2]}${m[1]}')
        .replaceAll('포화지방산', '포화지방');
    final s = lines.replaceAll('\n', '|');
    final per = _per.allMatches(s).toList();
    final bases = (per.isEmpty ? _total.allMatches(s) : per)
        .map((m) => (double.parse(m[1]!), m[2]!))
        .toSet();
    final basis = bases.length == 1 ? bases.single : null;
    final calories = <double>{};
    for (final match in _calories.allMatches(s)) {
      final number = double.parse(match[1]!);
      if (_isReference(s, match, number)) continue;
      if (number.isFinite) calories.add(number);
    }
    final values = <NutrientId, double>{};
    final conflicts = <NutrientId>{};
    for (final m in _field.allMatches(lines)) {
      final key = labelNutrients.firstWhere((n) => n.label == m[1]);
      if (macrosOnly && !labelMacros.contains(key)) continue;
      if (key == NutrientId.fat &&
          RegExp(r'(포화|트랜스|불포화)$').hasMatch(lines.substring(0, m.start))) {
        continue;
      }
      if (lines.substring(m.end).startsWith('미만')) continue;
      var amount = double.parse(m[2]!);
      if (key.unit != m[3]) amount *= key.unit == 'mg' ? 1000 : 0.001;
      if (!amount.isFinite) continue;
      if (values.containsKey(key) && values[key] != amount) conflicts.add(key);
      values[key] = amount;
    }
    for (final id in conflicts) {
      values.remove(id);
    }
    return ScannedLabel(
        name,
        basis?.$1,
        basis?.$2 ?? '회',
        bases.length <= 1 && calories.length == 1 ? calories.single : null,
        bases.length > 1 ? {} : values,
        bases.length > 1 ||
            (!macrosOnly && calories.length > 1) ||
            conflicts.isNotEmpty);
  }
}

/// Compare OCR passes from the same shutter press. Never join raw text from
/// unrelated rows. Keep conflicting values blank until the user checks them.
class LabelReading {
  const LabelReading(this.text, this.label);
  final String text;
  final ScannedLabel label;

  factory LabelReading.fromPhoto(Iterable<String> passes,
      {bool macrosOnly = false}) {
    final texts = passes.where((t) => t.trim().isNotEmpty).toSet();
    if (texts.isEmpty) return LabelReading('', ScannedLabel.parse(''));
    final scans = {
      for (final text in texts)
        text: ScannedLabel.parse(text, macrosOnly: macrosOnly)
    };
    int score(ScannedLabel item) =>
        item.values.length * (macrosOnly ? 10 : 2) +
        (item.kcal == null ? 0 : 3) +
        (item.quantity == null ? 0 : 2) -
        (item.ambiguous ? 3 : 0);
    final best = scans.entries
        .reduce((a, b) => score(a.value) >= score(b.value) ? a : b);
    final chosen = best.value;
    final calories = scans.values.map((s) => s.kcal).nonNulls.toSet();
    final bases = {
      for (final s in scans.values)
        if (s.quantity != null) (s.quantity!, s.unit)
    };
    if (bases.length > 1) {
      return LabelReading(
          best.key, ScannedLabel(chosen.name, null, '회', null, {}, true));
    }
    final amounts = Map.of(chosen.values);
    final compatible = (macrosOnly || calories.length <= 1) &&
        !scans.values.any((s) => s.ambiguous);
    var conflict = !compatible;
    for (final id in macrosOnly ? labelMacros : labelNutrients) {
      final values = scans.values.map((s) => s.values[id]).nonNulls.toSet();
      if (values.length > 1) {
        conflict = true;
        amounts.remove(id);
      } else if (compatible && values.length == 1) {
        amounts[id] = values.single;
      }
    }
    final basis = compatible && bases.isNotEmpty ? bases.single : null;
    return LabelReading(
        best.key,
        ScannedLabel(
          chosen.name,
          basis?.$1 ?? chosen.quantity,
          basis?.$2 ?? chosen.unit,
          calories.length > 1
              ? null
              : compatible
                  ? calories.firstOrNull
                  : chosen.kcal,
          amounts,
          conflict,
        ));
  }
}

/// Macronutrient energy shares are independent of the label's portion size.
/// Only compare complete measurements. A printed zero is a real measurement.
class MacroProfile {
  const MacroProfile._(this.carbs, this.protein, this.fat, this.energy);
  final double carbs, protein, fat, energy;

  static MacroProfile? fromGrams(num? carbs, num? protein, num? fat) {
    if (carbs == null ||
        protein == null ||
        fat == null ||
        carbs < 0 ||
        protein < 0 ||
        fat < 0) {
      return null;
    }
    final energy = (carbs + protein) * 4.0 + fat * 9.0;
    if (!energy.isFinite || energy <= 0) return null;
    return MacroProfile._(
        carbs * 4 / energy, protein * 4 / energy, fat * 9 / energy, energy);
  }

  double? distanceTo(MacroProfile other) {
    // Total variation of the three shares. Don't offer unrelated foods
    // just to fill the list. Similar amounts break near ties.
    final difference = ((carbs - other.carbs).abs() +
            (protein - other.protein).abs() +
            (fat - other.fat).abs()) /
        2;
    if (difference > .15) return null;
    return difference +
        .05 * (energy - other.energy).abs() / (energy + other.energy);
  }
}

// Compare measured amounts per 100 g or ml. Never match by energy alone.
double? similarFoodScore(FoodReference label, FoodReference candidate) {
  if (label.unit != candidate.unit ||
      !const {'g', 'ml'}.contains(label.unit) ||
      label.basisQuantity <= 0 ||
      candidate.basisQuantity <= 0) {
    return null;
  }
  final a = 100 / label.basisQuantity, b = 100 / candidate.basisQuantity;
  double distance(double x, double y, double floor) =>
      (x - y).abs() / (x.abs() + floor);
  final energy =
      distance(label.basisCalories * a, candidate.basisCalories * b, 20);
  if (!energy.isFinite || energy > .18) return null;
  var sum = 0.0;
  var matches = 0;
  for (final id in [
    NutrientId.protein,
    NutrientId.carbs,
    NutrientId.fat,
    NutrientId.sugar,
    NutrientId.sodium
  ]) {
    final amount = label.nutrients.perBasis[id];
    if (amount == null) continue;
    final other = candidate.nutrients.perBasis[id];
    if (other == null) return null;
    final delta =
        distance(amount * a, other * b, id == NutrientId.sodium ? 100 : 3);
    if (!delta.isFinite || delta > .55) return null;
    sum += delta;
    matches++;
  }
  if (matches == 0 || sum / matches > .32) return null;
  return energy + sum / matches;
}

FoodReference supplementLabel(FoodReference label, FoodReference candidate) {
  if (similarFoodScore(label, candidate) == null) return label;
  final estimates = {...label.nutrients.estimates};
  for (final id in labelNutrients) {
    if (label.nutrients.has(id)) continue;
    final value = candidate.nutrientAmountFor(id, label.basisQuantity);
    if (value == null) continue;
    estimates[id] = NutrientEstimate(
        value: value,
        low: value,
        high: value,
        sampleCount: 1,
        source: '유사식품:${candidate.name}',
        confidence: EstimateConfidence.low);
  }
  return label
      .withNutrients(FoodNutrients(label.nutrients.perBasis, estimates));
}
