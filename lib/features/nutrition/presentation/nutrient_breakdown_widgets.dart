import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../application/nutrient_providers.dart';
import '../data/mfds_food_catalog.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/nutrient_reference.dart';

const nutritionMeals = {
  'breakfast': '아침',
  'lunch': '점심',
  'dinner': '저녁',
  'snack': '간식',
};

const macroLabels = {
  NutrientId.protein: '단백질',
  NutrientId.carbs: '탄수',
  NutrientId.fat: '지방',
};

const _carbAndFatDetails = [
  NutrientId.sugar,
  NutrientId.fiber,
  NutrientId.saturatedFat,
  NutrientId.transFat,
  NutrientId.cholesterol,
];

final _amountFormat = NumberFormat('#,##0.##', 'ko_KR');
final _gramFormat = NumberFormat('#,##0.#', 'ko_KR');
final _calorieFormat = NumberFormat('#,##0', 'ko_KR');

String formatNutrientNumber(num amount) => _amountFormat.format(amount);

String formatGrams(num amount) {
  final tenths = amount * 10;
  return _gramFormat
      .format(tenths.isFinite ? tenths.roundToDouble() / 10 : amount);
}

String formatCalories(num amount) => _calorieFormat.format(amount);

String formatCalorieRange(num low, num high) =>
    '${formatCalories(low)}–${formatCalories(high)} kcal';

String _formatNutrientValue(NutrientId id, num amount) {
  if (id.unit == 'g') {
    return amount > 0 && amount < .05 ? '<0.1' : formatGrams(amount);
  }
  return amount > 0 && amount < .01 ? '<0.01' : formatNutrientNumber(amount);
}

String formatNutrientRange(NutrientId id, num low, num high) =>
    '${_formatNutrientValue(id, low)}–${_formatNutrientValue(id, high)}';

String nutrientAmountLabel(
  NutrientId id,
  double? amount, {
  bool isPartial = false,
  bool includesEstimate = false,
  String? estimatedRange,
}) {
  if (amount == null || !amount.isFinite) return '정보 없음';
  final value = _formatNutrientValue(id, amount);
  return '${isPartial ? '최소 ' : ''}'
      '${includesEstimate && estimatedRange == null ? '≈ ' : ''}'
      '$value${id.unit == 'g' ? '' : ' '}${id.unit}'
      '${estimatedRange == null ? '' : ' (≈ $estimatedRange)'}';
}

class FoodNutrientBreakdown extends StatelessWidget {
  const FoodNutrientBreakdown({
    super.key,
    required this.food,
    required this.quantity,
    required this.calories,
    this.catalog,
  });

  final FoodReference food;
  final double quantity;
  final int calories;
  final CatalogNutrients? catalog;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final display = FoodNutrientDisplay(food, quantity, catalog);
    final energy = display.calorieRange;
    final energyRange = energy?.bounds;
    final readings = {
      for (final id in NutrientId.values) id: display.nutrient(id),
    };
    final macroAmounts = {
      for (final id in macroLabels.keys)
        id: readings[id]!.amount ?? readings[id]!.estimate?.value,
    };
    final percentages = macroEnergyPercentages((id) => macroAmounts[id]);
    final hasMissingMacros =
        macroAmounts.values.any((amount) => amount == null);
    final macrosWithoutEstimates = {
      for (final id in macroLabels.keys)
        if (readings[id]!.estimate == null) id: readings[id]!,
    };
    final includesCatalog = energy?.fromCatalog == true ||
        readings.values.any((reading) => reading.fromCatalog);
    final rangeSources = {
      if (energy?.source case final source?) source,
      for (final reading in readings.values)
        if (reading.range != null && reading.source != null) reading.source!,
    };
    NutrientAmountRow nutrientRow(NutrientId id) {
      final reading = readings[id]!;
      final range = reading.range;
      return NutrientAmountRow(
        id: id,
        amount: reading.amount,
        categoryEstimate: reading.estimate,
        macroPercentage: percentages?[id],
        reference: defaultNutrientReferences[id],
        adequateReference:
            id == NutrientId.sodium ? sodiumAdequateIntake : null,
        estimatedRange: range == null
            ? null
            : '${formatNutrientRange(id, range.low, range.high)}${id.unit == 'g' ? 'g' : ''}',
      );
    }

    final sections = {
      '탄수·지방 세부': _carbAndFatDetails,
      '비타민': NutrientId.values.where((id) => id.group == NutrientGroup.vitamin),
      '무기질': NutrientId.values.where((id) => id.group == NutrientGroup.mineral),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('먹은 열량 ${formatCalories(calories)} kcal',
                  style: theme.textTheme.headlineSmall),
              if (energyRange != null)
                Text(
                  '추정 범위 ${formatCalorieRange(energyRange.low, energyRange.high)}',
                  style: theme.textTheme.bodySmall,
                ),
              if (includesCatalog) const Text('카탈로그 기준 포함'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final macro in macrosWithoutEstimates.entries)
              _MacroChip(
                id: macro.key,
                label: macroLabels[macro.key]!,
                amount: macro.value.amount,
                percentage: percentages?[macro.key],
                range: macro.value.range,
              ),
          ],
        ),
        if (energyRange != null ||
            macrosWithoutEstimates.values
                .any((reading) => reading.range != null))
          Text('같은 식품군 25–75% 범위 · 조리법·브랜드 차이',
              style: theme.textTheme.bodySmall),
        if (includesCatalog && rangeSources.isNotEmpty)
          Text('추정에 사용한 식품군 · ${rangeSources.join(', ')}',
              style: theme.textTheme.bodySmall),
        Text(
          percentages != null
              ? '열량 비율은 단백질·탄수화물 4 kcal/g, 지방 9 kcal/g 기준이에요.'
              : hasMissingMacros
                  ? '탄단지 정보가 일부 없어 비율을 표시할 수 없어요.'
                  : '탄단지 환산 열량 0 kcal',
          style: theme.textTheme.bodySmall,
        ),
        for (final id in macroLabels.keys)
          if (!macrosWithoutEstimates.containsKey(id)) nutrientRow(id),
        const SizedBox(height: 8),
        for (final section in sections.entries)
          ExpansionTile(
            key: PageStorageKey('food-nutrients-${food.id}-${section.key}'),
            tilePadding: EdgeInsets.zero,
            title: Text(section.key),
            children: [for (final id in section.value) nutrientRow(id)],
          ),
      ],
    );
  }
}

class _MacroChip extends StatelessWidget {
  const _MacroChip({
    required this.id,
    required this.label,
    required this.amount,
    required this.percentage,
    this.range,
  });

  final NutrientId id;
  final String label;
  final double? amount;
  final int? percentage;
  final ({double low, double high})? range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spread = range;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              children: [
                Text('$label ${nutrientAmountLabel(id, amount)}',
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.onSurface)),
                if (percentage != null)
                  Text('약 $percentage%', style: theme.textTheme.labelMedium),
              ],
            ),
            if (spread != null)
              Text(
                '추정 범위 ${formatNutrientRange(id, spread.low, spread.high)}${id.unit}',
                style: theme.textTheme.bodySmall,
              )
            else if (amount != null)
              Text('범위 자료 없음', style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

String _percentage(double ratio) => '${(ratio * 100).toStringAsFixed(0)}%';

class NutrientAmountRow extends StatelessWidget {
  const NutrientAmountRow({
    super.key,
    required this.id,
    required this.amount,
    this.reference,
    this.adequateReference,
    this.isPartial = false,
    this.showProgress = false,
    this.categoryEstimate,
    this.includesEstimate = false,
    this.estimatedRange,
    this.macroPercentage,
  });

  final NutrientId id;
  final double? amount;
  final NutrientReference? reference;
  final NutrientReference? adequateReference;
  final bool isPartial;
  final bool showProgress;
  final NutrientEstimate? categoryEstimate;
  final bool includesEstimate;
  final String? estimatedRange;
  final int? macroPercentage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final estimate = amount == null ? categoryEstimate : null;
    final isEstimated = estimate != null || includesEstimate;
    final value = amount ?? estimate?.value;
    final target = reference;
    final ratio = value != null && target != null && target.amount > 0
        ? value / target.amount
        : null;
    final hasRatio = ratio != null && ratio.isFinite;
    final isLimit = target?.isLimit ?? false;
    final exceedsLimit = isLimit && hasRatio && ratio > 1;
    final tone = exceedsLimit
        ? colors.error
        : isLimit
            ? colors.tertiary
            : colors.primary;
    final similar = estimate?.source.startsWith('유사식품:') == true;
    final amountLabel = similar
        ? nutrientAmountLabel(id, estimate!.value, includesEstimate: true)
        : estimate == null
            ? nutrientAmountLabel(
                id,
                value,
                isPartial: isPartial,
                includesEstimate: includesEstimate,
                estimatedRange: estimatedRange,
              )
            : '≈ ${formatNutrientRange(id, estimate.low, estimate.high)}${id.unit}';
    final referenceKind = isLimit ? target!.kind : '${target?.kind} 기준';
    final referenceLabel = hasRatio
        ? '$referenceKind ${_formatNutrientValue(id, target!.amount)} '
            '${target.unit ?? id.unit}의 ${isEstimated ? '≈ ' : ''}${_percentage(ratio)}'
        : null;
    final adequate = adequateReference;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isEstimated)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(id.label),
                Text(amountLabel),
                if (macroPercentage != null) Text('약 $macroPercentage%'),
                AppStatusChip(similar
                    ? '유사 식품 추정'
                    : estimate != null
                        ? '카테고리 추정'
                        : '추정 포함'),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: Text(id.label)),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Text(amountLabel, textAlign: TextAlign.end),
                ),
              ],
            ),
          if (referenceLabel != null) ...[
            Text(
              exceedsLimit ? '$referenceLabel · 기준 초과' : referenceLabel,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodySmall?.copyWith(color: tone),
            ),
            if (showProgress && hasRatio && !isLimit) ...[
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0),
                color: tone,
                semanticsLabel: id.label,
                semanticsValue: referenceLabel,
              ),
            ],
            if (target?.note case final note?)
              Text(note, style: theme.textTheme.bodySmall),
          ],
          if (adequate != null)
            Text(
                '${adequate.kind} 섭취량 ${nutrientAmountLabel(id, adequate.amount)}',
                style: theme.textTheme.bodySmall),
          if (estimate != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                similar
                    ? '참고 식품 · ${estimate.categoryName}'
                    : '같은 식품군(${estimate.categoryName}) 측정값 ${estimate.sampleCount}개의 '
                        '중간값·10–90% 범위 · 신뢰도 ${estimate.confidence.label}',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
