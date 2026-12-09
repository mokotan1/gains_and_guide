import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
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

const _energyPerGram = {
  NutrientId.protein: 4,
  NutrientId.carbs: 4,
  NutrientId.fat: 9,
};

const _carbAndFatDetails = [
  NutrientId.sugar,
  NutrientId.fiber,
  NutrientId.saturatedFat,
  NutrientId.transFat,
  NutrientId.cholesterol,
];

final _amountFormat = NumberFormat('#,##0.##', 'ko_KR');

String formatNutrientNumber(num amount) => _amountFormat.format(amount);

String _formatNutrientValue(num amount) =>
    amount > 0 && amount < .01 ? '<0.01' : formatNutrientNumber(amount);

String formatNutrientRange(num low, num high) =>
    '${_formatNutrientValue(low)}–${_formatNutrientValue(high)}';

String nutrientAmountLabel(
  NutrientId id,
  double? amount, {
  bool isPartial = false,
  bool includesEstimate = false,
  String? estimatedRange,
}) {
  if (amount == null || !amount.isFinite) return '정보 없음';
  final value = _formatNutrientValue(amount);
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
  });

  final FoodReference food;
  final double quantity;
  final int calories;
  double? _amount(NutrientId id) => food.nutrientAmountFor(id, quantity);

  NutrientAmountRow _nutrientRow(NutrientId id) => NutrientAmountRow(
        id: id,
        amount: _amount(id),
        categoryEstimate: food.nutrients.estimateFor(
          id,
          quantity: quantity,
          basisQuantity: food.basisQuantity,
        ),
        reference: defaultNutrientReferences[id],
        adequateReference:
            id == NutrientId.sodium ? sodiumAdequateIntake : null,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final energy = food.basisCalories * (quantity / food.basisQuantity);
    final energyRange = food.nutrients.kcalRange?.apply(energy);
    final energyRangeLabel = energyRange == null
        ? ''
        : ' (≈ ${formatNutrientRange(energyRange.low.round(), energyRange.high.round())})';
    final macrosWithoutEstimates = {
      for (final id in macroLabels.keys)
        if (food.nutrients.kindOf(id) != NutrientValueKind.categoryEstimate)
          id: _amount(id),
    };
    final macroRanges = {
      for (final macro in macrosWithoutEstimates.entries)
        if (macro.value case final amount?)
          if (food.nutrients.ranges[macro.key] case final range?)
            macro.key: range.apply(amount),
    };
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
          child: Text('먹은 열량 $calories kcal$energyRangeLabel',
              style: theme.textTheme.headlineSmall),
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
                amount: macro.value,
                energy: energy,
                range: macroRanges[macro.key],
              ),
          ],
        ),
        if (energyRange != null || macroRanges.isNotEmpty)
          Text('같은 식품군 25–75% 범위 · 조리법·브랜드 차이',
              style: theme.textTheme.bodySmall),
        Text('열량 비율은 단백질·탄수화물 4 kcal/g, 지방 9 kcal/g 기준 추정치예요.',
            style: theme.textTheme.bodySmall),
        for (final id in macroLabels.keys)
          if (!macrosWithoutEstimates.containsKey(id)) _nutrientRow(id),
        const SizedBox(height: 8),
        for (final section in sections.entries)
          ExpansionTile(
            key: PageStorageKey('food-nutrients-${food.id}-${section.key}'),
            tilePadding: EdgeInsets.zero,
            title: Text(section.key),
            children: [for (final id in section.value) _nutrientRow(id)],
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
    required this.energy,
    this.range,
  });

  final NutrientId id;
  final String label;
  final double? amount;
  final double energy;
  final ({double low, double high})? range;

  @override
  Widget build(BuildContext context) {
    final grams = amount;
    final ratio = grams == null || energy <= 0
        ? null
        : grams / energy * _energyPerGram[id]!;
    final spread = range;
    return Chip(
      label: Text([
        label,
        nutrientAmountLabel(id, grams),
        if (spread != null)
          '(≈ ${formatNutrientRange(spread.low, spread.high)})',
        if (ratio != null && ratio.isFinite) '약 ${_percentage(ratio)}',
      ].join(' ')),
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
    final amountLabel = estimate == null
        ? nutrientAmountLabel(
            id,
            value,
            isPartial: isPartial,
            includesEstimate: includesEstimate,
            estimatedRange: estimatedRange,
          )
        : '≈ ${formatNutrientRange(estimate.low, estimate.high)}${id.unit}';
    final referenceKind = isLimit ? target!.kind : '${target?.kind} 기준';
    final referenceLabel = hasRatio
        ? '$referenceKind ${formatNutrientNumber(target!.amount)} '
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
                AppStatusChip(estimate != null ? '카테고리 추정' : '추정 포함'),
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
            if (showProgress && hasRatio) ...[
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
                '같은 식품군(${estimate.categoryName}) 측정값 ${estimate.sampleCount}개의 '
                '중간값·10–90% 범위 · 신뢰도 ${estimate.confidence.label}',
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
