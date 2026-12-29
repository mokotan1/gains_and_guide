import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';

class StrengthChart extends StatelessWidget {
  const StrengthChart(this.data, {super.key, required this.color});
  final DeloadRecommendation data;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sets = data.strength?.dailySets ?? const <int>[];
    final maxSets = sets.fold(1, math.max);
    final days = sets.where((n) => n > 0).length;
    final total = sets.fold(0, (a, b) => a + b);
    const threshold = DeloadConstants.fatigueScoreThreshold / 100;
    final fraction = (data.totalScore / 100).clamp(0.0, 1.0);
    final caption = theme.textTheme.labelSmall;
    final summary =
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('근력 피로도', style: theme.textTheme.titleSmall),
      Text('${data.scoreLabel} / 100점', style: theme.textTheme.headlineSmall),
    ]);
    final bars =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('최근 ${sets.length}일 · $days일 운동',
          style: caption, textAlign: TextAlign.end),
      const SizedBox(height: 5),
      SizedBox(
          height: 38,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final (i, n) in sets.indexed)
              Expanded(
                  child: Tooltip(
                      triggerMode: TooltipTriggerMode.tap,
                      message:
                          '${i == sets.length - 1 ? "오늘" : "${sets.length - 1 - i}일 전"} · $n세트',
                      child: Container(
                          alignment: Alignment.bottomCenter,
                          color: Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: Container(
                              height:
                                  n == 0 ? 3 : math.max(4, 38 * n / maxSets),
                              decoration: BoxDecoration(
                                  color: n == 0
                                      ? colors.outlineVariant
                                      : colors.secondary,
                                  borderRadius: BorderRadius.circular(3)))))),
          ])),
      const SizedBox(height: 4),
      Text('${data.strength?.exercises}종목 · $total세트',
          style: caption, textAlign: TextAlign.end),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, box) {
        if (sets.isEmpty) return summary;
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(310)) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [summary, const SizedBox(height: 8), bars]);
        }
        return Row(children: [
          summary,
          const SizedBox(width: 16),
          Expanded(child: bars)
        ]);
      }),
      const SizedBox(height: 14),
      LayoutBuilder(
          builder: (_, box) =>
              Stack(alignment: Alignment.centerLeft, children: [
                SizedBox(
                    height: 22,
                    child: Center(
                        child: LinearProgressIndicator(
                      key: const ValueKey('fatigue-gauge'),
                      value: fraction,
                      minHeight: 10,
                      stopIndicatorColor: Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      backgroundColor: colors.outlineVariant,
                      color: color,
                      semanticsLabel: '근력 피로도',
                      semanticsValue: '${data.scoreLabel}점, 100점 만점',
                    ))),
                Positioned(
                    left: (box.maxWidth - 16) * fraction,
                    child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.surface,
                            border: Border.all(color: color, width: 4)))),
                Positioned(
                    key: const ValueKey('fatigue-threshold-marker'),
                    left: threshold * box.maxWidth - 1.5,
                    child: Container(
                        height: 20,
                        width: 3,
                        decoration: BoxDecoration(
                            color: colors.copper,
                            borderRadius: BorderRadius.circular(2)))),
              ])),
      Row(children: [
        Text('0', style: caption),
        Expanded(
            child: Align(
                alignment: const Alignment(.48, 0),
                child: Text(
                    '디로드 기준: ${DeloadConstants.fatigueScoreThreshold.toStringAsFixed(0)}점',
                    style: caption?.copyWith(
                        color: colors.copper, fontWeight: FontWeight.w600)))),
        Text('100', style: caption),
      ]),
    ]);
  }
}
