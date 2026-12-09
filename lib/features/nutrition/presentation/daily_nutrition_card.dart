import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/app_card.dart';
import '../application/nutrient_providers.dart';
import '../domain/food_nutrients.dart';
import '../domain/nutrient_reference.dart';
import 'nutrient_breakdown_widgets.dart';

bool _hasCalorieRange(NutrientTotals totals) =>
    totals.caloriesLow != totals.calories ||
    totals.caloriesHigh != totals.calories;

String? _estimatedRange(NutrientTotals totals, NutrientId id) {
  final low = totals.lowAmounts[id];
  final high = totals.highAmounts[id];
  return totals.hasEstimate(id) && low != null && high != null
      ? formatNutrientRange(low, high)
      : null;
}

class DailyNutritionCard extends ConsumerWidget {
  const DailyNutritionCard({super.key, required this.date});

  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = dailyNutritionProvider(date);
    return AppCard(
      title: '오늘 영양 요약',
      child: ref.watch(provider).when(
            loading: () => const Text('영양 요약을 불러오는 중이에요.'),
            error: (_, __) => Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                const Text('영양 요약을 불러오지 못했어요'),
                TextButton(
                  onPressed: () => ref.invalidate(provider),
                  child: const Text('다시 시도'),
                ),
              ],
            ),
            data: (nutrition) => _DailyNutritionSummary(nutrition: nutrition),
          ),
    );
  }
}

class _DailyNutritionSummary extends StatelessWidget {
  const _DailyNutritionSummary({required this.nutrition});

  final DailyNutrition nutrition;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = nutrition.day;
    final micronutrients = NutrientId.values.where((id) =>
        id.group == NutrientGroup.vitamin || id.group == NutrientGroup.mineral);
    final hasPartial =
        [...macroLabels.keys, ...micronutrients].any(totals.isPartial);
    final calories = formatNutrientNumber(totals.calories);
    final caloriesRange = _hasCalorieRange(totals)
        ? ' (≈ ${formatNutrientRange(totals.caloriesLow, totals.caloriesHigh)})'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text('추정 $calories kcal$caloriesRange',
                style: theme.textTheme.headlineSmall),
            if (hasPartial) const AppStatusChip('일부 식품 미제공'),
          ],
        ),
        _MacroTotals(
            totals: totals, labels: macroLabels, showEstimateDetails: true),
        const SizedBox(height: 4),
        Text('식약처 DB와 직접 입력값을 합산했어요. 조리법·브랜드에 따라 달라질 수 있어요.',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        _ProteinTarget(nutrition: nutrition),
        const SizedBox(height: 12),
        const Divider(),
        for (final meal in nutritionMeals.entries)
          _MealTotals(
            label: meal.value,
            totals: nutrition.byMeal[meal.key] ?? const NutrientTotals(),
          ),
        const SizedBox(height: 4),
        ExpansionTile(
          key: PageStorageKey('daily-micronutrients-${nutrition.date}'),
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: const Text('비타민·무기질'),
          children: [
            Text('2025 한국인 영양소 섭취기준 · 남성 19–29세',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            for (final id in micronutrients)
              NutrientAmountRow(
                id: id,
                amount: totals.combinedAmount(id),
                reference: nutrition.references[id],
                adequateReference: id == NutrientId.sodium
                    ? nutrition.sodiumAdequateReference
                    : null,
                isPartial: totals.isPartial(id),
                showProgress: true,
                includesEstimate: totals.hasEstimate(id),
                estimatedRange: _estimatedRange(totals, id),
              ),
          ],
        ),
      ],
    );
  }
}

class _MacroTotals extends StatelessWidget {
  const _MacroTotals({
    required this.totals,
    required this.labels,
    this.showEstimateDetails = false,
  });

  final NutrientTotals totals;
  final Map<NutrientId, String> labels;
  final bool showEstimateDetails;

  Widget _macroTotal(NutrientId id, String label) {
    final includesEstimate = totals.hasEstimate(id);
    final amount = nutrientAmountLabel(
      id,
      totals.combinedAmount(id),
      isPartial: totals.isPartial(id),
      includesEstimate: includesEstimate,
      estimatedRange: showEstimateDetails ? _estimatedRange(totals, id) : null,
    );
    final value = Semantics(
      label: '${macroLabels[id]} $amount',
      excludeSemantics: true,
      child: Text('$label $amount'),
    );
    if (!showEstimateDetails || !includesEstimate) return value;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [value, const AppStatusChip('추정 포함')],
    );
  }

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final macro in labels.entries)
            _macroTotal(macro.key, macro.value),
        ],
      );
}

class _MealTotals extends StatelessWidget {
  const _MealTotals({required this.label, required this.totals});

  final String label;
  final NutrientTotals totals;

  @override
  Widget build(BuildContext context) {
    final hasCalorieRange = _hasCalorieRange(totals);
    final hasNutrientEstimates =
        totals.entriesEstimated.values.any((count) => count > 0);
    final markMeal = hasNutrientEstimates && !hasCalorieRange;
    final calories = '${hasCalorieRange ? '≈ ' : ''}'
        '${formatNutrientNumber(totals.calories)} kcal';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label${markMeal ? ' ≈' : ''} · $calories',
            semanticsLabel:
                hasNutrientEstimates ? '$label · 추정 포함 · $calories' : null,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          _MacroTotals(totals: totals, labels: const {
            NutrientId.protein: 'P',
            NutrientId.carbs: 'C',
            NutrientId.fat: 'F',
          }),
        ],
      ),
    );
  }
}

class _ProteinTarget extends StatelessWidget {
  const _ProteinTarget({required this.nutrition});

  final DailyNutrition nutrition;

  @override
  Widget build(BuildContext context) {
    final trainingTarget = nutrition.proteinTargetGrams;
    final target = trainingTarget ??
        nutrition.references[NutrientId.protein]?.amount ??
        defaultNutrientReferences[NutrientId.protein]!.amount;
    final note =
        trainingTarget == null ? '섭취기준 권장량' : nutrition.proteinTargetNote;
    final label = '목표 ${formatNutrientNumber(target)}g'
        '${note == null || note.isEmpty ? '' : ' ($note)'}';
    final amount = nutrition.day.combinedAmount(NutrientId.protein);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        if (amount != null &&
            amount.isFinite &&
            target.isFinite &&
            target > 0) ...[
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: (amount / target).clamp(0.0, 1.0),
            minHeight: 6,
            semanticsLabel: '단백질 $label',
            semanticsValue: nutrientAmountLabel(
              NutrientId.protein,
              amount,
              includesEstimate: nutrition.day.hasEstimate(NutrientId.protein),
            ),
          ),
        ],
      ],
    );
  }
}
