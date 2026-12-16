import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../application/energy_budget_providers.dart';
import '../domain/food_nutrients.dart';
import 'nutrient_breakdown_widgets.dart';

final _intakePercentage = NumberFormat('0.0%', 'ko_KR');

class DailyNutritionCharts extends ConsumerWidget {
  const DailyNutritionCharts({
    super.key,
    required this.date,
    required this.totals,
    this.showMacros = true,
  });

  final String date;
  final NutrientTotals totals;
  final bool showMacros;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(energyBudgetProvider(date));
    final limit = budget.valueOrNull?.intakeTargetKcal;
    final intake = _IntakeChart(
      totals: totals,
      limit: limit,
      limitStatus: budget.isLoading
          ? '섭취 한도 불러오는 중'
          : budget.hasError
              ? '섭취 한도 확인 불가'
              : '한도 없음',
    );
    if (!showMacros) return intake;
    final macros = _MacroChart(totals: totals);
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(326);
        if (sideBySide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: intake),
              const SizedBox(width: 16),
              Expanded(child: macros),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [intake, const SizedBox(height: 16), macros],
        );
      },
    );
  }
}

class _IntakeChart extends StatelessWidget {
  const _IntakeChart({
    required this.totals,
    required this.limit,
    required this.limitStatus,
  });

  final NutrientTotals totals;
  final int? limit;
  final String limitStatus;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final calories = totals.calories.roundToDouble();
    final target = limit;
    final positiveLimit =
        target != null && target > 0 ? target.toDouble() : null;
    final ratio = positiveLimit == null ? null : calories / positiveLimit;
    final remaining = target == null ? null : target - calories;
    final exceeded = remaining != null && remaining < 0;
    final hasRange = totals.hasCalorieRange;
    final extent = positiveLimit == null
        ? 0.0
        : math.max(positiveLimit, math.max(calories, totals.caloriesHigh));
    final remainingArc =
        positiveLimit == null ? 0.0 : math.max(0.0, positiveLimit - calories);
    final estimatedOverage = positiveLimit == null
        ? 0.0
        : extent - math.max(positiveLimit, calories);
    final remainingColor = colors.outlineVariant;
    final limitLabel =
        target == null ? limitStatus : '한도 ${formatCalories(target)} kcal';
    final intakeLabel =
        ratio == null ? null : '섭취 ${_intakePercentage.format(ratio)}';
    final remainingLabel = remaining == null
        ? null
        : '${exceeded ? '한도 초과' : '남은'} ${formatCalories(remaining.abs())} kcal';
    final lowPercent = positiveLimit != null && hasRange
        ? _intakePercentage.format(totals.caloriesLow / positiveLimit)
        : null;
    final highPercent = positiveLimit != null && hasRange
        ? _intakePercentage.format(totals.caloriesHigh / positiveLimit)
        : null;
    final value = '${formatCalories(calories)} kcal';
    return _DonutSummary(
      title: '섭취와 남은 열량',
      center: value,
      segments: positiveLimit == null
          ? [(value: 1, color: remainingColor)]
          : [
              if (calories > 0)
                (
                  value: math.min(calories, positiveLimit),
                  color: colors.primary
                ),
              if (calories > positiveLimit)
                (value: calories - positiveLimit, color: colors.error),
              if (remainingArc > 0)
                (value: remainingArc, color: remainingColor),
              if (estimatedOverage > 0)
                (value: estimatedOverage, color: colors.tertiary),
            ],
      overlay: positiveLimit != null && (hasRange || extent > positiveLimit)
          ? _IntakeRingMarkers(
              range: hasRange
                  ? (
                      low: totals.caloriesLow / extent,
                      high: totals.caloriesHigh / extent
                    )
                  : null,
              limit: extent > positiveLimit ? positiveLimit / extent : null,
              rangeColor: colors.tertiary,
              limitColor: colors.onSurface,
            )
          : null,
      legend: [
        (text: limitLabel, color: null),
        if (intakeLabel != null) (text: intakeLabel, color: colors.primary),
        if (remainingLabel != null)
          (
            text: remainingLabel,
            color: exceeded ? colors.error : remainingColor
          ),
        if (hasRange)
          (
            text:
                '추정 범위 ${formatCalorieRange(totals.caloriesLow, totals.caloriesHigh)}'
                '${lowPercent == null ? '' : '\n한도 대비 $lowPercent–$highPercent'}',
            color: colors.tertiary,
          ),
      ],
      semanticsLabel: [
        '섭취 열량 $value',
        limitLabel,
        if (intakeLabel != null) intakeLabel,
        if (remainingLabel != null) remainingLabel,
        if (hasRange)
          '추정 범위 ${formatCalories(totals.caloriesLow)} kcal에서 '
              '${formatCalories(totals.caloriesHigh)} kcal'
              '${lowPercent == null ? '' : ', 한도 대비 $lowPercent에서 $highPercent'}',
      ].join('. '),
    );
  }
}

class _IntakeRingMarkers extends CustomPainter {
  const _IntakeRingMarkers({
    required this.range,
    required this.limit,
    required this.rangeColor,
    required this.limitColor,
  });

  final ({double low, double high})? range;
  final double? limit;
  final Color rangeColor;
  final Color limitColor;

  static double _angle(double share) => share * 2 * math.pi - math.pi / 2;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outerRadius = size.shortestSide / 2;
    final rangeRadius = outerRadius - _DonutSummary.ringThickness - 5;
    if (rangeRadius <= 0) return;
    Offset point(double share, double radius) =>
        center + Offset.fromDirection(_angle(share), radius);

    if (range case (low: final low, high: final high)) {
      final paint = Paint()
        ..color = rangeColor
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      canvas.drawArc(Rect.fromCircle(center: center, radius: rangeRadius),
          _angle(low), _angle(high) - _angle(low), false, paint);
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(point(low, rangeRadius), 3, paint);
      canvas.drawCircle(point(high, rangeRadius), 3, paint);
    }
    if (limit case final share?) {
      canvas.drawLine(
          point(share, outerRadius - _DonutSummary.ringThickness),
          point(share, outerRadius),
          Paint()
            ..color = limitColor
            ..strokeWidth = 2);
    }
  }

  @override
  bool shouldRepaint(_IntakeRingMarkers oldDelegate) =>
      range != oldDelegate.range ||
      limit != oldDelegate.limit ||
      rangeColor != oldDelegate.rangeColor ||
      limitColor != oldDelegate.limitColor;
}

Map<NutrientId, Color> macroChartColors(ColorScheme colors) => {
      NutrientId.carbs: colors.primary,
      NutrientId.protein: colors.secondary,
      NutrientId.fat: colors.brightness == Brightness.dark
          ? const Color(0xFFF2C378)
          : const Color(0xFFAA741C),
    };

class _MacroChart extends StatelessWidget {
  const _MacroChart({required this.totals});

  final NutrientTotals totals;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasPartial = macroLabels.keys.any(totals.isPartial);
    final amounts = {
      for (final id in macroLabels.keys) id: totals.combinedAmount(id),
    };
    final percentages = macroEnergyPercentages((id) => amounts[id]);
    final hasAmount = amounts.values.any((amount) => amount != null);
    final status = percentages != null
        ? (hasPartial ? '확인량 기준' : '열량 비율')
        : !hasAmount
            ? '정보 없음'
            : hasPartial
                ? '부분합'
                : '0 kcal';
    final macroColors = macroChartColors(colors);
    final legend = [
      for (final id in macroColors.keys)
        (
          text: '${macroLabels[id]} ${nutrientAmountLabel(
            id,
            amounts[id],
            isPartial: totals.isPartial(id),
            includesEstimate: totals.hasEstimate(id),
          )}${percentages == null ? '' : ' · ${percentages[id]}%'}',
          color: percentages == null ? colors.outlineVariant : macroColors[id]!,
        ),
    ];
    return _DonutSummary(
      title: '탄단지 구성',
      center: status,
      segments: percentages == null
          ? [(value: 1, color: colors.outlineVariant)]
          : [
              for (final id in macroColors.keys)
                if (percentages[id]! > 0)
                  (value: percentages[id]!.toDouble(), color: macroColors[id]!),
            ],
      legend: legend,
      semanticsLabel:
          '탄단지 $status. ${legend.map((item) => item.text).join('. ')}',
    );
  }
}

class _DonutSummary extends StatelessWidget {
  const _DonutSummary({
    required this.title,
    required this.center,
    required this.segments,
    required this.legend,
    required this.semanticsLabel,
    this.overlay,
  });

  static const ringThickness = 13.0;

  final String title;
  final String center;
  final List<({double value, Color color})> segments;
  final List<({String text, Color? color})> legend;
  final String semanticsLabel;
  final CustomPainter? overlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: semanticsLabel,
      child: Column(
        children: [
          Text(title,
              style: theme.textTheme.titleSmall, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final diameter = math.min(
                constraints.maxWidth,
                MediaQuery.textScalerOf(context).scale(144),
              );
              return SizedBox.square(
                dimension: diameter,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PieChart(
                      PieChartData(
                        pieTouchData: PieTouchData(enabled: false),
                        startDegreeOffset: -90,
                        sectionsSpace: 0,
                        centerSpaceRadius:
                            math.max(0, diameter / 2 - ringThickness),
                        sections: [
                          for (final section in segments)
                            PieChartSectionData(
                              value: section.value,
                              color: section.color,
                              radius: ringThickness,
                              showTitle: false,
                            ),
                        ],
                      ),
                      swapAnimationDuration: Duration.zero,
                    ),
                    if (overlay != null) CustomPaint(painter: overlay),
                    Padding(
                      padding: const EdgeInsets.all(ringThickness + 5),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child:
                              Text(center, style: theme.textTheme.titleMedium),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          for (final item in legend)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.color case final color?)
                    Padding(
                      padding: const EdgeInsets.only(top: 5, right: 6),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                        ),
                        child: const SizedBox.square(dimension: 8),
                      ),
                    ),
                  Flexible(
                      child:
                          Text(item.text, style: theme.textTheme.labelSmall)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
