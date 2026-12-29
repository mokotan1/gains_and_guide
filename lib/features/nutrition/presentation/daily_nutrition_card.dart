import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../application/nutrient_providers.dart';
import '../application/nutrition_providers.dart';
import '../domain/food_nutrients.dart';
import '../domain/nutrient_reference.dart';
import 'composition_pie.dart';
import 'daily_nutrition_charts.dart';
import 'nutrient_breakdown_widgets.dart';

String? _estimatedRange(NutrientTotals totals, NutrientId id) {
  final low = totals.lowAmounts[id];
  final high = totals.highAmounts[id];
  return low != null && high != null && (low != high || totals.hasEstimate(id))
      ? '${formatNutrientRange(id, low, high)}${id.unit == 'g' ? 'g' : ''}'
      : null;
}

class DailyNutritionCard extends ConsumerWidget {
  const DailyNutritionCard({super.key, required this.date});

  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = dailyNutritionProvider(date);
    final today = nutritionDateKey(ref.watch(diaryClockProvider)());
    final title = date == today
        ? '오늘 영양 요약'
        : '${DateFormat('M월 d일').format(DateTime.parse(date))} 영양 요약';
    final value = ref.watch(provider);
    if (value.asData?.value.day.entryCount == 0) return const SizedBox.shrink();
    return AppCard(
      title: title,
      child: value.when(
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
    final meals = {
      for (final code in nutritionMeals.keys)
        if (nutrition.byMeal[code] case final meal? when meal.entryCount > 0)
          code: meal,
    };
    final singleMeal = meals.length == 1 &&
        meals.values.single.entryCount == totals.entryCount;
    final micronutrients = NutrientId.values.where((id) =>
        id.group == NutrientGroup.vitamin || id.group == NutrientGroup.mineral);
    final hasPartialMicronutrients = micronutrients.any(totals.isPartial);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DailyNutritionCharts(
            date: nutrition.date, totals: totals, showMacros: !singleMeal),
        const SizedBox(height: 12),
        _ProteinTarget(nutrition: nutrition),
        _MacroBreakdown(
            key: ValueKey(nutrition.date),
            day: totals,
            meals: meals,
            singleMeal: singleMeal),
        const Divider(height: 20),
        const SizedBox(height: 4),
        ExpansionTile(
          key: PageStorageKey('daily-micronutrients-${nutrition.date}'),
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: const Text('비타민·무기질'),
          subtitle: hasPartialMicronutrients
              ? Text('비타민·무기질 일부 미제공', style: theme.textTheme.bodySmall)
              : null,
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

class _MacroBreakdown extends StatefulWidget {
  const _MacroBreakdown(
      {super.key,
      required this.day,
      required this.meals,
      required this.singleMeal});

  final NutrientTotals day;
  final Map<String, NutrientTotals> meals;
  final bool singleMeal;

  @override
  State<_MacroBreakdown> createState() => _MacroBreakdownState();
}

class _MacroBreakdownState extends State<_MacroBreakdown> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final meals = widget.meals;
    final text = Theme.of(context).textTheme;
    final similar = day.estimateSources
        .where((source) => source.startsWith('유사식품:'))
        .map((source) => source.substring(5));
    final hasRanges = !widget.singleMeal && _hasRanges(day);
    final partial = !widget.singleMeal && macroLabels.keys.any(day.isPartial);
    final split = meals.values.where((m) => m.calories > 0).length > 1 &&
        meals.values.every((m) => m.calories.isFinite && m.calories >= 0) &&
        meals.values.fold<int>(0, (sum, m) => sum + m.entryCount) ==
            day.entryCount;
    if (!split &&
        !hasRanges &&
        !partial &&
        similar.isEmpty &&
        !day.includesCatalogValues) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        if (split || hasRanges)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              if (split) Text('끼니별 열량 비중', style: text.titleSmall),
              if (hasRanges)
                TextButton.icon(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                  label: Text(_expanded ? '범위 접기' : '하루 추정 범위'),
                ),
            ],
          ),
        if (split) ...[
          const SizedBox(height: 8),
          _MealShares(meals: meals),
        ],
        if (partial) Text('탄단지 일부 미제공', style: text.bodySmall),
        if (hasRanges && _expanded && day.hasCalorieRange)
          Text(
              '열량 추정 범위 ${formatCalorieRange(day.caloriesLow, day.caloriesHigh)}',
              style: text.bodySmall),
        if (hasRanges && _expanded)
          for (final id in macroLabels.keys)
            if (_estimatedRange(day, id) case final range?)
              Text('하루 ${macroLabels[id]} 추정 범위 $range', style: text.bodySmall),
        if (similar.isNotEmpty)
          Text('유사 식품 추정 · ${similar.join(', ')}', style: text.bodySmall),
        if (day.includesCatalogValues)
          Text('카탈로그 기준 포함', style: text.bodySmall),
      ],
    );
  }
}

class _MealShares extends StatelessWidget {
  const _MealShares({required this.meals});
  final Map<String, NutrientTotals> meals;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = {
      'breakfast': scheme.slate,
      'lunch': scheme.primary,
      'dinner': scheme.copper,
      'snack': scheme.gold,
    };
    // Round the boundaries so the displayed shares still add up to 100.
    final total = meals.values.fold<double>(0, (sum, m) => sum + m.calories);
    final shares = <String, int>{};
    var sum = 0.0;
    var previous = 0;
    for (final meal in meals.entries) {
      sum += meal.value.calories;
      final end = (sum / total * 100).round();
      shares[meal.key] = end - previous;
      previous = end;
    }
    return CompositionPie(
      key: const ValueKey('meal-energy-shares'),
      sections: [
        for (final meal in meals.entries)
          (value: meal.value.calories, color: colors[meal.key]!, icon: null),
      ],
      legend: Column(children: [
        for (final meal in meals.entries)
          _ShareRow(
            color: colors[meal.key]!,
            label: nutritionMeals[meal.key]!,
            percent: '${shares[meal.key]}%',
          ),
      ]),
    );
  }
}

bool _hasRanges(NutrientTotals totals) =>
    totals.hasCalorieRange ||
    macroLabels.keys.any((id) => _estimatedRange(totals, id) != null);

/// Uses the same dated nutrient totals as the daily summary. The food list
/// remains editable even if nutrient enrichment is unavailable.
class MealRecordCard extends ConsumerWidget {
  const MealRecordCard({
    super.key,
    required this.date,
    required this.meal,
    required this.child,
  });

  final String date;
  final String meal;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals =
        ref.watch(dailyNutritionProvider(date)).asData?.value.byMeal[meal];
    final label = nutritionMeals[meal]!;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (totals != null && totals.entryCount > 0)
            _MealNutritionHeader(label: label, totals: totals)
          else
            Text(label, style: Theme.of(context).textTheme.titleMedium),
          const Divider(height: 24),
          child,
        ],
      ),
    );
  }
}

class _MealNutritionHeader extends StatefulWidget {
  const _MealNutritionHeader({required this.label, required this.totals});

  final String label;
  final NutrientTotals totals;

  @override
  State<_MealNutritionHeader> createState() => _MealNutritionHeaderState();
}

class _MealNutritionHeaderState extends State<_MealNutritionHeader> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    final totals = widget.totals;
    final expanded = _expanded && _hasRanges(totals);
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final percentages = macroEnergyPercentages(totals.combinedAmount);
    final colors = macroChartColors(theme.colorScheme);
    final calories =
        '${totals.hasCalorieRange ? '약 ' : ''}${formatCalories(totals.calories)} kcal';
    final partial = macroLabels.keys.any(totals.isPartial);
    Widget row(NutrientId id) {
      final range = _estimatedRange(totals, id);
      final grams = totals.combinedAmount(id);
      final approximate = grams != null &&
          !totals.isPartial(id) &&
          (totals.hasEstimate(id) || range != null);
      final amount =
          nutrientAmountLabel(id, grams, isPartial: totals.isPartial(id));
      return _ShareRow(
        label: '${macroLabels[id]} ${approximate ? '약 ' : ''}$amount',
        color: percentages == null ? null : colors[id],
        percent: percentages == null ? null : '${percentages[id]}%',
        detail: expanded && range != null ? '추정 범위 $range' : null,
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text('$label · $calories', style: text.titleSmall),
          if (percentages != null)
            Text(partial ? '확인된 탄단지 열량 비율' : '탄단지 열량 비율',
                style: text.labelSmall),
        ],
      ),
      if (expanded && totals.hasCalorieRange)
        Text(
            '열량 추정 범위 ${formatCalorieRange(totals.caloriesLow, totals.caloriesHigh)}',
            style: text.bodySmall),
      const SizedBox(height: 8),
      CompositionPie(
        key: ValueKey('meal-macros-$label'),
        sections: [
          if (percentages != null)
            for (final id in colors.keys)
              (
                value: percentages[id]!.toDouble(),
                color: colors[id]!,
                icon: null
              ),
        ],
        legend: Column(children: [for (final id in colors.keys) row(id)]),
      ),
      if (_hasRanges(totals))
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton.icon(
            onPressed: () => setState(() => _expanded = !_expanded),
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            label: Text(_expanded ? '범위 접기' : '추정 범위'),
          ),
        ),
    ]);
  }
}

class _ShareRow extends StatelessWidget {
  const _ShareRow(
      {required this.label,
      required this.percent,
      required this.color,
      this.detail});
  final String label;
  final String? percent;
  final Color? color;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          if (color != null) ...[
            Icon(Icons.circle, color: color, size: 10),
            const SizedBox(width: 7),
          ],
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    Text(label,
                        style: text.labelSmall
                            ?.copyWith(color: theme.colorScheme.onSurface)),
                    if (percent != null) Text(percent!, style: text.titleSmall),
                  ],
                ),
                if (detail != null) Text(detail!, style: text.labelSmall),
              ])),
        ]),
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
    final label = '목표 ${formatGrams(target)}g'
        '${note == null || note.isEmpty ? '' : ' ($note)'}';
    final amount = nutrition.day.combinedAmount(NutrientId.protein);
    final ratio =
        amount != null && amount.isFinite && target.isFinite && target > 0
            ? amount / target
            : null;
    final progressLabel = ratio == null
        ? null
        : '단백질 ${nutrition.day.isPartial(NutrientId.protein) ? '최소 ' : ''}'
            '${formatGrams(amount!)}/${formatGrams(target)} g · '
            '${(ratio * 100).toStringAsFixed(0)}%';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (progressLabel != null)
          Text(progressLabel, style: Theme.of(context).textTheme.titleSmall),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        if (ratio != null) ...[
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 6,
            semanticsLabel: '단백질 $label',
            semanticsValue: progressLabel,
          ),
        ],
      ],
    );
  }
}
