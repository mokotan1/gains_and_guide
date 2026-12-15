import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../application/nutrient_providers.dart';
import '../application/nutrition_providers.dart';
import '../domain/food_nutrients.dart';
import '../domain/nutrient_reference.dart';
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
    final micronutrients = NutrientId.values.where((id) =>
        id.group == NutrientGroup.vitamin || id.group == NutrientGroup.mineral);
    final hasPartialMicronutrients = micronutrients.any(totals.isPartial);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DailyNutritionCharts(date: nutrition.date, totals: totals),
        const SizedBox(height: 12),
        _ProteinTarget(nutrition: nutrition),
        const Divider(height: 24),
        _MacroBreakdown(key: ValueKey(nutrition.date), nutrition: nutrition),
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
  const _MacroBreakdown({super.key, required this.nutrition});

  final DailyNutrition nutrition;

  @override
  State<_MacroBreakdown> createState() => _MacroBreakdownState();
}

class _MacroBreakdownState extends State<_MacroBreakdown> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final day = widget.nutrition.day;
    final meals = widget.nutrition.byMeal;
    final text = Theme.of(context).textTheme;
    final similar = day.estimateSources
        .where((source) => source.startsWith('유사식품:'))
        .map((source) => source.substring(5));
    final hasRanges = [day, ...meals.values].any((totals) =>
        totals.hasCalorieRange ||
        macroLabels.keys.any((id) => _estimatedRange(totals, id) != null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('하루 탄단지 열량 비율', style: text.titleSmall),
            if (hasRanges)
              TextButton.icon(
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
                label: Text(_expanded ? '범위 접기' : '추정 범위'),
              ),
          ],
        ),
        if (macroLabels.keys.any(day.isPartial))
          Text('탄단지 일부 미제공', style: text.bodySmall),
        if (_expanded && day.hasCalorieRange)
          Text(
              '열량 추정 범위 ${formatCalorieRange(day.caloriesLow, day.caloriesHigh)}',
              style: text.bodySmall),
        _MacroBars(label: '하루', totals: day, expanded: _expanded),
        if (similar.isNotEmpty)
          Text('유사 식품 추정 · ${similar.join(', ')}', style: text.bodySmall),
        if (day.includesCatalogValues)
          Text('카탈로그 기준 포함', style: text.bodySmall),
        for (final meal in nutritionMeals.entries)
          if (meals[meal.key] case final totals?
              when totals.entryCount > 0) ...[
            const Divider(height: 26),
            _MealEnergy(
                label: meal.value,
                totals: totals,
                dayCalories: day.calories,
                expanded: _expanded),
            _MacroBars(label: meal.value, totals: totals, expanded: _expanded),
          ],
      ],
    );
  }
}

class _MealEnergy extends StatelessWidget {
  const _MealEnergy(
      {required this.label,
      required this.totals,
      required this.dayCalories,
      required this.expanded});

  final String label;
  final NutrientTotals totals;
  final double dayCalories;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final share =
        dayCalories > 0 && dayCalories.isFinite && totals.calories.isFinite
            ? (totals.calories / dayCalories).clamp(0.0, 1.0)
            : null;
    final calories =
        '${totals.hasCalorieRange ? '약 ' : ''}${formatCalories(totals.calories)} kcal';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text('$label · $calories', style: text.titleSmall),
            if (share != null)
              Text('하루 열량의 ${(share * 100).round()}%', style: text.bodySmall),
          ],
        ),
        if (share != null) ...[
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: share,
            minHeight: 9,
            borderRadius: BorderRadius.circular(6),
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xff94bdf7)
                : const Color(0xff426ba3),
            backgroundColor: Theme.of(context)
                .colorScheme
                .outlineVariant
                .withValues(alpha: .55),
            semanticsLabel: '$label 하루 섭취 열량 비중',
          ),
        ],
        if (expanded && totals.hasCalorieRange)
          Text(
              '열량 ${formatCalorieRange(totals.caloriesLow, totals.caloriesHigh)}',
              style: text.bodySmall),
        const SizedBox(height: 6),
      ],
    );
  }
}

class _MacroBars extends StatelessWidget {
  const _MacroBars(
      {required this.totals, required this.label, required this.expanded});

  final NutrientTotals totals;
  final String label;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percentages = macroEnergyPercentages(totals.combinedAmount);
    final colors = macroChartColors(theme.colorScheme);
    return LayoutBuilder(builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final stacked = constraints.maxWidth < scaler.scale(254);
      Widget row(NutrientId id) {
        final percent = percentages?[id];
        final range = _estimatedRange(totals, id);
        final grams = totals.combinedAmount(id);
        final approximate = grams != null &&
            !totals.isPartial(id) &&
            (totals.hasEstimate(id) || range != null);
        final amount =
            '${approximate ? '약 ' : ''}${nutrientAmountLabel(id, grams, isPartial: totals.isPartial(id))}';
        final name = macroLabels[id]!;
        final title = Text('$name $amount',
            style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14));
        final value = Text('$percent%',
            textAlign: TextAlign.end, style: theme.textTheme.labelLarge);
        final bar = percent == null
            ? null
            : LinearProgressIndicator(
                value: percent / 100,
                color: colors[id],
                minHeight: 8,
                borderRadius: BorderRadius.circular(5),
                backgroundColor:
                    theme.colorScheme.outlineVariant.withValues(alpha: .55),
                semanticsLabel: '$label $name 열량 비율',
                semanticsValue: '$percent%',
              );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bar == null)
                title
              else if (stacked) ...[
                Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 6,
                    children: [title, value]),
                const SizedBox(height: 5),
                bar,
              ] else
                Row(children: [
                  SizedBox(width: scaler.scale(140), child: title),
                  const SizedBox(width: 8),
                  Expanded(child: bar),
                  SizedBox(width: scaler.scale(52), child: value),
                ]),
              if (expanded && range != null)
                Text('추정 범위 $range', style: theme.textTheme.bodySmall),
            ],
          ),
        );
      }

      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (label == '하루' &&
            percentages != null &&
            macroLabels.keys.any(totals.isPartial))
          Text('확인된 양으로 계산한 비율이에요.', style: theme.textTheme.bodySmall),
        for (final id in colors.keys) row(id),
      ]);
    });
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
